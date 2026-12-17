#!/bin/sh
# LibreELEC fresh-install setup script
# Run this via SSH after a clean LibreELEC install:
#   ssh root@<pi-ip>
#   sh setup.sh
#
# Prerequisites:
#   - WD Elements 1TB drive connected and auto-mounted as /var/media/Elements/
#     (its NTFS label must be "Media")
#   - Docker addon installed via Kodi: Add-ons > Install from repository >
#     LibreELEC Add-ons > Services > service.system.docker
#   - Internet access for docker pull

set -e

DRIVE=/var/media/Elements
CONFIG_DIR="$DRIVE/torrents/config"
DOWNLOADS_DIR="$DRIVE/torrents/downloads"
WATCH_DIR="$DRIVE/torrents/watch"
MEDIA_DIR="$DRIVE/Media"

echo "=== Step 1: Create directory structure ==="
mkdir -p "$CONFIG_DIR"
mkdir -p "$DOWNLOADS_DIR/complete"
mkdir -p "$DOWNLOADS_DIR/incomplete"
mkdir -p "$WATCH_DIR"
mkdir -p "$MEDIA_DIR/TV shows"
mkdir -p "$MEDIA_DIR/Movies"
echo "Directories created."

echo ""
echo "=== Step 2: Install autostart.sh (NTFS mount + Samba) ==="
cp config/autostart.sh /storage/.config/autostart.sh
chmod +x /storage/.config/autostart.sh
echo "autostart.sh installed."

echo ""
echo "=== Step 3: Install udevil.conf override ==="
# The udevil.conf override removes fmask=0133 from NTFS mounts so files are writable.
cp config/udevil.conf /storage/.config/udevil.conf
cp config/journald.conf /storage/.config/journald.conf
echo "udevil.conf installed."

echo ""
echo "=== Step 4: Mount the drive now (without rebooting) ==="
mount --bind /storage/.config/udevil.conf /etc/udevil/udevil.conf
DEV=$(readlink -f /dev/disk/by-label/Media 2>/dev/null)
if [ -z "$DEV" ]; then
    echo "WARNING: Drive with label 'Media' not found. Check USB connection."
    echo "  You can mount manually: mount -t ntfs3 -o rw,noatime /dev/sdX1 /media/Media"
else
    umount /media/Media 2>/dev/null || true
    umount "$DEV" 2>/dev/null || true
    mkdir -p /media/Media
    mount -t ntfs3 -o rw,noatime "$DEV" /media/Media
    echo "Drive mounted at /media/Media (symlink: /var/media/Elements -> /media/Media)"
fi

echo ""
echo "=== Step 5: Install torrent-sort.sh and sort-all.sh ==="
cp transmission/torrent-sort.sh "$CONFIG_DIR/torrent-sort.sh"
cp transmission/sort-all.sh "$CONFIG_DIR/sort-all.sh"
chmod +x "$CONFIG_DIR/torrent-sort.sh"
chmod +x "$CONFIG_DIR/sort-all.sh"
echo "Sort scripts installed to $CONFIG_DIR"

echo ""
echo "=== Step 6: Pull Transmission Docker image ==="
docker pull lscr.io/linuxserver/transmission
echo "Image pulled."

echo ""
echo "=== Step 7: Create Transmission container ==="
# Stop and remove any existing container first
docker stop transmission 2>/dev/null || true
docker rm transmission 2>/dev/null || true

docker run -d \
  --name=transmission \
  -e PUID=0 \
  -e PGID=0 \
  -e TZ=Europe/Stockholm \
  -p 9091:9091 \
  -p 51413:51413 \
  -p 51413:51413/udp \
  --mount type=bind,source=/var/media/Elements/torrents/downloads,target=/downloads,bind-propagation=rslave \
  --mount type=bind,source=/var/media/Elements/torrents/watch,target=/watch,bind-propagation=rslave \
  --mount type=bind,source=/var/media/Elements/torrents/config,target=/config,bind-propagation=rslave \
  --mount type=bind,source=/var/media/Elements/Media,target=/media,bind-propagation=rslave \
  --restart unless-stopped \
  lscr.io/linuxserver/transmission

echo "Container created. Waiting 10 seconds for first-run config generation..."
sleep 10

echo ""
echo "=== Step 8: Apply Transmission settings ==="
# Stop container to safely edit settings.json
docker stop transmission

SETTINGS="$CONFIG_DIR/settings.json"
if [ ! -f "$SETTINGS" ]; then
    echo "ERROR: settings.json not found at $SETTINGS"
    echo "  The container may not have started correctly. Check: docker logs transmission"
    exit 1
fi

# No seeding after download completes
sed -i 's/"ratio-limit": 2.0/"ratio-limit": 0.0/' "$SETTINGS"
sed -i 's/"ratio-limit-enabled": false/"ratio-limit-enabled": true/' "$SETTINGS"

# Enable auto-sort script
sed -i 's/"script-torrent-done-enabled": false/"script-torrent-done-enabled": true/' "$SETTINGS"
sed -i 's|"script-torrent-done-filename": ""|"script-torrent-done-filename": "/config/torrent-sort.sh"|' "$SETTINGS"

echo "Settings patched."
docker start transmission
echo "Transmission started."

echo ""
echo "=== Step 9: Install Kodi sources.xml ==="
KODI_USERDATA=/storage/.kodi/userdata
if [ -d "$KODI_USERDATA" ]; then
    cp config/kodi/sources.xml "$KODI_USERDATA/sources.xml"
    echo "sources.xml installed. Restart Kodi and run a library scan."
else
    echo "WARNING: Kodi userdata not found at $KODI_USERDATA"
    echo "  Install sources.xml manually after Kodi first run."
fi

echo ""
echo "=== Setup complete! ==="
echo ""
echo "Next steps:"
echo "  1. Reboot to verify autostart.sh mounts the drive correctly"
echo "  2. Open Kodi and set up scrapers via GUI:"
echo "     Settings > Media > Library > Video sources"
echo "     Add TV Shows: /var/media/Elements/Media/TV shows/ (scraper: TheTVDB)"
echo "     Add Movies:   /var/media/Elements/Media/Movies/  (scraper: TMDB)"
echo "  3. IMPORTANT: Set 'videolibrary.cleanonupdate' to false in Kodi settings"
echo "     Settings > Media > Library > uncheck 'Clean library on update'"
echo "  4. Transmission web UI: http://<pi-ip>:9091"
echo "  5. Kodi web UI:         http://<pi-ip>:8080"
echo "  6. SMB share:           \\\\<pi-ip>\\Media"
echo ""
echo "Sort log: $CONFIG_DIR/sort.log"
echo "To manually sort files already in /downloads/complete/:"
echo "  docker exec transmission /config/sort-all.sh"
