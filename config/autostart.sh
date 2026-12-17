#!/bin/sh
# LibreELEC /storage/.config/autostart.sh
#
# The USB drive (NTFS label "Elements") is mounted by LibreELEC's automounter
# at /var/media/Elements, and Samba auto-shares it as \Kodi\Elements.
# This script no longer remounts the drive.

bindmount() { # bindmount <src> <dst>  (idempotent)
    grep -q " $2 " /proc/mounts || mount --bind "$1" "$2"
}

# Override udevil config to fix NTFS mount permissions (removes fmask=0133)
bindmount /storage/.config/udevil.conf /etc/udevil/udevil.conf

# Persistent journal so logs survive reboots / network or USB drops.
# /etc is read-only and /var/log is RAM, so bind-mount config + storage over them.
mkdir -p /storage/.journal /var/log/journal
bindmount /storage/.journal /var/log/journal
bindmount /storage/.config/journald.conf /etc/systemd/journald.conf
systemctl restart systemd-journald
journalctl --flush

# Disable WiFi power-save (causes intermittent unreachability). Wait for wlan0.
(
    for i in $(seq 1 30); do
        iw dev wlan0 set power_save off 2>/dev/null && break
        sleep 2
    done
) &
