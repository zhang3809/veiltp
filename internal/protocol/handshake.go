package protocol

import (
	"bytes"
	"crypto/ecdh"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"net"
	"sync"
	"time"

	"veiltp/internal/crypto"
)

const (
	TLSRecordHandshake        = 0x16
	TLSRecordChangeCipherSpec = 0x14
	HandshakeClientHello      = 0x01
	HandshakeServerHello      = 0x02

	ExtServerName          uint16 = 0x0000
	ExtSupportedGroups     uint16 = 0x000a
	ExtSignatureAlgorithms uint16 = 0x000d
	ExtSupportedVersions   uint16 = 0x002b
	ExtKeyShare            uint16 = 0x0033

	GroupX25519 uint16 = 0x001d

	MaxClockSkewSeconds = 120
)

// ReplayCache prevents replay of captured ClientHello SessionIDs within the clock skew window.
type ReplayCache struct {
	mu      sync.Mutex
	entries map[[32]byte]int64
}

func NewReplayCache() *ReplayCache {
	return &ReplayCache{
		entries: make(map[[32]byte]int64),
	}
}

// CheckAndAdd returns false if token was already seen; otherwise records it and returns true.
func (rc *ReplayCache) CheckAndAdd(token [32]byte, nowUnix int64) bool {
	rc.mu.Lock()
	defer rc.mu.Unlock()

	// Periodic lazy eviction
	if len(rc.entries) > 4096 {
		cutoff := nowUnix - (MaxClockSkewSeconds * 2)
		for k, ts := range rc.entries {
			if ts < cutoff {
				delete(rc.entries, k)
			}
		}
	}
	if ts, exists := rc.entries[token]; exists {
		if nowUnix-ts <= MaxClockSkewSeconds*2 {
			return false
		}
	}
	rc.entries[token] = nowUnix
	return true
}

func maskTimestamp(psk []byte, randTail24 []byte, unixSec uint64) [8]byte {
	h := hmac.New(sha256.New, psk)
	h.Write([]byte("veiltp-v1-ts-mask"))
	h.Write(randTail24)
	mask := h.Sum(nil)
	var out [8]byte
	binary.BigEndian.PutUint64(out[:], unixSec)
	for i := 0; i < 8; i++ {
		out[i] ^= mask[i]
	}
	return out
}

func unmaskTimestamp(psk []byte, clientRandom [32]byte) uint64 {
	h := hmac.New(sha256.New, psk)
	h.Write([]byte("veiltp-v1-ts-mask"))
	h.Write(clientRandom[8:32])
	mask := h.Sum(nil)
	var raw [8]byte
	for i := 0; i < 8; i++ {
		raw[i] = clientRandom[i] ^ mask[i]
	}
	return binary.BigEndian.Uint64(raw[:])
}

func computeClientAuthSessionID(psk []byte, clientRandom [32]byte, clientPub []byte, sni string) [32]byte {
	h := hmac.New(sha256.New, psk)
	h.Write([]byte("veiltp-v1-client-auth"))
	h.Write(clientRandom[:])
	h.Write(clientPub)
	h.Write([]byte(sni))
	var out [32]byte
	copy(out[:], h.Sum(nil))
	return out
}

// buildTLS13ClientHello constructs a wire-valid TLS 1.3 ClientHello packet.
func buildTLS13ClientHello(clientRandom [32]byte, sessionID [32]byte, clientPub []byte, sni string) []byte {
	var exts bytes.Buffer

	// 1. Extension: server_name (0x0000)
	if sni != "" {
		sniBytes := []byte(sni)
		var sniExt bytes.Buffer
		_ = binary.Write(&sniExt, binary.BigEndian, uint16(len(sniBytes)+3)) // ServerNameList len
		sniExt.WriteByte(0x00)                                               // host_name type
		_ = binary.Write(&sniExt, binary.BigEndian, uint16(len(sniBytes)))
		sniExt.Write(sniBytes)

		_ = binary.Write(&exts, binary.BigEndian, ExtServerName)
		_ = binary.Write(&exts, binary.BigEndian, uint16(sniExt.Len()))
		exts.Write(sniExt.Bytes())
	}

	// 2. Extension: supported_groups (0x000a) -> x25519 (0x001d), secp256r1 (0x0017)
	_ = binary.Write(&exts, binary.BigEndian, ExtSupportedGroups)
	_ = binary.Write(&exts, binary.BigEndian, uint16(6))
	_ = binary.Write(&exts, binary.BigEndian, uint16(4))
	_ = binary.Write(&exts, binary.BigEndian, GroupX25519)
	_ = binary.Write(&exts, binary.BigEndian, uint16(0x0017))

	// 3. Extension: signature_algorithms (0x000d)
	sigAlgs := []uint16{0x0403, 0x0804, 0x0401, 0x0807}
	_ = binary.Write(&exts, binary.BigEndian, ExtSignatureAlgorithms)
	_ = binary.Write(&exts, binary.BigEndian, uint16(2+len(sigAlgs)*2))
	_ = binary.Write(&exts, binary.BigEndian, uint16(len(sigAlgs)*2))
	for _, sa := range sigAlgs {
		_ = binary.Write(&exts, binary.BigEndian, sa)
	}

	// 4. Extension: supported_versions (0x002b) -> TLS 1.3 (0x0304), TLS 1.2 (0x0303)
	_ = binary.Write(&exts, binary.BigEndian, ExtSupportedVersions)
	_ = binary.Write(&exts, binary.BigEndian, uint16(5))
	exts.WriteByte(4)
	_ = binary.Write(&exts, binary.BigEndian, uint16(0x0304))
	_ = binary.Write(&exts, binary.BigEndian, uint16(0x0303))

	// 5. Extension: key_share (0x0033) -> X25519 32-byte public key
	var ksExt bytes.Buffer
	_ = binary.Write(&ksExt, binary.BigEndian, uint16(2+2+len(clientPub)))
	_ = binary.Write(&ksExt, binary.BigEndian, GroupX25519)
	_ = binary.Write(&ksExt, binary.BigEndian, uint16(len(clientPub)))
	ksExt.Write(clientPub)

	_ = binary.Write(&exts, binary.BigEndian, ExtKeyShare)
	_ = binary.Write(&exts, binary.BigEndian, uint16(ksExt.Len()))
	exts.Write(ksExt.Bytes())

	// Assemble ClientHello body
	var chBody bytes.Buffer
	_ = binary.Write(&chBody, binary.BigEndian, uint16(0x0303)) // legacy_version TLS 1.2
	chBody.Write(clientRandom[:])
	chBody.WriteByte(32)
	chBody.Write(sessionID[:])

	// Standard TLS 1.3 cipher suites + GREASE-free browser suites
	suites := []uint16{0x1301, 0x1302, 0x1303, 0xc02b, 0xc02f}
	_ = binary.Write(&chBody, binary.BigEndian, uint16(len(suites)*2))
	for _, cs := range suites {
		_ = binary.Write(&chBody, binary.BigEndian, cs)
	}

	// Compression methods: null (0x00)
	chBody.WriteByte(1)
	chBody.WriteByte(0x00)

	// Extensions block
	_ = binary.Write(&exts, binary.BigEndian, uint16(0x0015)) // TLS padding extension for realistic size
	var padSizeBuf [1]byte
	_, _ = rand.Read(padSizeBuf[:])
	padExtLen := 16 + int(padSizeBuf[0]%48)
	_ = binary.Write(&exts, binary.BigEndian, uint16(padExtLen))
	exts.Write(make([]byte, padExtLen))

	_ = binary.Write(&chBody, binary.BigEndian, uint16(exts.Len()))
	chBody.Write(exts.Bytes())

	// Handshake message wrapper: [0x01][3-byte len][chBody]
	hsLen := chBody.Len()
	var recordBody bytes.Buffer
	recordBody.WriteByte(HandshakeClientHello)
	recordBody.WriteByte(byte(hsLen >> 16))
	recordBody.WriteByte(byte(hsLen >> 8))
	recordBody.WriteByte(byte(hsLen))
	recordBody.Write(chBody.Bytes())

	// Outer TLS record: [0x16][0x03 0x01][2-byte len][recordBody]
	var pkt bytes.Buffer
	pkt.WriteByte(TLSRecordHandshake)
	_ = binary.Write(&pkt, binary.BigEndian, uint16(0x0301))
	_ = binary.Write(&pkt, binary.BigEndian, uint16(recordBody.Len()))
	pkt.Write(recordBody.Bytes())
	return pkt.Bytes()
}

type parsedClientHello struct {
	clientRandom [32]byte
	sessionID    [32]byte
	clientPub    []byte
	sni          string
}

func parseTLS13ClientHello(recordBody []byte) (*parsedClientHello, error) {
	if len(recordBody) < 4 || recordBody[0] != HandshakeClientHello {
		return nil, errors.New("not a ClientHello handshake")
	}
	hsLen := int(recordBody[1])<<16 | int(recordBody[2])<<8 | int(recordBody[3])
	if 4+hsLen != len(recordBody) {
		return nil, errors.New("handshake length mismatch")
	}
	b := recordBody[4:]
	if len(b) < 2+32+1 {
		return nil, errors.New("ClientHello too short")
	}
	// Skip legacy_version (2B)
	var out parsedClientHello
	copy(out.clientRandom[:], b[2:34])
	sidLen := int(b[34])
	if sidLen != 32 || len(b) < 35+sidLen+2 {
		return nil, errors.New("unexpected session_id length")
	}
	copy(out.sessionID[:], b[35:35+32])
	pos := 35 + 32

	csLen := int(binary.BigEndian.Uint16(b[pos : pos+2]))
	pos += 2 + csLen
	if pos >= len(b) {
		return nil, errors.New("truncated cipher suites")
	}
	compLen := int(b[pos])
	pos += 1 + compLen
	if pos+2 > len(b) {
		return nil, errors.New("missing extensions")
	}
	extTotalLen := int(binary.BigEndian.Uint16(b[pos : pos+2]))
	pos += 2
	if pos+extTotalLen > len(b) {
		return nil, errors.New("truncated extensions")
	}

	exts := b[pos : pos+extTotalLen]
	for len(exts) >= 4 {
		extType := binary.BigEndian.Uint16(exts[0:2])
		extLen := int(binary.BigEndian.Uint16(exts[2:4]))
		if 4+extLen > len(exts) {
			return nil, errors.New("malformed extension")
		}
		extData := exts[4 : 4+extLen]
		exts = exts[4+extLen:]

		switch extType {
		case ExtServerName:
			if len(extData) >= 5 && extData[2] == 0x00 {
				nameLen := int(binary.BigEndian.Uint16(extData[3:5]))
				if 5+nameLen <= len(extData) {
					out.sni = string(extData[5 : 5+nameLen])
				}
			}
		case ExtKeyShare:
			if len(extData) >= 2 {
				ksListLen := int(binary.BigEndian.Uint16(extData[0:2]))
				if 2+ksListLen <= len(extData) {
					ksEntries := extData[2 : 2+ksListLen]
					for len(ksEntries) >= 4 {
						grp := binary.BigEndian.Uint16(ksEntries[0:2])
						kLen := int(binary.BigEndian.Uint16(ksEntries[2:4]))
						if 4+kLen > len(ksEntries) {
							break
						}
						if grp == GroupX25519 && kLen == 32 {
							out.clientPub = append([]byte(nil), ksEntries[4:4+32]...)
						}
						ksEntries = ksEntries[4+kLen:]
					}
				}
			}
		}
	}

	if len(out.clientPub) != 32 {
		return nil, errors.New("missing X25519 key_share")
	}
	return &out, nil
}

// buildTLS13ServerHelloAndCCS builds a valid TLS 1.3 ServerHello followed by ChangeCipherSpec.
func buildTLS13ServerHelloAndCCS(serverRandom [32]byte, sessionID [32]byte, serverPub []byte) []byte {
	var exts bytes.Buffer

	// supported_versions: TLS 1.3 (0x0304)
	_ = binary.Write(&exts, binary.BigEndian, ExtSupportedVersions)
	_ = binary.Write(&exts, binary.BigEndian, uint16(2))
	_ = binary.Write(&exts, binary.BigEndian, uint16(0x0304))

	// key_share: GroupX25519 + 32-byte serverPub
	_ = binary.Write(&exts, binary.BigEndian, ExtKeyShare)
	_ = binary.Write(&exts, binary.BigEndian, uint16(2+2+len(serverPub)))
	_ = binary.Write(&exts, binary.BigEndian, GroupX25519)
	_ = binary.Write(&exts, binary.BigEndian, uint16(len(serverPub)))
	exts.Write(serverPub)

	var shBody bytes.Buffer
	_ = binary.Write(&shBody, binary.BigEndian, uint16(0x0303))
	shBody.Write(serverRandom[:])
	shBody.WriteByte(32)
	shBody.Write(sessionID[:])
	_ = binary.Write(&shBody, binary.BigEndian, uint16(0x1301)) // TLS_AES_128_GCM_SHA256 wire label
	shBody.WriteByte(0x00)                                      // compression method null
	_ = binary.Write(&shBody, binary.BigEndian, uint16(exts.Len()))
	shBody.Write(exts.Bytes())

	hsLen := shBody.Len()
	var hsRecord bytes.Buffer
	hsRecord.WriteByte(HandshakeServerHello)
	hsRecord.WriteByte(byte(hsLen >> 16))
	hsRecord.WriteByte(byte(hsLen >> 8))
	hsRecord.WriteByte(byte(hsLen))
	hsRecord.Write(shBody.Bytes())

	var pkt bytes.Buffer
	// TLS Record 1: ServerHello
	pkt.WriteByte(TLSRecordHandshake)
	_ = binary.Write(&pkt, binary.BigEndian, uint16(0x0303))
	_ = binary.Write(&pkt, binary.BigEndian, uint16(hsRecord.Len()))
	pkt.Write(hsRecord.Bytes())

	// TLS Record 2: ChangeCipherSpec (standard TLS 1.3 middlebox compatibility record)
	pkt.Write([]byte{TLSRecordChangeCipherSpec, 0x03, 0x03, 0x00, 0x01, 0x01})
	return pkt.Bytes()
}

func parseTLS13ServerHello(conn io.Reader, expectedSessionID [32]byte) ([32]byte, []byte, error) {
	var serverRandom [32]byte
	var header [5]byte
	if _, err := io.ReadFull(conn, header[:]); err != nil {
		return serverRandom, nil, err
	}
	if header[0] != TLSRecordHandshake {
		return serverRandom, nil, fmt.Errorf("expected ServerHello handshake record, got 0x%02x", header[0])
	}
	recLen := int(binary.BigEndian.Uint16(header[3:5]))
	if recLen < 44 || recLen > 4096 {
		return serverRandom, nil, errors.New("invalid ServerHello record size")
	}
	rec := make([]byte, recLen)
	if _, err := io.ReadFull(conn, rec); err != nil {
		return serverRandom, nil, err
	}
	if rec[0] != HandshakeServerHello {
		return serverRandom, nil, errors.New("not a ServerHello message")
	}
	b := rec[4:]
	if len(b) < 2+32+1+32+2+1+2 {
		return serverRandom, nil, errors.New("truncated ServerHello")
	}
	copy(serverRandom[:], b[2:34])
	if b[34] != 32 || !hmac.Equal(b[35:67], expectedSessionID[:]) {
		return serverRandom, nil, errors.New("ServerHello session_id mismatch")
	}
	extLen := int(binary.BigEndian.Uint16(b[70:72]))
	if 72+extLen > len(b) {
		return serverRandom, nil, errors.New("truncated ServerHello extensions")
	}
	exts := b[72 : 72+extLen]
	var serverPub []byte
	for len(exts) >= 4 {
		eType := binary.BigEndian.Uint16(exts[0:2])
		eLen := int(binary.BigEndian.Uint16(exts[2:4]))
		if 4+eLen > len(exts) {
			break
		}
		eData := exts[4 : 4+eLen]
		exts = exts[4+eLen:]
		if eType == ExtKeyShare && len(eData) == 36 {
			grp := binary.BigEndian.Uint16(eData[0:2])
			kLen := binary.BigEndian.Uint16(eData[2:4])
			if grp == GroupX25519 && kLen == 32 {
				serverPub = append([]byte(nil), eData[4:36]...)
			}
		}
	}
	if len(serverPub) != 32 {
		return serverRandom, nil, errors.New("missing X25519 key_share in ServerHello")
	}

	// Consume ChangeCipherSpec record (6 bytes)
	var ccs [6]byte
	if _, err := io.ReadFull(conn, ccs[:]); err != nil {
		return serverRandom, nil, err
	}
	if ccs[0] != TLSRecordChangeCipherSpec {
		return serverRandom, nil, errors.New("missing ChangeCipherSpec after ServerHello")
	}

	return serverRandom, serverPub, nil
}

// ClientHandshake performs the VeilTP v1 TLS-camouflaged handshake and dials targetAddr inside the encrypted tunnel.
func ClientHandshake(conn net.Conn, psk []byte, sni string, maxPad int, targetAddr string) (*crypto.TunnelConn, error) {
	curve := ecdh.X25519()
	clientPriv, err := curve.GenerateKey(rand.Reader)
	if err != nil {
		return nil, err
	}
	clientPub := clientPriv.PublicKey().Bytes()

	var clientRandom [32]byte
	if _, err := rand.Read(clientRandom[8:32]); err != nil {
		return nil, err
	}
	maskedTS := maskTimestamp(psk, clientRandom[8:32], uint64(time.Now().Unix()))
	copy(clientRandom[0:8], maskedTS[:])

	sessionID := computeClientAuthSessionID(psk, clientRandom, clientPub, sni)
	chPacket := buildTLS13ClientHello(clientRandom, sessionID, clientPub, sni)

	_ = conn.SetDeadline(time.Now().Add(10 * time.Second))
	if _, err := conn.Write(chPacket); err != nil {
		return nil, fmt.Errorf("failed writing ClientHello: %w", err)
	}

	serverRandom, serverPubBytes, err := parseTLS13ServerHello(conn, sessionID)
	if err != nil {
		return nil, fmt.Errorf("handshake failed (check PSK/SNI or server status): %w", err)
	}

	serverPub, err := curve.NewPublicKey(serverPubBytes)
	if err != nil {
		return nil, err
	}
	sharedSecret, err := clientPriv.ECDH(serverPub)
	if err != nil {
		return nil, err
	}

	keys, err := crypto.DeriveSessionKeys(sharedSecret, psk, clientRandom[:], serverRandom[:])
	if err != nil {
		return nil, err
	}

	tunnel, err := crypto.NewTunnelConn(
		conn,
		keys.ServerToClientKey,
		keys.ServerToClientIV,
		keys.ClientToServerKey,
		keys.ClientToServerIV,
		maxPad,
	)
	if err != nil {
		return nil, err
	}

	// Verify server auth proof inside first encrypted TLS ApplicationData record
	proofBuf := make([]byte, 32)
	if _, err := io.ReadFull(tunnel, proofBuf); err != nil {
		return nil, fmt.Errorf("failed reading server auth proof: %w", err)
	}
	if !hmac.Equal(proofBuf, keys.ServerAuthProof[:]) {
		return nil, errors.New("server authentication proof mismatch")
	}

	// Send target destination header: [2-byte addrLen][targetAddr ("host:port")]
	if len(targetAddr) == 0 || len(targetAddr) > 512 {
		return nil, errors.New("invalid target address length")
	}
	req := make([]byte, 2+len(targetAddr))
	binary.BigEndian.PutUint16(req[0:2], uint16(len(targetAddr)))
	copy(req[2:], targetAddr)
	if _, err := tunnel.Write(req); err != nil {
		return nil, fmt.Errorf("failed sending target address: %w", err)
	}

	_ = conn.SetDeadline(time.Time{})
	return tunnel, nil
}

// ProbeFallbackError signals that incoming connection is not an authenticated VeilTP client,
// carrying all raw bytes read so far so the server can splice transparently to the camouflage target.
type ProbeFallbackError struct {
	CapturedBytes []byte
	Reason        string
}

func (e *ProbeFallbackError) Error() string {
	return "unauthenticated connection diverted to fallback: " + e.Reason
}

// ServerAcceptHandshake authenticates an incoming VeilTP client or returns *ProbeFallbackError
// with exact captured bytes for seamless active-probe camouflage relay.
func ServerAcceptHandshake(conn net.Conn, psk []byte, maxPad int, replay *ReplayCache) (*crypto.TunnelConn, string, error) {
	_ = conn.SetDeadline(time.Now().Add(8 * time.Second))
	var captured bytes.Buffer
	tee := io.TeeReader(conn, &captured)

	var header [5]byte
	if _, err := io.ReadFull(tee, header[:]); err != nil {
		if captured.Len() > 0 {
			return nil, "", &ProbeFallbackError{CapturedBytes: captured.Bytes(), Reason: "short initial read"}
		}
		return nil, "", err
	}

	if header[0] != TLSRecordHandshake || header[1] != 0x03 {
		return nil, "", &ProbeFallbackError{CapturedBytes: captured.Bytes(), Reason: "non-TLS handshake record"}
	}
	recLen := int(binary.BigEndian.Uint16(header[3:5]))
	if recLen < 64 || recLen > 4096 {
		return nil, "", &ProbeFallbackError{CapturedBytes: captured.Bytes(), Reason: "unusual TLS record length"}
	}

	recBody := make([]byte, recLen)
	if _, err := io.ReadFull(tee, recBody); err != nil {
		return nil, "", &ProbeFallbackError{CapturedBytes: captured.Bytes(), Reason: "incomplete TLS record body"}
	}

	ch, err := parseTLS13ClientHello(recBody)
	if err != nil {
		return nil, "", &ProbeFallbackError{CapturedBytes: captured.Bytes(), Reason: err.Error()}
	}

	// Verify PSK HMAC in SessionID
	expectedSID := computeClientAuthSessionID(psk, ch.clientRandom, ch.clientPub, ch.sni)
	if !hmac.Equal(expectedSID[:], ch.sessionID[:]) {
		return nil, "", &ProbeFallbackError{CapturedBytes: captured.Bytes(), Reason: "PSK HMAC mismatch"}
	}

	// Verify unmasked timestamp within ±MaxClockSkewSeconds
	clientTS := int64(unmaskTimestamp(psk, ch.clientRandom))
	nowUnix := time.Now().Unix()
	diff := nowUnix - clientTS
	if diff < 0 {
		diff = -diff
	}
	if diff > MaxClockSkewSeconds {
		return nil, "", &ProbeFallbackError{CapturedBytes: captured.Bytes(), Reason: "timestamp outside skew window"}
	}

	// Anti-replay verification
	if replay != nil && !replay.CheckAndAdd(ch.sessionID, nowUnix) {
		return nil, "", &ProbeFallbackError{CapturedBytes: captured.Bytes(), Reason: "replayed ClientHello detected"}
	}

	// Authenticated! Perform ephemeral X25519 ECDH
	curve := ecdh.X25519()
	clientPub, err := curve.NewPublicKey(ch.clientPub)
	if err != nil {
		return nil, "", &ProbeFallbackError{CapturedBytes: captured.Bytes(), Reason: "invalid X25519 key"}
	}
	serverPriv, err := curve.GenerateKey(rand.Reader)
	if err != nil {
		return nil, "", err
	}
	sharedSecret, err := serverPriv.ECDH(clientPub)
	if err != nil {
		return nil, "", err
	}

	var serverRandom [32]byte
	if _, err := rand.Read(serverRandom[:]); err != nil {
		return nil, "", err
	}

	keys, err := crypto.DeriveSessionKeys(sharedSecret, psk, ch.clientRandom[:], serverRandom[:])
	if err != nil {
		return nil, "", err
	}

	shPacket := buildTLS13ServerHelloAndCCS(serverRandom, ch.sessionID, serverPriv.PublicKey().Bytes())
	if _, err := conn.Write(shPacket); err != nil {
		return nil, "", err
	}

	tunnel, err := crypto.NewTunnelConn(
		conn,
		keys.ClientToServerKey,
		keys.ClientToServerIV,
		keys.ServerToClientKey,
		keys.ServerToClientIV,
		maxPad,
	)
	if err != nil {
		return nil, "", err
	}

	// Send encrypted ServerAuthProof disguised as TLS 1.3 EncryptedExtensions/Certificate record
	if _, err := tunnel.Write(keys.ServerAuthProof[:]); err != nil {
		return nil, "", err
	}

	// Read target destination inside encrypted tunnel
	var lenBuf [2]byte
	if _, err := io.ReadFull(tunnel, lenBuf[:]); err != nil {
		return nil, "", fmt.Errorf("failed reading target length: %w", err)
	}
	addrLen := int(binary.BigEndian.Uint16(lenBuf[:]))
	if addrLen == 0 || addrLen > 512 {
		return nil, "", errors.New("invalid target address length")
	}
	addrBuf := make([]byte, addrLen)
	if _, err := io.ReadFull(tunnel, addrBuf); err != nil {
		return nil, "", fmt.Errorf("failed reading target address: %w", err)
	}

	_ = conn.SetDeadline(time.Time{})
	return tunnel, string(addrBuf), nil
}
