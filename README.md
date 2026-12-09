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
| `system_files/usr/share/laptop-image/flatpaks.list` | Flathub apps, installed system-wide on boot and updated daily. |
| `iso/build-iso.sh` | Builds the installer ISO. |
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
- **Display scale**: no fixed scale for `eDP-1`; niri picks it from the panel (4K 15" → 2, full HD → 1).

---

## Part 1: one-time GitHub setup (on the old laptop, ~15 min)

1. Create the **public** repository `RPDiep/laptop-image` on github.com (empty, no README).
2. Push this repo:
   ```bash
   cd ~/Claude/laptop/silverblue/image && git remote add origin git@github.com:RPDiep/laptop-image.git && git push -u origin main
   ```
3. Watch **Actions → build-image**: the first build takes ~20–30 min. It must end green.
4. Check **Packages → laptop-image → Package settings**: visibility **Public** (it should inherit this from the
   repository; if not, set it there). Then nothing on the laptop needs a password to update.

The workflow runs daily at 04:00 UTC, on every push that changes the image, and from **Actions → Run workflow**.

## Part 2: build the installer ISO (on the old laptop, ~20 min)

1. Run:
   ```bash
   ~/Claude/laptop/silverblue/iso/build-iso.sh
   ```
   - It pulls the image from ghcr.io and builds `iso/output/bootiso/install.iso`.
     It needs ~25 GB free in `~/.cache/laptop-image-iso` (root's podman storage is kept there, not in `/var`).
   - User `rene` gets the same password as on this laptop: the script copies its hash from `/etc/shadow`
     into the ISO (so the migrated KWallet unlocks at login). `--ask-password` sets a new one instead.
   - Wipe the USB stick after the install: the hash can be attacked offline. `--local` builds the image from this checkout instead of pulling it.
2. Write the ISO to a USB stick with Fedora Media Writer (“Select .iso file”).

## Part 3: install (new laptop, ~20 min)

1. In the firmware setup (F2 on Dell):
   - Secure Boot **on**, TPM 2.0 **on**.
   - If you will boot docked with the lid closed: enable **Thunderbolt/USB-C boot support and pre-boot modules**
     (wording differs per vendor), otherwise the dock keyboard and screen don't work at the LUKS PIN prompt.
2. Boot the USB stick. The graphical installer opens.
3. **Installation Destination**: select the internal disk → *Storage configuration: Automatic*
   → tick **Encrypt my data** → *Done*.
   - Delete all existing partitions (*Reclaim space → Delete all*).
   - Choose a LUKS passphrase. It stays valid until Part 4 step 5; keep it in Bitwarden for now.
4. **Begin Installation**, reboot when done, remove the stick.
5. Enter the LUKS passphrase, log in at the Plasma login screen (pick session **niri**; it is remembered).

> If the installer installs without showing Installation Destination, or fails: use the fallback at the bottom.

## Part 4: first boot (new laptop, ~20 min)

1. Check the image source:
   ```bash
   sudo bootc status
   ```
   It must show `ghcr.io/rpdiep/laptop-image:latest` as the booted image.
   If it shows something else, run `sudo bootc switch ghcr.io/rpdiep/laptop-image:latest` and reboot.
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
6. Allow yourself to use libvirt:
   ```bash
   grep -q '^libvirt:' /etc/group || grep '^libvirt:' /usr/lib/group | sudo tee -a /etc/group
   ```
   ```bash
   sudo usermod -aG libvirt "$USER"
   ```
7. Flatpaks install by themselves ~3 min after boot. Follow with `journalctl -fu laptop-flatpak-sync`.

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

## Fallback: official Kinoite ISO + bootc switch

If the custom ISO misbehaves:

1. Install from the official Fedora Kinoite 45 ISO (Encrypt my data, create user `rene`).
2. Switch to this image:
   ```bash
   sudo bootc switch ghcr.io/rpdiep/laptop-image:latest
   ```
3. Reboot and continue with Part 4 step 2.

## Troubleshooting

- **"Keystore locked" / passwords not remembered**: `journalctl -b | grep ksecretd` (a crash = wrapper not used),
  `busctl --user list | grep secrets` (must be ksecretd), `grep kwallet /usr/lib/pam.d/plasmalogin` (both lines must have `kwalletd=/usr/libexec/laptop-image/ksecretd-wait-wayland`; an `/etc/pam.d/plasmalogin` would override it).
- **No PIN prompt but passphrase prompt after an update**: Secure Boot state changed (PCR 7). Unlock with the
  recovery key, then remove the stale TPM slot (the one exception to "never `--wipe-slot=tpm2`") and enrol again:
  `sudo systemd-cryptenroll --wipe-slot=tpm2 /dev/...` followed by the enrol command.
- **Build fails in CI**: the job log shows which `dnf` package failed; Pritunl repo hiccups are the usual cause. Re-run the job.
- **Disk full in CI**: the workflow frees ~20 GB first; if the image grows, add more paths to that step.
