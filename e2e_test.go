package veiltp_test

import (
	"bytes"
	"encoding/binary"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strconv"
	"testing"
	"time"

	"veiltp/internal/client"
	"veiltp/internal/config"
	"veiltp/internal/server"
)

func TestEndToEndTunnelAndProbeFallback(t *testing.T) {
	// 1. Upstream target HTTP server
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("X-Tunnel", "VeilTP-OK")
		_, _ = w.Write([]byte("hello-through-veiltp:" + r.URL.Path))
	}))
	defer upstream.Close()

	// 2. Upstream raw TCP echo server (to test large multi-frame payloads over SOCKS5)
	echoLn, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer echoLn.Close()
	go func() {
		for {
			c, err := echoLn.Accept()
			if err != nil {
				return
			}
			go func(conn net.Conn) {
				defer conn.Close()
				_, _ = io.Copy(conn, conn)
			}(c)
		}
	}()

	// 3. Mock camouflage fallback server (simulates www.microsoft.com:443 receiving probed bytes)
	fallbackLn, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer fallbackLn.Close()
	go func() {
		for {
			c, err := fallbackLn.Accept()
			if err != nil {
				return
			}
			go func(conn net.Conn) {
				defer conn.Close()
				var reqBuf bytes.Buffer
				tmp := make([]byte, 256)
				for {
					n, err := conn.Read(tmp)
					if n > 0 {
						reqBuf.Write(tmp[:n])
						if bytes.Contains(reqBuf.Bytes(), []byte("\r\n\r\n")) {
							break
						}
					}
					if err != nil {
						break
					}
				}
				_, _ = conn.Write(append([]byte("FALLBACK_CAMOUFLAGE:"), reqBuf.Bytes()...))
			}(c)
		}
	}()

	// 4. Start VeilTP Server
	pskHex, err := config.GeneratePSKHex()
	if err != nil {
		t.Fatal(err)
	}
	psk, err := config.DecodePSK(pskHex)
	if err != nil {
		t.Fatal(err)
	}

	srvLn, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	srv := server.New(server.Options{
		PSK:           psk,
		FallbackAddr:  fallbackLn.Addr().String(),
		MaxPad:        64,
		AllowLoopback: true,
		Quiet:         true,
	})
	defer srv.Close()
	go func() { _ = srv.Serve(srvLn) }()

	// Verify URI round-trip
	uri := config.BuildURI(config.EndpointConfig{
		ServerAddr: srvLn.Addr().String(),
		PSKHex:     pskHex,
		SNI:        "www.microsoft.com",
		MaxPad:     64,
		Tag:        "TestNode",
	})
	parsedCfg, err := config.ParseURI(uri)
	if err != nil {
		t.Fatalf("ParseURI failed: %v", err)
	}

	// 5. Start VeilTP Local Client Proxy (dual SOCKS5 + HTTP)
	cliLn, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	cli := client.New(client.Options{
		ServerAddr: parsedCfg.ServerAddr,
		PSK:        parsedCfg.PSK,
		SNI:        parsedCfg.SNI,
		MaxPad:     parsedCfg.MaxPad,
		Quiet:      true,
	})
	defer cli.Close()
	go func() { _ = cli.Serve(cliLn) }()

	// --- Test A: HTTP Proxy mode via VeilTP ---
	proxyURL, _ := url.Parse("http://" + cliLn.Addr().String())
	httpClient := &http.Client{
		Transport: &http.Transport{Proxy: http.ProxyURL(proxyURL)},
		Timeout:   5 * time.Second,
	}
	resp, err := httpClient.Get(upstream.URL + "/secret-path")
	if err != nil {
		t.Fatalf("HTTP proxy request failed: %v", err)
	}
	body, _ := io.ReadAll(resp.Body)
	_ = resp.Body.Close()
	if string(body) != "hello-through-veiltp:/secret-path" {
		t.Fatalf("unexpected HTTP body: %q", string(body))
	}

	// --- Test B: HTTP CONNECT tunnel mode via VeilTP ---
	connectConn, err := net.DialTimeout("tcp", cliLn.Addr().String(), 3*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	defer connectConn.Close()
	_, _ = io.WriteString(connectConn, "CONNECT "+echoLn.Addr().String()+" HTTP/1.1\r\nHost: "+echoLn.Addr().String()+"\r\n\r\n")
	respBuf := make([]byte, 128)
	n, err := connectConn.Read(respBuf)
	if err != nil || !bytes.Contains(respBuf[:n], []byte("200 Connection Established")) {
		t.Fatalf("CONNECT failed: %v / %q", err, string(respBuf[:n]))
	}
	// Send 40KB payload across multiple padded TLS ApplicationData AEAD records
	largePayload := bytes.Repeat([]byte("VeilTP-Encrypted-Stream-Block!"), 1400)
	go func() { _, _ = connectConn.Write(largePayload) }()
	echoed := make([]byte, len(largePayload))
	if _, err := io.ReadFull(connectConn, echoed); err != nil {
		t.Fatalf("failed reading large echoed payload: %v", err)
	}
	if !bytes.Equal(echoed, largePayload) {
		t.Fatal("echoed payload mismatch")
	}

	// --- Test C: SOCKS5 mode on the exact same client port ---
	s5Conn, err := net.DialTimeout("tcp", cliLn.Addr().String(), 3*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	defer s5Conn.Close()
	// Greeting: VER=5, NMETHODS=1, NO_AUTH=0
	_, _ = s5Conn.Write([]byte{0x05, 0x01, 0x00})
	var s5Greet [2]byte
	if _, err := io.ReadFull(s5Conn, s5Greet[:]); err != nil || s5Greet != [2]byte{0x05, 0x00} {
		t.Fatalf("SOCKS5 greeting failed: %v %v", err, s5Greet)
	}
	host, portStr, _ := net.SplitHostPort(echoLn.Addr().String())
	portNum, _ := strconv.Atoi(portStr)
	ip4 := net.ParseIP(host).To4()
	var s5Req bytes.Buffer
	s5Req.Write([]byte{0x05, 0x01, 0x00, 0x01})
	s5Req.Write(ip4)
	_ = binary.Write(&s5Req, binary.BigEndian, uint16(portNum))
	_, _ = s5Conn.Write(s5Req.Bytes())

	var s5Resp [10]byte
	if _, err := io.ReadFull(s5Conn, s5Resp[:]); err != nil || s5Resp[1] != 0x00 {
		t.Fatalf("SOCKS5 connect failed: %v %v", err, s5Resp)
	}
	msg := []byte("socks5-payload-check")
	_, _ = s5Conn.Write(msg)
	s5Echo := make([]byte, len(msg))
	if _, err := io.ReadFull(s5Conn, s5Echo); err != nil || !bytes.Equal(s5Echo, msg) {
		t.Fatalf("SOCKS5 echo mismatch: %v %q", err, string(s5Echo))
	}

	// --- Test D: Active Prober / Censor hitting VeilTP server directly -> Seamless Fallback ---
	probeConn, err := net.DialTimeout("tcp", srvLn.Addr().String(), 3*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	defer probeConn.Close()
	probePayload := []byte("GET / HTTP/1.1\r\nHost: probe\r\n\r\n")
	_, _ = probeConn.Write(probePayload)
	fbReply, err := io.ReadAll(probeConn)
	if err != nil {
		t.Fatalf("fallback read error: %v", err)
	}
	expectedFB := append([]byte("FALLBACK_CAMOUFLAGE:"), probePayload...)
	if !bytes.Equal(fbReply, expectedFB) {
		t.Fatalf("active probe fallback failed: got %q, want %q", string(fbReply), string(expectedFB))
	}

	// --- Test E: Wrong PSK Client -> Diverted to Fallback (no fingerprint leak!) ---
	wrongPSKHex, _ := config.GeneratePSKHex()
	wrongPSK, _ := config.DecodePSK(wrongPSKHex)
	badCliLn, _ := net.Listen("tcp", "127.0.0.1:0")
	badCli := client.New(client.Options{
		ServerAddr: srvLn.Addr().String(),
		PSK:        wrongPSK,
		SNI:        "www.microsoft.com",
		Quiet:      true,
	})
	defer badCli.Close()
	go func() { _ = badCli.Serve(badCliLn) }()

	badProxyURL, _ := url.Parse("http://" + badCliLn.Addr().String())
	badHTTPClient := &http.Client{
		Transport: &http.Transport{Proxy: http.ProxyURL(badProxyURL)},
		Timeout:   2 * time.Second,
	}
	badResp, err := badHTTPClient.Get(upstream.URL)
	if err == nil && badResp.StatusCode == http.StatusOK {
		t.Fatal("expected wrong PSK client to be rejected/diverted, but succeeded")
	}
}
