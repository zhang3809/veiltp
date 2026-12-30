package config

import (
	"crypto/rand"
	"encoding/hex"
	"errors"
	"fmt"
	"net"
	"net/url"
	"strconv"
	"strings"
)

// EndpointConfig holds parsed client/server parameters from flags or a veil:// URI.
type EndpointConfig struct {
	ServerAddr string // host:port
	PSKHex     string // 64-char hex (32 bytes)
	PSK        []byte
	SNI        string // Camouflage SNI (e.g. www.microsoft.com)
	MaxPad     int    // Max random padding bytes (0-255)
	Tag        string // Optional node remark
}

// GeneratePSKHex generates a 256-bit (32-byte) cryptographic key encoded as 64 hex chars.
func GeneratePSKHex() (string, error) {
	var b [32]byte
	if _, err := rand.Read(b[:]); err != nil {
		return "", err
	}
	return hex.EncodeToString(b[:]), nil
}

// DecodePSK validates and decodes a 64-character hex PSK.
func DecodePSK(pskHex string) ([]byte, error) {
	pskHex = strings.TrimSpace(pskHex)
	b, err := hex.DecodeString(pskHex)
	if err != nil {
		return nil, fmt.Errorf("PSK must be hexadecimal: %w", err)
	}
	if len(b) != 32 {
		return nil, fmt.Errorf("PSK must be 32 bytes (64 hex chars), got %d bytes", len(b))
	}
	return b, nil
}

// BuildURI formats a shareable veil:// connection link.
// Format: veil://<psk_hex>@<host>:<port>?sni=<sni>&pad=<pad>#<tag>
func BuildURI(cfg EndpointConfig) string {
	q := url.Values{}
	if cfg.SNI != "" {
		q.Set("sni", cfg.SNI)
	}
	if cfg.MaxPad > 0 {
		q.Set("pad", strconv.Itoa(cfg.MaxPad))
	}
	tag := cfg.Tag
	if tag == "" {
		tag = "VeilTP-Direct"
	}
	u := fmt.Sprintf("veil://%s@%s", cfg.PSKHex, cfg.ServerAddr)
	if enc := q.Encode(); enc != "" {
		u += "?" + enc
	}
	u += "#" + url.PathEscape(tag)
	return u
}

// ParseURI parses a veil:// connection link into EndpointConfig.
func ParseURI(raw string) (*EndpointConfig, error) {
	raw = strings.TrimSpace(raw)
	if !strings.HasPrefix(raw, "veil://") {
		return nil, errors.New("URI must start with veil://")
	}
	u, err := url.Parse(raw)
	if err != nil {
		return nil, err
	}
	if u.User == nil || u.User.Username() == "" {
		return nil, errors.New("missing PSK in veil:// URI")
	}
	pskHex := u.User.Username()
	psk, err := DecodePSK(pskHex)
	if err != nil {
		return nil, err
	}
	if u.Host == "" {
		return nil, errors.New("missing server host:port in veil:// URI")
	}
	if _, _, err := net.SplitHostPort(u.Host); err != nil {
		return nil, fmt.Errorf("invalid host:port %q: %w", u.Host, err)
	}

	sni := u.Query().Get("sni")
	if sni == "" {
		sni = "www.microsoft.com"
	}
	maxPad := 64
	if padStr := u.Query().Get("pad"); padStr != "" {
		if v, err := strconv.Atoi(padStr); err == nil && v >= 0 && v <= 255 {
			maxPad = v
		}
	}
	tag, _ := url.PathUnescape(u.Fragment)

	return &EndpointConfig{
		ServerAddr: u.Host,
		PSKHex:     pskHex,
		PSK:        psk,
		SNI:        sni,
		MaxPad:     maxPad,
		Tag:        tag,
	}, nil
}
