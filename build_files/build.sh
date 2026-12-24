#!/usr/bin/bash
# Runs inside the image build. Everything here ends up in the read-only /usr.
set -xeuo pipefail

RELEASE="$(rpm -E %fedora)"

### Repositories
# Only Fedora + Pritunl. Pritunl: repo file in system_files/etc/yum.repos.d/pritunl.repo (pinned to the
# Fedora version Pritunl publishes; bump it there when they add a newer one).

### Packages
# -x: keep other Secret Service providers out (they would race ksecretd for
# org.freedesktop.secrets); niri pulls oo7 in as a weak dependency. swaylock and
# fuzzel (also niri weak deps) are replaced by noctalia's lock screen and launcher.
dnf -y install -x oo7-daemon -x oo7-portal -x gnome-keyring -x swaylock -x fuzzel \
    niri xwayland-satellite \
    noctalia \
    xdg-desktop-portal-gnome xdg-desktop-portal-gtk xdg-desktop-portal-kde \
    ksshaskpass pam-kwallet kwalletmanager5 socat \
    tpm2-tools \
    pritunl-client-electron \
    libvirt-daemon-kvm libvirt-daemon-config-network qemu-kvm virt-manager \
    brightnessctl cliphist playerctl wl-clipboard \
    zsh oh-my-posh alacritty distrobox git glow telnet neovim \
    yubikey-manager jq kdialog

### Services
systemctl enable plasmalogin.service   # Kinoite's login screen (already the default)
systemctl enable pritunl-client.service
systemctl enable virtqemud.socket virtnetworkd.socket virtstoraged.socket virtnodedevd.socket
# Updates: download daily, apply on the next manual reboot (see the drop-in).
systemctl disable rpm-ostreed-automatic.timer || true
systemctl enable bootc-fetch-apply-updates.timer
systemctl enable laptop-flatpak-sync.timer
systemctl enable laptop-lid-dock-inhibit.service   # lid closed + dock: no suspend during boot/login

# User units, for every user (only start in a niri session where noted).
mkdir -p /usr/lib/systemd/user/niri.service.wants
ln -sf ../plasma-kwallet-pam.service  /usr/lib/systemd/user/niri.service.wants/
ln -sf ../plasma-polkit-agent.service /usr/lib/systemd/user/niri.service.wants/
ln -sf ../laptop-desktop-overrides.service /usr/lib/systemd/user/niri.service.wants/
systemctl --global enable ssh-agent.socket
systemctl --global disable gcr-ssh-agent.socket || true

### xwaylandvideobridge (from Kinoite) lets X11 apps share screens in Plasma. Under
# niri it is an empty black window that keeps coming back: autostart it in Plasma only.
for f in $(grep -l xwaylandvideobridge /etc/xdg/autostart/*.desktop /usr/share/autostart/*.desktop 2>/dev/null); do
    if grep -q '^NotShowIn=' "$f"; then sed -i 's/^NotShowIn=/NotShowIn=niri;/' "$f"
    else sed -i '/^\[Desktop Entry\]/a NotShowIn=niri;' "$f"; fi
    grep -H NotShowIn "$f"
done

### Login screen (Plasma Login Manager): unlock KWallet at login. ksecretd is
# started through a wrapper that waits for the compositor's Wayland socket
# (it aborts without a display, and niri starts after the PAM session).
PAM=/usr/lib/pam.d/plasmalogin
sed -i -E '/pam_kwallet5\.so/ { /kwalletd=/! s|$| kwalletd=/usr/libexec/laptop-image/ksecretd-wait-wayland| }' "$PAM"
grep -c 'kwalletd=/usr/libexec/laptop-image/ksecretd-wait-wayland' "$PAM" | grep -qx 2 \
    || { echo "pam_kwallet5 lines not found in $PAM"; cat "$PAM"; exit 1; }
for p in oo7-daemon gnome-keyring; do
    ! rpm -q "$p" >/dev/null || { echo "$p got installed; it would compete with KWallet"; exit 1; }
done

# Booted with a dock + monitors attached, the greeter's kwin_wayland got "Failed to open drm
# node /dev/dri/card0: Permission denied" and all screens stayed black (seen on the T14).
# The card is root:video plus a per-session ACL; membership of video doesn't depend on that ACL.
grep -q '^video:' /usr/lib/group || { echo "no video group in /usr/lib/group"; exit 1; }
grep -qE '^video:.*[:,]plasmalogin(,|$)' /usr/lib/group \
    || sed -i -E '/^video:/ { s/:$/:plasmalogin/; t; s/$/,plasmalogin/ }' /usr/lib/group
grep -E '^video:.*[:,]plasmalogin(,|$)' /usr/lib/group

### Audio: Dell XPS 13 9370 headset auto-switch (profile set picked by a udev rule
# for that model only; see the script and README)
bash "$(dirname "$0")/acp-dell-headset-jack.sh"

### Fonts (MesloLGS NF for oh-my-posh)
fc-cache -f /usr/share/fonts/meslo-lgs-nf

### Initramfs with TPM2 support (LUKS unlock with TPM2+PIN)
KVER="$(ls /usr/lib/modules | sort -V | tail -1)"
DRACUT_NO_XATTR=1 dracut --no-hostonly --kver "$KVER" --reproducible --zstd -v \
    --add "ostree tpm2-tss" -f "/usr/lib/modules/$KVER/initramfs.img"
chmod 0600 "/usr/lib/modules/$KVER/initramfs.img"
for f in usr/libexec/laptop-image/initrd-backlight usr/lib/systemd/system/initrd.target.wants/laptop-initrd-backlight.service; do
    lsinitrd "/usr/lib/modules/$KVER/initramfs.img" | grep -F "$f" || { echo "$f missing in the initramfs"; exit 1; }
done

### Cleanup
dnf clean all
rm -rf /tmp/build /var/log/dnf5* /var/lib/dnf /var/log/pritunl-client.log* /run/dnf /run/gluster /run/selinux-policy
