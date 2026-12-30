package server

import (
	"errors"
	"fmt"
	"io"
	"log"
	"net"
	"sync"
	"time"

	"veiltp/internal/protocol"
)

// Options configures a VeilTP server instance.
type Options struct {
	ListenAddr    string
	PSK           []byte
	FallbackAddr  string // e.g., "www.microsoft.com:443"
	MaxPad        int
	AllowLoopback bool // false in production to prevent local/metadata SSRF
	Quiet         bool
}

// Server listens for VeilTP connections and transparently relays active probes to FallbackAddr.
type Server struct {
	opts        Options
	replay      *protocol.ReplayCache
	fallbackSem chan struct{}
	mu          sync.Mutex
	ln          net.Listener
}

func New(opts Options) *Server {
	if opts.MaxPad <= 0 {
		opts.MaxPad = 64
	}
	return &Server{
		opts:        opts,
		replay:      protocol.NewReplayCache(),
		fallbackSem: make(chan struct{}, 32), // Bound simultaneous fallback relays against FD exhaustion
	}
}

func (s *Server) logf(format string, args ...any) {
	if !s.opts.Quiet {
		log.Printf("[veiltp-server] "+format, args...)
	}
}

// ListenAndServe starts accepting TCP connections on opts.ListenAddr.
func (s *Server) ListenAndServe() error {
	ln, err := net.Listen("tcp", s.opts.ListenAddr)
	if err != nil {
		return err
	}
	return s.Serve(ln)
}

// Serve accepts connections on an existing net.Listener.
func (s *Server) Serve(ln net.Listener) error {
	s.mu.Lock()
	s.ln = ln
	s.mu.Unlock()
	s.logf("listening on %s (camouflage fallback -> %s)", ln.Addr().String(), s.opts.FallbackAddr)
	for {
		conn, err := ln.Accept()
		if err != nil {
			if errors.Is(err, net.ErrClosed) {
				return nil
			}
			continue
		}
		go s.handleConn(conn)
	}
}

// Close stops the server listener.
func (s *Server) Close() error {
	s.mu.Lock()
	ln := s.ln
	s.mu.Unlock()
	if ln != nil {
		return ln.Close()
	}
	return nil
}

func (s *Server) handleConn(conn net.Conn) {
	tunnel, targetAddr, err := protocol.ServerAcceptHandshake(conn, s.opts.PSK, s.opts.MaxPad, s.replay)
	if err != nil {
		var probeErr *protocol.ProbeFallbackError
		if errors.As(err, &probeErr) {
			s.handleFallback(conn, probeErr.CapturedBytes, probeErr.Reason)
			return
		}
		_ = conn.Close()
		return
	}
	defer tunnel.Close()

	if !s.opts.AllowLoopback {
		if err := checkTargetSafe(targetAddr); err != nil {
			s.logf("blocked unsafe target %q from %s: %v", targetAddr, conn.RemoteAddr(), err)
			return
		}
	}

	upstream, err := net.DialTimeout("tcp", targetAddr, 10*time.Second)
	if err != nil {
		s.logf("dial target %s failed: %v", targetAddr, err)
		return
	}
	defer upstream.Close()

	pipeBidirectional(tunnel, upstream)
}

func checkTargetSafe(targetAddr string) error {
	host, _, err := net.SplitHostPort(targetAddr)
	if err != nil {
		return err
	}
	if ip := net.ParseIP(host); ip != nil {
		if ip.IsLoopback() || ip.IsLinkLocalUnicast() || ip.IsUnspecified() {
			return fmt.Errorf("restricted IP target %s", ip.String())
		}
	} else if host == "localhost" {
		return errors.New("localhost target restricted")
	}
	return nil
}

func (s *Server) handleFallback(clientConn net.Conn, initialBytes []byte, reason string) {
	defer clientConn.Close()
	if s.opts.FallbackAddr == "" {
		return
	}

	select {
	case s.fallbackSem <- struct{}{}:
		defer func() { <-s.fallbackSem }()
	default:
		// Fallback concurrency cap reached
		return
	}

	s.logf("probe/unauth from %s (%s) -> transparent relay to %s", clientConn.RemoteAddr(), reason, s.opts.FallbackAddr)

	fbConn, err := net.DialTimeout("tcp", s.opts.FallbackAddr, 6*time.Second)
	if err != nil {
		return
	}
	defer fbConn.Close()

	_ = clientConn.SetDeadline(time.Now().Add(30 * time.Second))
	_ = fbConn.SetDeadline(time.Now().Add(30 * time.Second))

	if len(initialBytes) > 0 {
		if _, err := fbConn.Write(initialBytes); err != nil {
			return
		}
	}

	pipeBidirectional(clientConn, fbConn)
}

func pipeBidirectional(a io.ReadWriteCloser, b io.ReadWriteCloser) {
	var wg sync.WaitGroup
	wg.Add(2)
	go func() {
		defer wg.Done()
		_, _ = io.Copy(b, a)
		_ = b.Close()
	}()
	go func() {
		defer wg.Done()
		_, _ = io.Copy(a, b)
		_ = a.Close()
	}()
	wg.Wait()
}
