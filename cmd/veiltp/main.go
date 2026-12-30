package main

import (
	"flag"
	"fmt"
	"log"
	"os"
	"os/signal"
	"syscall"

	"veiltp/internal/client"
	"veiltp/internal/config"
	"veiltp/internal/server"
)

const Version = "1.0.0"

func usage() {
	fmt.Fprintf(os.Stderr, `VeilTP v%s - Domainless TLS 1.3 Camouflaged Encrypted Tunnel Protocol

Usage:
  veiltp server [flags]    Start VeilTP server on VPS
  veiltp client [flags]    Start local SOCKS5 + HTTP/HTTPS proxy client
  veiltp keygen            Generate a new 256-bit Pre-Shared Key (PSK)
  veiltp uri    [flags]    Generate a shareable veil:// connection link
  veiltp version           Show version

Examples:
  # 1. Generate a 256-bit key:
  veiltp keygen

  # 2. Run server on VPS port 443 with active-probe camouflage to www.microsoft.com:443:
  veiltp server -listen :443 -psk <64-hex-psk> -fallback www.microsoft.com:443

  # 3. Connect locally using shareable veil:// link (exposes SOCKS5 & HTTP proxy on 127.0.0.1:10808):
  veiltp client -u "veil://<psk>@<vps_ip>:443?sni=www.microsoft.com&pad=64#MyVPS" -listen 127.0.0.1:10808
`, Version)
}

func main() {
	if len(os.Args) < 2 {
		usage()
		os.Exit(1)
	}

	subcmd := os.Args[1]
	switch subcmd {
	case "keygen":
		psk, err := config.GeneratePSKHex()
		if err != nil {
			log.Fatalf("keygen failed: %v", err)
		}
		fmt.Println(psk)

	case "reality-keygen":
		creds, err := config.GenerateRealityCredentials()
		if err != nil {
			log.Fatalf("reality-keygen failed: %v", err)
		}
		fmt.Printf("REALITY_UUID=%s\nREALITY_PRIVATE_KEY=%s\nREALITY_PUBLIC_KEY=%s\nREALITY_SHORT_ID=%s\n",
			creds.UUID, creds.PrivateKey, creds.PublicKey, creds.ShortID)

	case "version", "-v", "--version":
		fmt.Printf("veiltp v%s\n", Version)

	case "uri":
		fs := flag.NewFlagSet("uri", flag.ExitOnError)
		addr := fs.String("server", "", "Server IP:Port (e.g. 203.0.113.10:443)")
		pskHex := fs.String("psk", "", "64-char hex PSK")
		sni := fs.String("sni", "www.microsoft.com", "Camouflage TLS SNI")
		pad := fs.Int("pad", 64, "Max random padding bytes (0-255)")
		tag := fs.String("tag", "VeilTP-Direct", "Node remark tag")
		_ = fs.Parse(os.Args[2:])

		if *addr == "" || *pskHex == "" {
			log.Fatal("-server and -psk are required for 'veiltp uri'")
		}
		if _, err := config.DecodePSK(*pskHex); err != nil {
			log.Fatalf("invalid PSK: %v", err)
		}
		fmt.Println(config.BuildURI(config.EndpointConfig{
			ServerAddr: *addr,
			PSKHex:     *pskHex,
			SNI:        *sni,
			MaxPad:     *pad,
			Tag:        *tag,
		}))

	case "server":
		fs := flag.NewFlagSet("server", flag.ExitOnError)
		listen := fs.String("listen", ":443", "TCP listen address")
		pskHex := fs.String("psk", os.Getenv("VEILTP_PSK"), "64-char hex PSK (or env VEILTP_PSK)")
		fallback := fs.String("fallback", "www.microsoft.com:443", "Active-probe camouflage fallback host:port")
		pad := fs.Int("pad", 64, "Max random padding bytes (0-255)")
		allowLoopback := fs.Bool("allow-loopback", false, "Allow tunneling to server loopback addresses")
		quiet := fs.Bool("quiet", false, "Suppress connection logs")
		_ = fs.Parse(os.Args[2:])

		if *pskHex == "" {
			log.Fatal("missing PSK: pass -psk <64-hex> or set VEILTP_PSK")
		}
		psk, err := config.DecodePSK(*pskHex)
		if err != nil {
			log.Fatalf("invalid PSK: %v", err)
		}

		srv := server.New(server.Options{
			ListenAddr:    *listen,
			PSK:           psk,
			FallbackAddr:  *fallback,
			MaxPad:        *pad,
			AllowLoopback: *allowLoopback,
			Quiet:         *quiet,
		})
		handleSignals(srv.Close)
		if err := srv.ListenAndServe(); err != nil {
			log.Fatalf("server error: %v", err)
		}

	case "client":
		fs := flag.NewFlagSet("client", flag.ExitOnError)
		uri := fs.String("u", os.Getenv("VEILTP_URI"), "veil:// connection URI (or env VEILTP_URI)")
		listen := fs.String("listen", "127.0.0.1:10808", "Local SOCKS5 + HTTP proxy listen address")
		serverAddr := fs.String("server", "", "Remote VeilTP server IP:Port (if not using -u)")
		pskHex := fs.String("psk", "", "64-char hex PSK (if not using -u)")
		sni := fs.String("sni", "www.microsoft.com", "Camouflage TLS SNI (if not using -u)")
		pad := fs.Int("pad", 64, "Max random padding bytes (0-255)")
		quiet := fs.Bool("quiet", false, "Suppress client logs")
		_ = fs.Parse(os.Args[2:])

		var opts client.Options
		opts.LocalListen = *listen
		opts.Quiet = *quiet

		if *uri != "" {
			parsed, err := config.ParseURI(*uri)
			if err != nil {
				log.Fatalf("invalid veil:// URI: %v", err)
			}
			opts.ServerAddr = parsed.ServerAddr
			opts.PSK = parsed.PSK
			opts.SNI = parsed.SNI
			opts.MaxPad = parsed.MaxPad
		} else {
			if *serverAddr == "" || *pskHex == "" {
				log.Fatal("pass either -u 'veil://...' OR both -server and -psk")
			}
			psk, err := config.DecodePSK(*pskHex)
			if err != nil {
				log.Fatalf("invalid PSK: %v", err)
			}
			opts.ServerAddr = *serverAddr
			opts.PSK = psk
			opts.SNI = *sni
			opts.MaxPad = *pad
		}

		cli := client.New(opts)
		handleSignals(cli.Close)
		if err := cli.ListenAndServe(); err != nil {
			log.Fatalf("client error: %v", err)
		}

	default:
		usage()
		os.Exit(1)
	}
}

func handleSignals(onStop func() error) {
	sigCh := make(chan os.Signal, 1)
	signal.Notify(sigCh, syscall.SIGINT, syscall.SIGTERM)
	go func() {
		<-sigCh
		_ = onStop()
		os.Exit(0)
	}()
}
