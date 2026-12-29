package crypto

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"sync"
)

const (
	// TLS 1.2/1.3 Application Data record header constants
	TLSRecordAppData = 0x17
	TLSVersion12     = 0x0303

	// Frame types inside encrypted payload
	FrameData  byte = 0x01
	FrameClose byte = 0x02
	FramePing  byte = 0x03

	// MaxPayloadSize keeps TLS record well under 16KB standard TLS record limit
	MaxPayloadSize = 12288
	MaxRecordSize  = 16384 + 256
	GCMTagSize     = 16
)

// HKDFSHA256 implements RFC 5869 Extract-and-Expand using HMAC-SHA256.
func HKDFSHA256(ikm, salt, info []byte, length int) ([]byte, error) {
	if length <= 0 || length > 255*sha256.Size {
		return nil, errors.New("invalid hkdf output length")
	}
	if len(salt) == 0 {
		salt = make([]byte, sha256.Size)
	}
	extractor := hmac.New(sha256.New, salt)
	extractor.Write(ikm)
	prk := extractor.Sum(nil)

	out := make([]byte, 0, length)
	var prev []byte
	var counter byte = 1
	for len(out) < length {
		h := hmac.New(sha256.New, prk)
		h.Write(prev)
		h.Write(info)
		h.Write([]byte{counter})
		prev = h.Sum(nil)
		out = append(out, prev...)
		counter++
	}
	return out[:length], nil
}

// SessionKeys holds directional keys and base IVs for Client->Server and Server->Client.
type SessionKeys struct {
	ClientToServerKey [32]byte
	ClientToServerIV  [12]byte
	ServerToClientKey [32]byte
	ServerToClientIV  [12]byte
	ServerAuthProof   [32]byte
}

// DeriveSessionKeys derives directional AES-256-GCM keys from ECDH shared secret + PSK.
func DeriveSessionKeys(sharedSecret, psk, clientRandom, serverRandom []byte) (*SessionKeys, error) {
	ikm := make([]byte, 0, len(sharedSecret)+len(psk))
	ikm = append(ikm, sharedSecret...)
	ikm = append(ikm, psk...)

	salt := make([]byte, 0, len(clientRandom)+len(serverRandom))
	salt = append(salt, clientRandom...)
	salt = append(salt, serverRandom...)

	material, err := HKDFSHA256(ikm, salt, []byte("veiltp-v1-session-keys"), 32+12+32+12+32)
	if err != nil {
		return nil, err
	}

	sk := &SessionKeys{}
	copy(sk.ClientToServerKey[:], material[0:32])
	copy(sk.ClientToServerIV[:], material[32:44])
	copy(sk.ServerToClientKey[:], material[44:76])
	copy(sk.ServerToClientIV[:], material[76:88])
	copy(sk.ServerAuthProof[:], material[88:120])
	return sk, nil
}

// TunnelConn wraps a net.Conn (io.ReadWriteCloser) with TLS ApplicationData framing,
// monotonic nonce AES-256-GCM encryption, and randomized anti-fingerprint padding.
type TunnelConn struct {
	rwc     io.ReadWriteCloser
	readAE  cipher.AEAD
	writeAE cipher.AEAD
	readIV  [12]byte
	writeIV [12]byte
	readSeq uint64
	writSeq uint64
	maxPad  int

	readMu  sync.Mutex
	writeMu sync.Mutex
	readBuf []byte
}

// NewTunnelConn initializes a bidirectional AEAD stream tunnel.
func NewTunnelConn(rwc io.ReadWriteCloser, readKey [32]byte, readIV [12]byte, writeKey [32]byte, writeIV [12]byte, maxPad int) (*TunnelConn, error) {
	rBlock, err := aes.NewCipher(readKey[:])
	if err != nil {
		return nil, err
	}
	rAEAD, err := cipher.NewGCM(rBlock)
	if err != nil {
		return nil, err
	}

	wBlock, err := aes.NewCipher(writeKey[:])
	if err != nil {
		return nil, err
	}
	wAEAD, err := cipher.NewGCM(wBlock)
	if err != nil {
		return nil, err
	}

	if maxPad < 0 {
		maxPad = 0
	}
	if maxPad > 255 {
		maxPad = 255
	}

	return &TunnelConn{
		rwc:     rwc,
		readAE:  rAEAD,
		writeAE: wAEAD,
		readIV:  readIV,
		writeIV: writeIV,
		maxPad:  maxPad,
	}, nil
}

func makeNonce(baseIV [12]byte, seq uint64) [12]byte {
	var nonce [12]byte
	copy(nonce[:], baseIV[:])
	var seqBytes [8]byte
	binary.BigEndian.PutUint64(seqBytes[:], seq)
	for i := 0; i < 8; i++ {
		nonce[4+i] ^= seqBytes[i]
	}
	return nonce
}

// WriteFrame encrypts and writes a single framed record disguised as TLS 1.3 Application Data.
func (tc *TunnelConn) WriteFrame(frameType byte, payload []byte) error {
	tc.writeMu.Lock()
	defer tc.writeMu.Unlock()

	if len(payload) > MaxPayloadSize {
		return fmt.Errorf("payload exceeds max size %d", MaxPayloadSize)
	}

	padLen := 0
	// Apply randomized padding predominantly to smaller packets (< 1024B) to hide length signatures
	if tc.maxPad > 0 && len(payload) < 1024 {
		var rb [1]byte
		if _, err := rand.Read(rb[:]); err == nil {
			padLen = int(rb[0]) % (tc.maxPad + 1)
		}
	}

	// Inner plaintext: [type:1][payloadLen:2][padLen:1][payload][randomPad]
	plainLen := 4 + len(payload) + padLen
	plain := make([]byte, plainLen)
	plain[0] = frameType
	binary.BigEndian.PutUint16(plain[1:3], uint16(len(payload)))
	plain[3] = byte(padLen)
	copy(plain[4:4+len(payload)], payload)
	if padLen > 0 {
		_, _ = rand.Read(plain[4+len(payload):])
	}

	recordBodyLen := plainLen + GCMTagSize
	// TLS 5-byte record header serves as AEAD Additional Authenticated Data (AAD)
	var header [5]byte
	header[0] = TLSRecordAppData
	binary.BigEndian.PutUint16(header[1:3], TLSVersion12)
	binary.BigEndian.PutUint16(header[3:5], uint16(recordBodyLen))

	nonce := makeNonce(tc.writeIV, tc.writSeq)
	tc.writSeq++

	out := make([]byte, 5, 5+recordBodyLen)
	copy(out, header[:])
	out = tc.writeAE.Seal(out, nonce[:], plain, header[:])

	_, err := tc.rwc.Write(out)
	return err
}

// Write implements io.Writer, splitting data into MaxPayloadSize TLS ApplicationData frames.
func (tc *TunnelConn) Write(p []byte) (int, error) {
	total := 0
	for len(p) > 0 {
		chunk := p
		if len(chunk) > MaxPayloadSize {
			chunk = p[:MaxPayloadSize]
		}
		if err := tc.WriteFrame(FrameData, chunk); err != nil {
			return total, err
		}
		total += len(chunk)
		p = p[len(chunk):]
	}
	return total, nil
}

// Read implements io.Reader, decrypting TLS ApplicationData frames transparently.
func (tc *TunnelConn) Read(p []byte) (int, error) {
	tc.readMu.Lock()
	defer tc.readMu.Unlock()

	if len(tc.readBuf) > 0 {
		n := copy(p, tc.readBuf)
		tc.readBuf = tc.readBuf[n:]
		return n, nil
	}

	for {
		var header [5]byte
		if _, err := io.ReadFull(tc.rwc, header[:]); err != nil {
			return 0, err
		}
		if header[0] != TLSRecordAppData {
			return 0, fmt.Errorf("unexpected TLS record type: 0x%02x", header[0])
		}
		bodyLen := int(binary.BigEndian.Uint16(header[3:5]))
		if bodyLen < 4+GCMTagSize || bodyLen > MaxRecordSize {
			return 0, fmt.Errorf("invalid TLS record length: %d", bodyLen)
		}

		cipherBuf := make([]byte, bodyLen)
		if _, err := io.ReadFull(tc.rwc, cipherBuf); err != nil {
			return 0, err
		}

		nonce := makeNonce(tc.readIV, tc.readSeq)
		tc.readSeq++

		plain, err := tc.readAE.Open(cipherBuf[:0], nonce[:], cipherBuf, header[:])
		if err != nil {
			return 0, fmt.Errorf("AEAD decryption failed: %w", err)
		}
		if len(plain) < 4 {
			return 0, errors.New("malformed inner frame")
		}

		frameType := plain[0]
		payloadLen := int(binary.BigEndian.Uint16(plain[1:3]))
		padLen := int(plain[3])
		if 4+payloadLen+padLen != len(plain) {
			return 0, errors.New("inner frame length mismatch")
		}

		switch frameType {
		case FrameClose:
			return 0, io.EOF
		case FramePing:
			continue
		case FrameData:
			if payloadLen == 0 {
				continue
			}
			payload := plain[4 : 4+payloadLen]
			n := copy(p, payload)
			if n < len(payload) {
				tc.readBuf = append(tc.readBuf[:0], payload[n:]...)
			}
			return n, nil
		default:
			return 0, fmt.Errorf("unknown frame type: 0x%02x", frameType)
		}
	}
}

// Close sends a clean encrypted close frame and closes the underlying transport.
func (tc *TunnelConn) Close() error {
	_ = tc.WriteFrame(FrameClose, nil)
	return tc.rwc.Close()
}
