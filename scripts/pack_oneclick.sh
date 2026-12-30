#!/usr/bin/env bash
set -euo pipefail

# Bundles the entire VeilTP Go source code + install.sh into a single standalone
# self-extracting script: oneclick-install.sh

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_FILE="${ROOT_DIR}/oneclick-install.sh"

PAYLOAD_B64="$(tar -C "$ROOT_DIR" -czf - go.mod cmd internal | base64 -w 0)"

{
  echo '#!/usr/bin/env bash'
  echo 'set -euo pipefail'
  echo ''
  echo '# Self-contained embedded VeilTP source archive (tar.gz base64)'
  echo 'extract_embedded_source() {'
  echo '  local dest="$1"'
  echo '  mkdir -p "$dest"'
  echo '  base64 -d <<'\''__VEILTP_PAYLOAD_EOF__'\'' | tar -C "$dest" -xzf -'
  echo "$PAYLOAD_B64"
  echo '__VEILTP_PAYLOAD_EOF__'
  echo '}'
  echo ''
  # Append install.sh skipping its shebang
  tail -n +3 "${ROOT_DIR}/install.sh"
} > "$OUT_FILE"

chmod +x "${ROOT_DIR}/install.sh" "$OUT_FILE"
echo "Generated standalone installer: ${OUT_FILE} ($(wc -c < "$OUT_FILE") bytes)"
