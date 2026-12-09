#!/usr/bin/bash
# Build an Anaconda installer ISO that installs this image.
#   iso/build-iso.sh            # use the published image from ghcr.io
#   iso/build-iso.sh --local    # build the image from this checkout first
#   iso/build-iso.sh --ask-password  # new password instead of this laptop's
#   iso/build-iso.sh --no-pull  # image is already in the build storage
# Root's podman storage is kept under STORAGE (default ~/.cache/laptop-image-iso/storage),
# not /var/lib/containers: the image is ~9 GB and the root filesystem may be small.
# Output: iso/output/bootiso/install.iso
#
# The installer asks for the disk and the LUKS passphrase itself (graphical).
# The user account comes from the kickstart, with the password hash of the same
# user on this laptop (from /etc/shadow), so the password stays the same.
set -euo pipefail
cd "$(dirname "$0")"
IMAGE="${IMAGE:-ghcr.io/rpdiep/laptop-image:latest}"
BIB=quay.io/centos-bootc/bootc-image-builder:latest
USERNAME="${USERNAME:-rene}"
STORAGE="${STORAGE:-$HOME/.cache/laptop-image-iso/storage}"
mkdir -p "$STORAGE"
PODMAN="sudo podman --root $STORAGE"

if [[ " $* " == *" --no-pull "* ]]; then
    $PODMAN image exists "$IMAGE" || { echo "$IMAGE not in $STORAGE"; exit 1; }
elif [[ " $* " == *" --local "* ]]; then
    $PODMAN build -t "$IMAGE" ..
else
    $PODMAN pull "$IMAGE"
fi

# Same password as on this laptop: take the hash from /etc/shadow (never printed).
# Then the migrated KWallet also unlocks at login. --ask-password to set a new one.
if [[ " $* " == *" --ask-password "* ]]; then
    read -rsp "Password for $USERNAME on the new laptop: " pw1; echo
    read -rsp "Again: " pw2; echo
    [[ "$pw1" == "$pw2" ]] || { echo "passwords differ"; exit 1; }
    HASH="$(openssl passwd -6 -stdin <<<"$pw1")"; unset pw1 pw2
else
    HASH="$(sudo getent shadow "$USERNAME" | cut -d: -f2)"
    [[ "$HASH" == '$'* ]] || { echo "no usable hash for $USERNAME in /etc/shadow"; exit 1; }
fi

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
sed -e "s|@USERNAME@|$USERNAME|" -e "s|@HASH@|$HASH|" kickstart.ks.in > "$WORK/kickstart.ks"
{
    echo '[customizations.installer.kickstart]'
    echo 'contents = """'
    cat "$WORK/kickstart.ks"
    echo '"""'
} > "$WORK/config.toml"

mkdir -p output
TTY=(); [[ -t 0 ]] && TTY=(-it)
$PODMAN run --rm "${TTY[@]}" --privileged --pull=newer \
    --security-opt label=type:unconfined_t \
    -v "$WORK/config.toml:/config.toml:ro" \
    -v "$PWD/output:/output" \
    -v "$STORAGE:/var/lib/containers/storage" \
    "$BIB" --type anaconda-iso --use-librepo=True "$IMAGE"
sudo chown -R "$(id -u):$(id -g)" output
ls -lh output/bootiso/
