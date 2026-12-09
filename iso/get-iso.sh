#!/usr/bin/bash
# Download the official Fedora Kinoite installer ISO and verify it (Fedora's GPG key + SHA-256).
# Install from it, then `bootc switch` to this image (see README).
# (A custom ISO via bootc-image-builder doesn't work for Fedora 45: its build root uses
# CentOS 9's rpm, which can't read Fedora 45 packages.)
#   iso/get-iso.sh [fedora-version]     # default 45; writes to ~/Downloads
set -euo pipefail
VER="${1:-45}"
BASE="https://dl.fedoraproject.org/pub/fedora/linux/releases/$VER/Kinoite/x86_64/iso"
DEST="${DEST:-$HOME/Downloads}"
cd "$DEST"

listing="$(curl -sfL "$BASE/")"
ISO="$(grep -oE 'Fedora-Kinoite-Installer-[^"]+\.iso' <<<"$listing" | head -1)"
SUM="$(grep -oE 'Fedora-Kinoite-[^"]+-CHECKSUM' <<<"$listing" | head -1)"
[[ -n "$ISO" && -n "$SUM" ]] || { echo "no ISO found under $BASE"; exit 1; }

curl -sfLO "$BASE/$SUM"
curl -sfL -o fedora.gpg https://fedoraproject.org/fedora.gpg
curl -fLO -C - "$BASE/$ISO"
gpgv --keyring ./fedora.gpg "$SUM"
sha256sum -c --ignore-missing "$SUM"
echo "OK: $DEST/$ISO"
