#!/usr/bin/env bash
# Generates a self-signed TLS certificate for local HTTPS / WSS.
# Output: cert/cert.pem + cert/key.pem (both ignored by .gitignore).
#
#   bash tools/make-cert.sh                # localhost + 127.0.0.1
#   bash tools/make-cert.sh 192.168.1.20   # also valid for a LAN IP, so phones can join
#
# Needs openssl (ships with Git for Windows, macOS and most Linux distros).
set -euo pipefail

cd "$(dirname "$0")/.."
mkdir -p cert

san="DNS:localhost,IP:127.0.0.1"
for ip in "$@"; do san="$san,IP:$ip"; done

MSYS_NO_PATHCONV=1 openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 365 \
  -keyout cert/key.pem -out cert/cert.pem \
  -subj "/CN=BSL WebRTC Local" \
  -addext "subjectAltName=$san" \
  -addext "keyUsage=digitalSignature,keyEncipherment" \
  -addext "extendedKeyUsage=serverAuth"

echo "cert/cert.pem + cert/key.pem written (SAN: $san)"
