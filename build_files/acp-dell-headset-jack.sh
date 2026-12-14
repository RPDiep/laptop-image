#!/usr/bin/bash
# Dell XPS 13 9370 combo jack: make the internal mic unavailable while a jack is plugged in,
# so PipeWire switches to the headset mic (and back when unplugged).
#
# The kernel reports the combo jack as "Headphone Mic Jack" (the headset mic itself is a
# phantom jack: the hardware can't tell whether the plug has a mic). PipeWire's stock
# internal-mic path ignores that jack, so the internal mic keeps winning on priority.
# We add a copy of that path that does honour it, plus a copy of the default profile set
# that uses it. Only cards that udev tags with ACP_PROFILE_SET=laptop-dell-headset-jack.conf
# use them (see /usr/lib/udev/rules.d/91-laptop-dell-headset-jack.rules): other laptops
# keep the stock profile set.
#
# Generated from the installed files so they follow PipeWire updates. Run by build.sh;
# can also be run by hand on a host with `bootc usr-overlay` to test.
set -euo pipefail

ACP=/usr/share/alsa-card-profile/mixer
SRC_PATH=$ACP/paths/analog-input-internal-mic.conf
NEW_PATH=$ACP/paths/laptop-internal-mic-headset-jack.conf
NEW_SET=$ACP/profile-sets/laptop-dell-headset-jack.conf

if grep -q '^\[Jack Headphone Mic\]' "$SRC_PATH"; then
    echo "$SRC_PATH already handles 'Headphone Mic' upstream: drop this workaround"; exit 1
fi
cp "$SRC_PATH" "$NEW_PATH"
printf '\n; laptop-image: internal mic off while the combo jack is plugged in\n[Jack Headphone Mic]\nstate.plugged = no\nstate.unplugged = unknown\n' >> "$NEW_PATH"

sed '/^paths-input *=/ s/ analog-input-internal-mic / laptop-internal-mic-headset-jack /' \
    "$ACP/profile-sets/default.conf" > "$NEW_SET"
grep -q ' laptop-internal-mic-headset-jack ' "$NEW_SET" \
    || { echo "analog-input-internal-mic not found in default.conf paths-input"; exit 1; }
! grep -q ' analog-input-internal-mic ' "$NEW_SET" \
    || { echo "stock internal-mic path still referenced in $NEW_SET"; exit 1; }
echo "wrote $NEW_PATH and $NEW_SET"
