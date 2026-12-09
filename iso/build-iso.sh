#!/usr/bin/bash
# Build an Anaconda installer ISO that installs this image.
#   iso/build-iso.sh            # use the published image from ghcr.io
#   iso/build-iso.sh --local    # build the image from this checkout first
#   iso/build-iso.sh --ask-password  # new password instead of this laptop's
#   iso/build-iso.sh --from-user localhost/laptop-image:test  # copy an image you built with rootless podman
# bootc-image-builder only reads /var/lib/containers/storage. The image is ~9 GB and the
# root filesystem may be small, so STORAGE (default ~/.cache/laptop-image-iso/storage) is
# bind-mounted there while this script runs.
# Output: iso/output/bootiso/install.iso
#
# The installer asks for the disk and the LUKS passphrase itself (graphical).
# The user account comes from the kickstart, with the password hash of the same
# user on this laptop (from /etc/shadow), so the password stays the same.
set -euo pipefail
MODE=pull SRC= ASKPW=0
while (( $# )); do
    case "$1" in
        --local) MODE=local ;;
        --no-pull) MODE=nopull ;;
        --from-user) MODE=user; SRC="${2:?--from-user needs an image}"; shift ;;
        --ask-password) ASKPW=1 ;;
        *) echo "unknown option: $1"; exit 2 ;;
    esac
    shift
done
cd "$(dirname "$0")"
IMAGE="${IMAGE:-ghcr.io/rpdiep/laptop-image:latest}"
BIB=quay.io/centos-bootc/bootc-image-builder:latest
USERNAME="${USERNAME:-rene}"
STORAGE="${STORAGE:-$HOME/.cache/laptop-image-iso/storage}"
VARSTORE=/var/lib/containers/storage
PODMAN="sudo podman"

WORK="$(mktemp -d)"; MOUNTED=0
cleanup() {
    rm -rf "$WORK"
    if (( MOUNTED )); then sudo umount "$VARSTORE"; fi
}
trap cleanup EXIT
mkdir -p "$STORAGE"
if ! mountpoint -q "$VARSTORE"; then
    # Don't hide existing root images/containers behind the bind mount.
    if [[ -n "$(sudo podman images -aq)$(sudo podman ps -aq)" ]]; then
        echo "root podman has images/containers in $VARSTORE; remove them or unset this check"; exit 1
    fi
    sudo mkdir -p "$VARSTORE"
    sudo mount --bind "$STORAGE" "$VARSTORE"; MOUNTED=1
fi

if [[ $MODE == user ]]; then
    podman save --format oci-archive -o "$STORAGE/../image.tar" "$SRC"
    sudo env TMPDIR="$STORAGE/.." podman load -i "$STORAGE/../image.tar"
    $PODMAN tag "$SRC" "$IMAGE"
    rm -f "$STORAGE/../image.tar"
elif [[ $MODE == nopull ]]; then
    $PODMAN image exists "$IMAGE" || { echo "$IMAGE not in $STORAGE"; exit 1; }
elif [[ $MODE == local ]]; then
    $PODMAN build -t "$IMAGE" ..
else
    $PODMAN pull "$IMAGE"
fi

# Same password as on this laptop: take the hash from /etc/shadow (never printed).
# Then the migrated KWallet also unlocks at login. --ask-password to set a new one.
if (( ASKPW )); then
    read -rsp "Password for $USERNAME on the new laptop: " pw1; echo
    read -rsp "Again: " pw2; echo
    [[ "$pw1" == "$pw2" ]] || { echo "passwords differ"; exit 1; }
    HASH="$(openssl passwd -6 -stdin <<<"$pw1")"; unset pw1 pw2
else
    HASH="$(sudo getent shadow "$USERNAME" | cut -d: -f2)"
    [[ "$HASH" == '$'* ]] || { echo "no usable hash for $USERNAME in /etc/shadow"; exit 1; }
fi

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
    -v "$VARSTORE:$VARSTORE" \
    "$BIB" --type anaconda-iso --use-librepo=True "$IMAGE"
sudo chown -R "$(id -u):$(id -g)" output
ls -lh output/bootiso/
