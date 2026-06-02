#!/bin/sh

# Override udevil config to fix NTFS mount permissions
mount --bind /storage/.config/udevil.conf /etc/udevil/udevil.conf

# Wait for USB drive to be detected
sleep 5

# Find the Media drive by label, remount writable
DEV=$(readlink -f /dev/disk/by-label/Media 2>/dev/null)
if [ -n "$DEV" ]; then
    # Unmount the automounted (read-only) version
    umount /media/Media 2>/dev/null
    umount $DEV 2>/dev/null
    mkdir -p /media/Media
    mount -t ntfs3 -o rw,noatime $DEV /media/Media

    # Regenerate Samba config so Media share appears
    /usr/lib/samba/samba-config
    systemctl restart smbd nmbd
fi
