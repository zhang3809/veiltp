package config

import (
	"crypto/ecdh"
	"crypto/rand"
	"encoding/base64"
	"encoding/hex"
	"fmt"
)

// RealityCredentials holds generated VLESS + XTLS-Vision + REALITY credentials for mobile compatibility.
type RealityCredentials struct {
	UUID       string
	PrivateKey string // base64.RawURLEncoding (43 chars)
	PublicKey  string // base64.RawURLEncoding (43 chars)
	ShortID    string // 16 hex chars (8 bytes)
}

// GenerateRealityCredentials generates an RFC 4122 UUIDv4, clamped RFC 7748 X25519 keypair, and ShortID.
func GenerateRealityCredentials() (*RealityCredentials, error) {
	var uuidBytes [16]byte
	if _, err := rand.Read(uuidBytes[:]); err != nil {
		return nil, err
	}
	uuidBytes[6] = (uuidBytes[6] & 0x0f) | 0x40 // Version 4
	uuidBytes[8] = (uuidBytes[8] & 0x3f) | 0x80 // Variant RFC 4122
	uuid := fmt.Sprintf("%08x-%04x-%04x-%04x-%012x",
		uuidBytes[0:4], uuidBytes[4:6], uuidBytes[6:8], uuidBytes[8:10], uuidBytes[10:16])

	var rawPriv [32]byte
	if _, err := rand.Read(rawPriv[:]); err != nil {
		return nil, err
	}
	// Explicit RFC 7748 X25519 scalar clamping
	rawPriv[0] &= 248
	rawPriv[31] &= 127
	rawPriv[31] |= 64

	privKey, err := ecdh.X25519().NewPrivateKey(rawPriv[:])
	if err != nil {
		return nil, err
	}
	pubBytes := privKey.PublicKey().Bytes()

	var sidBytes [8]byte
	if _, err := rand.Read(sidBytes[:]); err != nil {
		return nil, err
	}

	return &RealityCredentials{
		UUID:       uuid,
		PrivateKey: base64.RawURLEncoding.EncodeToString(privKey.Bytes()),
		PublicKey:  base64.RawURLEncoding.EncodeToString(pubBytes),
		ShortID:    hex.EncodeToString(sidBytes[:]),
	}, nil
}
