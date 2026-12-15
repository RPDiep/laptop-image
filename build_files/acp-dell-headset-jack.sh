#!/usr/bin/bash
# Dell XPS 13 9370 combo jack: make the internal mic and the speakers unavailable while a
# jack is plugged in, so PipeWire uses the headset (and switches back when unplugged).
#
# The kernel reports the combo jack as "Headphone Mic Jack" (the headset mic itself is a
# phantom jack: the hardware can't tell whether the plug has a mic). PipeWire's stock
# internal-mic and speaker paths ignore that jack, so the internal mic kept winning on
# priority, and at boot the remembered speaker output was restored over the headphones.
# We add copies of those paths that do honour it, plus a copy of the default profile set
# that uses them. Only cards that udev tags with ACP_PROFILE_SET=laptop-dell-headset-jack.conf
# use them (see /usr/lib/udev/rules.d/91-laptop-dell-headset-jack.rules): other laptops
# keep the stock profile set.
#
# Generated from the installed files so they follow PipeWire updates. Run by build.sh;
# can also be run by hand on a host with `bootc usr-overlay` to test.
set -euo pipefail

ACP=/usr/share/alsa-card-profile/mixer
NEW_SET=$ACP/profile-sets/laptop-dell-headset-jack.conf

cp "$ACP/profile-sets/default.conf" "$NEW_SET"

# replace_path <stock path> <new path> <paths-input|paths-output>
replace_path() {
    local src=$ACP/paths/$1.conf new=$ACP/paths/$2.conf
    if grep -q '^\[Jack Headphone Mic\]' "$src"; then
        echo "$src already handles 'Headphone Mic': check whether this workaround is still needed"; exit 1
    fi
    cp "$src" "$new"
    printf '\n; laptop-image: off while the combo jack is plugged in\n[Jack Headphone Mic]\nstate.plugged = no\nstate.unplugged = unknown\n' >> "$new"
    sed -i "/^$3 *=/ s/ $1\( \|\$\)/ $2\1/" "$NEW_SET"
    grep -Eq "^$3 *=.* $2( |\$)" "$NEW_SET" || { echo "$1 not found in default.conf $3"; exit 1; }
    ! grep -Eq "^$3 *=.* $1( |\$)" "$NEW_SET" || { echo "$1 still referenced in $NEW_SET"; exit 1; }
    echo "wrote $new"
}

replace_path analog-input-internal-mic laptop-internal-mic-headset-jack paths-input
replace_path analog-output-speaker     laptop-speaker-headset-jack      paths-output
echo "wrote $NEW_SET"
