# LibreELEC Setup Documentation

## Hardware

| Component | Detail |
|-----------|--------|
| Device | Raspberry Pi 5 Model B Rev 1.0 |
| RAM | 2 GB |
| Boot media | 16 GB SD card (DDR50) |
| USB storage | WD Elements 1 TB (USB, mounted as `/var/media/Elements/`) |
| Input | Logitech K400 wireless keyboard (via USB receiver) |
| Network | WiFi (wlan0) — 192.168.1.129 |
| Audio/Video | HDMI (vc4hdmi0) |

## Software

| | |
|--|--|
| OS | LibreELEC 12.2.1 (official) |
| Arch | RPi5.aarch64 |
| Kernel | Linux 6.12.56 |
| Kodi | Nexus (with Arctic Zephyr Mod skin) |
| Docker | Enabled via service.system.docker addon |

## Network Identity

| | |
|--|--|
| Hostname | Kodi |
| IP | 192.168.1.129 (WiFi) |
| SSH | root / `<your-ssh-password>` |
| SMB | Guest access (no password) |

## USB Drive — `/media/Media`

The Samsung 2 TB drive is formatted as **NTFS** and mounted at `/media/Media`.

### Directory Structure

```
/media/Media/
├── Media/
│   ├── TV shows/      # Video library — TV shows
│   └── Movies/        # Video library — Movies
└── torrents/          # Transmission working directory
    ├── config/
    ├── downloads/
    └── watch/
```

### Auto-mount on Boot

The drive is mounted via `/storage/.config/autostart.sh`:

```sh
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
```

> **Note:** The drive is found by its NTFS volume label "Media" rather than a
> device path like `/dev/sda1`, so it works regardless of which USB port is used.
> The label was set when the drive was formatted/fixed on Windows.
>
> The udevil config override removes `fmask=0133` from NTFS mounts so files are
> writable. The Samba restart ensures the Media share appears after mounting.

### Samba Network Share

The drive is automatically shared on the network by LibreELEC's auto-share feature.
Any directory under `/media/` gets a Samba share named after the folder.

- **Share name:** `Media`
- **Network path:** `\\Kodi\Media\` or `smb://192.168.1.129/Media/`
- **Access:** Public (no password required)
- **Read/Write:** Yes

To browse from Android (Total Commander): `smb://192.168.1.129/Media/`

## Kodi Video Sources

Configured in `/storage/.kodi/userdata/sources.xml`:

| Source name | Path | Content type |
|-------------|------|--------------|
| TV Shows | `/media/Media/Media/TV shows/` | TV Shows |
| Movies | `/media/Media/Media/Movies/` | Movies |

After adding media files, go to Kodi Settings > Media > Library and run
"Update Library" to scan the new content.

## Docker & Transmission

Docker is installed as the LibreELEC addon `service.system.docker`.
It starts automatically on boot.

### Transmission Container

The Transmission torrent client runs as a Docker container using the
[linuxserver/transmission](https://docs.linuxserver.io/images/docker-transmission/) image.

**Current container** (recreated 2026-05-31 with mount propagation + media sort):

```sh
docker run -d \
  --name=transmission \
  -e PUID=0 \
  -e PGID=0 \
  -e TZ=Europe/Stockholm \
  -p 9091:9091 \
  -p 51413:51413 \
  -p 51413:51413/udp \
  --mount type=bind,source=/var/media/Media/torrents/downloads,target=/downloads,bind-propagation=rslave \
  --mount type=bind,source=/var/media/Media/torrents/watch,target=/watch,bind-propagation=rslave \
  --mount type=bind,source=/var/media/Media/torrents/config,target=/config,bind-propagation=rslave \
  --mount type=bind,source=/var/media/Media/Media,target=/media,bind-propagation=rslave \
  --restart unless-stopped \
  lscr.io/linuxserver/transmission
```

> **Important:** Use `/var/media/Media/...` (not `/media/Media/...`) in Docker
> bind mounts. On LibreELEC, `/media/` is a symlink to `/var/media/`, and Docker
> resolves the real path at container creation time.
>
> The `bind-propagation=rslave` flag ensures that if the USB drive disconnects
> and reconnects, the container sees the fresh mount rather than writing to a
> stale overlay in RAM.
>
> The `/media` mount inside the container gives the sort script access to the
> TV Shows and Movies directories.

### Recreating Transmission

If you ever need to recreate the container (e.g. after an image update):

```sh
docker stop transmission && docker rm transmission
```

Then re-run the `docker run` command above.

### Download Directories

Transmission uses subdirectories under `/downloads` inside the container,
which map to the drive as follows:

| Container path | Host path |
|----------------|-----------|
| `/downloads/complete/` | `/media/Media/torrents/downloads/complete/` |
| `/downloads/incomplete/` | `/media/Media/torrents/downloads/incomplete/` |
| `/watch/` | `/media/Media/torrents/watch/` (drop .torrent files here) |
| `/config/` | `/media/Media/torrents/config/` |

### Transmission Web UI

- **URL:** http://192.168.1.129:9091
- **No authentication** (public access on local network)

### Transmission Ports

| Port | Protocol | Purpose |
|------|----------|---------|
| 9091 | TCP | Web UI |
| 51413 | TCP+UDP | Peer connections (ensure forwarded on router) |

### Auto-sort Script

When a download completes, Transmission automatically moves it to the correct
library folder using `/config/torrent-sort.sh`.

**How it works:**

- If filename contains `S01E01` pattern → **TV Show**
  - Extracts show name from filename (cleans dots/underscores)
  - Case-insensitive match against existing folders in `/media/TV shows/`; creates new folder if no match
  - Creates season subfolder (e.g. `Season 03/`)
  - Renames file to Kodi-standard `Show Name - S03E07 - Episode Title.mkv`
- Otherwise → **Movie**
  - Parses `Title (Year)` from torrent name (e.g. `The Dark Knight (2008)`)
  - Creates `/media/Movies/Title (Year)/` folder
  - Renames file to `Title (Year).mkv`
- Junk removal: `.nfo`, `.jpg`, `.png`, `.txt`, `.exe`, `.url`, `.sfv`, etc. are deleted; only video and subtitle files are kept

**Sort log:** `/config/sort.log` (inside container) =
`/var/media/Elements/torrents/config/sort.log` (on host)

**Transmission settings** (in `settings.json`, edit while stopped):
```json
"ratio-limit": 0.0,
"ratio-limit-enabled": true,
"script-torrent-done-enabled": true,
"script-torrent-done-filename": "/config/torrent-sort.sh",
```

**Container path mapping for the sort script:**

| Container path | Host path |
|----------------|-----------|
| `/media/TV shows/` | `/var/media/Elements/Media/TV shows/` |
| `/media/Movies/` | `/var/media/Elements/Media/Movies/` |

**Behaviour summary:**
- TV naming: `Show Name - S01E01 - Episode Title.mkv` (Kodi scraper-ready)
- TV destination: `/media/TV shows/<Show Name>/Season 01/`
- Movie naming: folder = `Title (Year)`; file renamed to match
- Movie destination: `/media/Movies/Title (Year)/`
- Seeding: disabled — `ratio-limit` set to `0.0` so Transmission stops immediately on completion

## Maintenance Notes

### If the drive doesn't appear after reboot

The NTFS dirty bit or USB detection timing can prevent auto-mount. SSH in and run:

```sh
mount -t ntfs3 -o force,rw /dev/sda1 /media/Media
```

### Manually sort files in /complete

If files are sitting in the complete folder (e.g. from before the script existed),
run:

```sh
docker exec transmission /config/sort-all.sh
```

Check the log afterwards: `docker exec transmission cat /config/sort.log`

### If Transmission can't access downloads

If Transmission shows "Waiting to download 0B" or logs permission errors,
the container's bind mounts may be broken. Recreate using the command in
the "Transmission Container" section above.

### Kodi crash logs

Located at `/storage/.kodi/temp/`:
- `kodi.log` — current session
- `kodi.old.log` — previous session
- `kodi_crashlog_*.log` — crash dumps

### Known benign errors in Kodi log

These appear on every startup and are harmless:
- `CRssManager: error loading RssFeeds.xml` — RSS feeds not configured
- `DBus error: UPower not provided` — power management not available
- `[xkb] couldn't find Compose file` — locale not fully configured
- `JSONRPC Server: Failed to connect to sdpd` — Bluetooth SDP not running
- `[display-info] Error parsing EDID` — TV's EDID has minor spec violation
