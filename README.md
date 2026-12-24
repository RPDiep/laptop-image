# laptop-image

Fedora Kinoite 45 as a bootc image, with niri + noctalia 5 (Plasma as fallback session),
Plasma Login Manager with noctalia's wallpaper, KWallet as the only secret store (SSH passphrases via
ksshaskpass, browsers/Electron via the Secret Service API) and LUKS unlocked by TPM2 + PIN.

Image: `ghcr.io/rpdiep/laptop-image:latest`, built daily by GitHub Actions. This repo is public and holds
nothing personal; the personal configs (dotfiles, SSH config) live in a separate private repo.

## What is where

| Path | What |
|---|---|
| `Containerfile`, `build_files/build.sh` | Packages, services, initramfs. Add RPMs here. |
| `system_files/` | Copied into `/` of the image (PAM, portals, env, logind, units, fonts). |
| `system_files/usr/share/laptop-image/flatpaks.list` | Flathub apps. This image's own `laptop-flatpak-sync.timer` (not a Kinoite feature) installs them system-wide 3 min after boot and updates all Flatpaks daily. |
| `iso/get-iso.sh` | Downloads and verifies the official Kinoite installer ISO. |
| `.github/workflows/build.yml` | Builds and pushes the image: weekly, on push, or by hand. |
| private dotfiles repo | Configs for `~` and the script that copies SSH keys/KWallet from the old laptop. |

Key decisions:

- **Updates** download daily and are applied when *you* reboot (an automatic reboot would wait at the TPM PIN prompt).
- **Only Fedora repos** (+ Pritunl): no Terra. noctalia is Fedora's `noctalia` package (version 5);
  noctalia-greeter isn't in Fedora, so the login screen is Kinoite's own Plasma Login Manager with noctalia's
  wallpaper (`/usr/lib/plasmalogin/plasmalogin.conf.d/50-laptop-image.conf`). Fine-tune it in
  System Settings → Login Screen (`systemsettings kcm_plasmalogin` from niri).
- **Secrets**: `pam_kwallet5` (in `/usr/lib/pam.d/plasmalogin`, patched by `build.sh`) unlocks KWallet at login. `ksecretd` is started through
  `/usr/libexec/laptop-image/ksecretd-wait-wayland`, because it crashes when started before niri's Wayland socket exists.
- **Vivaldi, Slack, VS Code** (Flatpak) get `--password-store=gnome-libsecret` in a per-user launcher override,
  regenerated at every niri login. Signal gets `SIGNAL_PASSWORD_STORE=gnome-libsecret`.
  Despite the name, `gnome-libsecret` is Chromium's backend for the standard Secret Service API
  (`org.freedesktop.secrets`); here KWallet (`ksecretd`) serves that API, so the secrets end up in KWallet.
  GNOME Keyring and oo7 are not in the image. Without the flag these apps don't recognise niri and store in plain text.
- **Screen sharing** (Teams in Vivaldi, Slack): PipeWire + `xdg-desktop-portal-gnome` (niri implements the
  GNOME screencast API it uses). The portal is chosen by `XDG_CURRENT_DESKTOP=niri` (set by the login screen
  from niri's session file) and `/etc/xdg/xdg-desktop-portal/niri-portals.conf`: screencast/screenshot via gnome,
  file dialogs via KDE, secrets via KWallet. Electron apps run on Wayland via `ELECTRON_OZONE_PLATFORM_HINT=auto`.
- **Lid closed + dock**: keeps running when docked (dock or external display connected), suspends otherwise.
  niri turns the internal panel off when the lid is closed.
  `laptop-lid-dock-inhibit.service` holds a lid lock while an external display is connected: logind ignores displays
  that are switched off, so booting with the lid closed suspended just before the login screen.
  Check with `systemd-inhibit --list`.
- **Headset (Dell XPS 13 9370 only)**: the combo jack can't tell headset from headphones, and PipeWire kept
  the internal mic active when a headset was plugged in. A udev rule (`91-laptop-dell-headset-jack.rules`, PCI
  subsystem `1028:07e6`) gives that card a profile set made by `build_files/acp-dell-headset-jack.sh`: internal
  mic and speakers off while the jack is plugged in, so calls use the headset (also when plugged in at boot).
  Other laptops (the Lenovo) are untouched. Downside: plain headphones without a mic also turn the internal mic off.
- **Booting docked**: the login screen's user `plasmalogin` is in the `video` group (`build.sh`). Without it, booting
  with the dock attached gave black screens after the PIN: `Failed to open drm node /dev/dri/card0: Permission denied`.
- **Panel brightness at the PIN prompt (ThinkPad T14 Gen 7 only)**: `laptop-initrd-backlight.service` runs in the
  initramfs and sets 60%, because the panel is almost dark there when booting with the dock attached.
  What it found: `journalctl -b -u laptop-initrd-backlight`.
- **Display scale**: no fixed scale for `eDP-1`; niri picks it from the panel (4K 15" → 2, full HD → 1).

---

## Part 1: one-time GitHub setup (on the old laptop, ~15 min)

1. Create the **public** repository `RPDiep/laptop-image` on github.com (empty, no README).
2. Push this repo:
   ```bash
   cd ~/Claude/laptop/silverblue/image && git remote add origin git@github.com:RPDiep/laptop-image.git && git push -u origin main
   ```
3. Watch **Actions → build-image**: the first build takes ~10 min. It must end green.
4. Check **Packages → laptop-image → Package settings**: visibility **Public** (it should inherit this from the
   repository; if not, set it there). Then nothing on the laptop needs a password to update.

The workflow runs daily at 04:00 UTC, on every push that changes the image, and from **Actions → Run workflow**.

## Part 2: installer USB stick (on the old laptop, ~10 min)

You install the official Fedora Kinoite ISO and switch to this image afterwards. (A custom ISO via
bootc-image-builder doesn't work for Fedora 45: its build root uses CentOS 9's rpm, which can't read Fedora 45 packages.)

1. Download and verify the ISO (Fedora's GPG key + SHA-256), saved in `~/Downloads`:
   ```bash
   ~/Claude/laptop/silverblue/image/iso/get-iso.sh
   ```
2. Plug in a USB stick (8 GB+, it gets erased) and find its device name by size and `TRAN usb`:
   ```bash
   lsblk -o NAME,SIZE,TRAN,MODEL
   ```
3. Write it (replace `sdX` by the whole disk, e.g. `sdb`; `nvme0n1` is the laptop's own disk):
   ```bash
   sudo dd if=$HOME/Downloads/Fedora-Kinoite-Installer-45-1.4.x86_64.iso of=/dev/sdX bs=4M status=progress oflag=direct conv=fsync
   ```
   Or use Fedora Media Writer → "Select .iso file".

## Part 3: install (new laptop, ~20 min)

1. In the firmware setup (F2 on Dell):
   - Secure Boot **on**, TPM 2.0 **on**.
   - If you will boot docked with the lid closed: enable **Thunderbolt/USB-C boot support and pre-boot modules**
     (wording differs per vendor), otherwise the dock keyboard and screen don't work at the LUKS PIN prompt.
2. Boot the USB stick and start the installer.
3. Language **English (United States)**, keyboard **us**, time zone **Europe/Amsterdam**.
4. **Installation Destination**: select the internal disk, *Automatic*, tick **Encrypt my data**,
   *Reclaim space → Delete all*. Choose a LUKS passphrase; it stays valid until Part 4 step 5, keep it in Bitwarden for now.
5. User: `rene`, **administrator**, with the **same password as on the old laptop** (then the migrated
   KWallet unlocks at login). Depending on the installer version, the user is created after the first boot instead.
6. Install, reboot, remove the stick. Enter the LUKS passphrase and log in (Plasma).

## Part 4: first boot (new laptop, ~25 min)

1. Switch to this image (downloads ~3 GB, no login needed):
   ```bash
   sudo bootc switch ghcr.io/rpdiep/laptop-image:latest
   ```
   Reboot. At the login screen pick session **niri** (it is remembered). `sudo bootc status` must now show
   `ghcr.io/rpdiep/laptop-image:latest` as booted.
2. Find the LUKS partition (note the `/dev/...` name, e.g. `/dev/nvme0n1p3`):
   ```bash
   sudo blkid -t TYPE=crypto_LUKS
   ```
3. Add a recovery key and store it in Bitwarden (replace the device):
   ```bash
   sudo systemd-cryptenroll --recovery-key /dev/nvme0n1p3
   ```
4. Add TPM2 + PIN, bound to Secure Boot state (PCR 7), so kernel updates don't need re-enrolment:
   ```bash
   sudo systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=7 --tpm2-with-pin=yes /dev/nvme0n1p3
   ```
5. Reboot. You must get a **PIN** prompt (not passphrase). If that works, remove the passphrase slot
   (recovery key + TPM remain):
   ```bash
   sudo systemd-cryptenroll --wipe-slot=password /dev/nvme0n1p3
   ```
   Never use `--wipe-slot=tpm2`: that removes the PIN slot.
6. Dutch formats with English UI, like the old laptop:
   ```bash
   sudo localectl set-locale LANG=en_US.UTF-8 LC_NUMERIC=nl_NL.UTF-8 LC_TIME=nl_NL.UTF-8 LC_MONETARY=nl_NL.UTF-8 LC_PAPER=nl_NL.UTF-8 LC_MEASUREMENT=nl_NL.UTF-8
   ```
7. Allow yourself to use libvirt:
   ```bash
   grep -q '^libvirt:' /etc/group || grep '^libvirt:' /usr/lib/group | sudo tee -a /etc/group
   ```
   ```bash
   sudo usermod -aG libvirt "$USER"
   ```
8. The Flatpaks from `flatpaks.list` install by themselves ~3 min after the first boot into this image
   (`laptop-flatpak-sync.timer`, part of this image). Follow with `journalctl -fu laptop-flatpak-sync`,
   or start it right away with `sudo systemctl start laptop-flatpak-sync`. Kinoite's own preinstalled
   Fedora Flatpaks stay as they are.

## Part 5: home directory (new laptop)

Follow the README of the private dotfiles repo: it copies SSH keys and KWallet from the old laptop
(never via git) and links the configs.

## Part 6: check that everything works (~10 min)

| Check | Expected |
|---|---|
| `busctl --user status org.freedesktop.secrets \| grep -i comm=` | `ksecretd` |
| `ssh-add -l` after login | keys loaded; first time ksshaskpass asks and offers to remember in KWallet |
| Vivaldi: `vivaldi://version` → Command Line | contains `--password-store=gnome-libsecret` |
| Teams in Vivaldi / Slack huddle → share screen | niri's screen/window picker appears |
| Docked, close lid | external screens keep working, laptop panel off, no suspend |
| Undocked, close lid | suspends |
| `bootc status` | booted image from ghcr.io, staged update after the daily check |

---

## Daily use

- **Updates**: automatic download daily, active after your next reboot. Check with `bootc status`.
  Manual: `sudo bootc upgrade` (then reboot).
- **Rollback** to the previous image: `sudo bootc rollback` and reboot.
- **Add an RPM**: add it to `build_files/build.sh`, push; the laptop picks it up after the build + next reboot.
  To try something quickly without a build: `sudo bootc usr-overlay` (temporary, gone after reboot).
- **Add a Flatpak**: add it to `flatpaks.list` and push, or just `flatpak install flathub <id>`.
- **New Fedora release**: change `FEDORA_VERSION` in `Containerfile` (and the Pritunl repo version in
  `system_files/etc/yum.repos.d/pritunl.repo` once Pritunl publishes it), push, reboot after the build.

## Troubleshooting

- **"Keystore locked" / passwords not remembered**: `journalctl -b | grep ksecretd` (a crash = wrapper not used),
  `busctl --user list | grep secrets` (must be ksecretd), `grep kwallet /usr/lib/pam.d/plasmalogin` (both lines must have `kwalletd=/usr/libexec/laptop-image/ksecretd-wait-wayland`; an `/etc/pam.d/plasmalogin` would override it).
- **No PIN prompt but passphrase prompt after an update**: Secure Boot state changed (PCR 7). Unlock with the
  recovery key, then remove the stale TPM slot (the one exception to "never `--wipe-slot=tpm2`") and enrol again:
  `sudo systemd-cryptenroll --wipe-slot=tpm2 /dev/...` followed by the enrol command.
- **Headset mic not used** (XPS 13): `udevadm info /sys/class/sound/card0 | grep ACP_PROFILE_SET` must show
  `laptop-dell-headset-jack.conf`. Manual switch: `pactl set-source-port @DEFAULT_SOURCE@ analog-input-headset-mic`.
- **Build fails in CI**: the job log shows which `dnf` package failed; Pritunl repo hiccups are the usual cause. Re-run the job.
- **Disk full in CI**: the workflow frees ~20 GB first; if the image grows, add more paths to that step.
