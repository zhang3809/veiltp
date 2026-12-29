package client

import (
	"bufio"
	"encoding/binary"
	"errors"
	"io"
	"log"
	"net"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"

	"veiltp/internal/crypto"
	"veiltp/internal/protocol"
)

// Options configures the local VeilTP client proxy.
type Options struct {
	LocalListen string // e.g. "127.0.0.1:10808"
	ServerAddr  string // e.g. "203.0.113.10:443"
	PSK         []byte
	SNI         string // e.g. "www.microsoft.com"
	MaxPad      int
	Quiet       bool
}

// Client runs a local dual-protocol (SOCKS5 + HTTP/HTTPS) proxy forwarding traffic through VeilTP.
type Client struct {
	opts Options
	mu   sync.Mutex
	ln   net.Listener
}

func New(opts Options) *Client {
	if opts.SNI == "" {
		opts.SNI = "www.microsoft.com"
	}
	if opts.MaxPad <= 0 {
		opts.MaxPad = 64
	}
	return &Client{opts: opts}
}

func (c *Client) logf(format string, args ...any) {
	if !c.opts.Quiet {
		log.Printf("[veiltp-client] "+format, args...)
	}
}

func (c *Client) ListenAndServe() error {
	ln, err := net.Listen("tcp", c.opts.LocalListen)
	if err != nil {
		return err
	}
	return c.Serve(ln)
}

func (c *Client) Serve(ln net.Listener) error {
	c.mu.Lock()
	c.ln = ln
	c.mu.Unlock()
	c.logf("local SOCKS5 & HTTP proxy listening on %s -> remote %s (SNI=%s)", ln.Addr().String(), c.opts.ServerAddr, c.opts.SNI)
	for {
		conn, err := ln.Accept()
		if err != nil {
			if errors.Is(err, net.ErrClosed) {
				return nil
			}
			continue
		}
		go c.handleLocalConn(conn)
	}
}

func (c *Client) Close() error {
	c.mu.Lock()
	ln := c.ln
	c.mu.Unlock()
	if ln != nil {
		return ln.Close()
	}
	return nil
}

func (c *Client) dialTunnel(targetAddr string) (*crypto.TunnelConn, error) {
	rawConn, err := net.DialTimeout("tcp", c.opts.ServerAddr, 10*time.Second)
	if err != nil {
		return nil, err
	}
	tunnel, err := protocol.ClientHandshake(rawConn, c.opts.PSK, c.opts.SNI, c.opts.MaxPad, targetAddr)
	if err != nil {
		_ = rawConn.Close()
		return nil, err
	}
	return tunnel, nil
}

func (c *Client) handleLocalConn(conn net.Conn) {
	defer conn.Close()
	_ = conn.SetDeadline(time.Now().Add(15 * time.Second))

	br := bufio.NewReader(conn)
	first, err := br.Peek(1)
	if err != nil {
		return
	}

	if first[0] == 0x05 {
		c.handleSOCKS5(conn, br)
		return
	}
	c.handleHTTPProxy(conn, br)
}

// handleSOCKS5 handles standard SOCKS5 CONNECT requests with remote DNS resolution (no local DNS leak).
func (c *Client) handleSOCKS5(conn net.Conn, br *bufio.Reader) {
	var hdr [2]byte
	if _, err := io.ReadFull(br, hdr[:]); err != nil {
		return
	}
	nMethods := int(hdr[1])
	methods := make([]byte, nMethods)
	if _, err := io.ReadFull(br, methods); err != nil {
		return
	}
	// Reply: SOCKS5, NO AUTHENTICATION REQUIRED (0x00)
	if _, err := conn.Write([]byte{0x05, 0x00}); err != nil {
		return
	}

	var reqHdr [4]byte
	if _, err := io.ReadFull(br, reqHdr[:]); err != nil {
		return
	}
	if reqHdr[0] != 0x05 || reqHdr[1] != 0x01 { // Only CMD_CONNECT (0x01)
		_, _ = conn.Write([]byte{0x05, 0x07, 0x00, 0x01, 0, 0, 0, 0, 0, 0})
		return
	}

	var host string
	switch reqHdr[3] {
	case 0x01: // IPv4
		var ip4 [4]byte
		if _, err := io.ReadFull(br, ip4[:]); err != nil {
			return
		}
		host = net.IP(ip4[:]).String()
	case 0x03: // Domain name (remote DNS on VPS)
		lenByte, err := br.ReadByte()
		if err != nil {
			return
		}
		domain := make([]byte, int(lenByte))
		if _, err := io.ReadFull(br, domain); err != nil {
			return
		}
		host = string(domain)
	case 0x04: // IPv6
		var ip6 [16]byte
		if _, err := io.ReadFull(br, ip6[:]); err != nil {
			return
		}
		host = net.IP(ip6[:]).String()
	default:
		_, _ = conn.Write([]byte{0x05, 0x08, 0x00, 0x01, 0, 0, 0, 0, 0, 0})
		return
	}

	var portBuf [2]byte
	if _, err := io.ReadFull(br, portBuf[:]); err != nil {
		return
	}
	port := binary.BigEndian.Uint16(portBuf[:])
	targetAddr := net.JoinHostPort(host, strconv.Itoa(int(port)))

	tunnel, err := c.dialTunnel(targetAddr)
	if err != nil {
		c.logf("SOCKS5 tunnel error for %s: %v", targetAddr, err)
		_, _ = conn.Write([]byte{0x05, 0x04, 0x00, 0x01, 0, 0, 0, 0, 0, 0})
		return
	}
	defer tunnel.Close()

	// SOCKS5 success response
	if _, err := conn.Write([]byte{0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0}); err != nil {
		return
	}
	_ = conn.SetDeadline(time.Time{})

	relayBuffered(conn, br, tunnel)
}

// handleHTTPProxy handles both HTTP CONNECT (HTTPS tunneling) and plain HTTP proxy requests.
func (c *Client) handleHTTPProxy(conn net.Conn, br *bufio.Reader) {
	req, err := http.ReadRequest(br)
	if err != nil {
		return
	}

	if strings.EqualFold(req.Method, http.MethodConnect) {
		targetAddr := req.Host
		if !strings.Contains(targetAddr, ":") {
			targetAddr = net.JoinHostPort(targetAddr, "443")
		}
		tunnel, err := c.dialTunnel(targetAddr)
		if err != nil {
			c.logf("HTTP CONNECT tunnel error for %s: %v", targetAddr, err)
			_, _ = io.WriteString(conn, "HTTP/1.1 502 Bad Gateway\r\n\r\n")
			return
		}
		defer tunnel.Close()

		if _, err := io.WriteString(conn, "HTTP/1.1 200 Connection Established\r\n\r\n"); err != nil {
			return
		}
		_ = conn.SetDeadline(time.Time{})
		relayBuffered(conn, br, tunnel)
		return
	}

	// Plain HTTP proxy request (e.g. GET http://example.com/foo HTTP/1.1)
	targetHost := req.URL.Host
	if targetHost == "" {
		targetHost = req.Host
	}
	if targetHost == "" {
		_, _ = io.WriteString(conn, "HTTP/1.1 400 Bad Request\r\n\r\n")
		return
	}
	targetAddr := targetHost
	if _, _, err := net.SplitHostPort(targetAddr); err != nil {
		targetAddr = net.JoinHostPort(targetHost, "80")
	}

	tunnel, err := c.dialTunnel(targetAddr)
	if err != nil {
		c.logf("HTTP proxy tunnel error for %s: %v", targetAddr, err)
		_, _ = io.WriteString(conn, "HTTP/1.1 502 Bad Gateway\r\n\r\n")
		return
	}
	defer tunnel.Close()

	// Convert absolute-URI request into origin-form request for upstream HTTP server
	req.RequestURI = ""
	req.URL.Scheme = ""
	req.URL.Host = ""
	req.Header.Del("Proxy-Connection")
	req.Header.Del("Proxy-Authorization")

	_ = conn.SetDeadline(time.Time{})
	if err := req.Write(tunnel); err != nil {
		return
	}
	relayBuffered(conn, br, tunnel)
}

func relayBuffered(localConn net.Conn, br *bufio.Reader, tunnel *crypto.TunnelConn) {
	var wg sync.WaitGroup
	wg.Add(2)

	go func() {
		defer wg.Done()
		// Drain any buffered bytes in bufio.Reader first
		if buffered := br.Buffered(); buffered > 0 {
			buf := make([]byte, buffered)
			if n, err := br.Read(buf); n > 0 && err == nil {
				_, _ = tunnel.Write(buf[:n])
			}
		}
		_, _ = io.Copy(tunnel, localConn)
		_ = tunnel.Close()
	}()

	go func() {
		defer wg.Done()
		_, _ = io.Copy(localConn, tunnel)
		_ = localConn.Close()
	}()

	wg.Wait()
}
