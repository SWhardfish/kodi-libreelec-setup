# Kodi / LibreELEC Media Server Setup

Configuration, scripts and documentation for a Raspberry Pi 5 running
**LibreELEC** (Kodi) that acts as a home media centre, SMB file server and
automated torrent downloader.

- Plays a TV show / movie library from a USB hard drive
- Shares the drive on the local network over SMB (guest access)
- Runs Transmission in Docker and **auto-sorts finished downloads** into the
  Kodi library using Kodi-friendly names
- Keeps persistent logs and disables WiFi power-save for reliability

A fresh install can be reproduced with `setup.sh`. Detailed notes live in
[LIBREELEC_SETUP.md](LIBREELEC_SETUP.md).

## Hardware and software

| | |
|--|--|
| Device | Raspberry Pi 5 Model B, 2 GB RAM |
| Boot media | 16 GB SD card |
| Storage | WD Elements 1 TB USB drive, NTFS, volume label `Elements` |
| Network | WiFi (`wlan0`); Ethernet recommended, see [Reliability](#reliability) |
| OS | LibreELEC 12.2.1 (RPi5.aarch64), Kodi Nexus, Arctic Zephyr Mod skin |
| Extras | Docker via the `service.system.docker` add-on |

## Repository layout

```
.
├── setup.sh                         # Fresh-install script (run on the Pi)
├── LIBREELEC_SETUP.md               # Detailed setup notes and maintenance
├── config/
│   ├── autostart.sh                 # -> /storage/.config/autostart.sh
│   ├── journald.conf                # -> /storage/.config/journald.conf
│   ├── udevil.conf                  # -> /storage/.config/udevil.conf
│   └── kodi/
│       ├── sources.xml              # -> /storage/.kodi/userdata/sources.xml
│       └── guisettings-overrides.xml# Notes on customised Kodi settings
└── transmission/
    ├── torrent-sort.sh              # Runs when a torrent completes
    └── sort-all.sh                  # Sorts everything already in /complete
```

## Drive layout

The automounter mounts the drive (`ntfs3`, read-write) at
`/var/media/Elements` (`/media` is a symlink to `/var/media`).

```
/var/media/Elements/
├── Media/
│   ├── TV shows/
│   └── Movies/
└── torrents/
    ├── config/        # Transmission config, scripts, sort.log
    ├── downloads/     # complete/ and incomplete/
    └── watch/         # drop .torrent files here
```

## Installation

1. Install LibreELEC on the Pi and enable SSH (LibreELEC settings add-on).
2. Plug in the USB drive. Its NTFS volume label must be `Elements`, so that it
   mounts at `/var/media/Elements`.
3. In Kodi install the Docker add-on: *Add-ons > Install from repository >
   LibreELEC Add-ons > Services > service.system.docker*.
4. Copy this repo to the Pi and run the setup script:

   ```sh
   scp -r . root@<pi-ip>:/storage/kodi-setup
   ssh root@<pi-ip>
   cd /storage/kodi-setup && sh setup.sh
   ```

   The script creates the folder structure, installs the config files, pulls
   and starts the Transmission container, enables the auto-sort script and
   installs the Kodi sources.
5. Reboot, then in Kodi:
   - set scrapers: TV shows = TheTVDB, Movies = TMDB
   - **disable** *Settings > Media > Library > Clean library on update*, which
     otherwise wipes the library whenever the drive is briefly unavailable
6. Optional: enable the Kodi web interface (*Settings > Services > Control*)
   and set your own username and password.

## Services and access

| Service | Address |
|---------|---------|
| SMB share | `\\<pi-ip>\Elements` or `smb://<pi-ip>/Elements/` (guest, read/write) |
| Transmission web UI | `http://<pi-ip>:9091` |
| Kodi web UI | `http://<pi-ip>:8080` (if enabled) |
| SSH | `root@<pi-ip>` |

Peer traffic uses port 51413 (TCP and UDP); forward it on your router if you
want incoming connections.

> **Security:** SMB and Transmission are unauthenticated and intended for a
> trusted home LAN only. Set your own SSH password (LibreELEC settings add-on)
> and do not expose these ports to the internet. No credentials are stored in
> this repository, so keep it that way. Use placeholders in documentation.

## Auto-sort of downloads

Transmission calls `torrent-sort.sh` when a download finishes. It runs inside
the container, where `/media` maps to the host's `Media` folder.

| Detected | Result |
|----------|--------|
| Name contains `S01E01` style token | `/media/TV shows/<Show>/Season 01/<Show> - S01E01 - <Title>.mkv`, matched case-insensitively against existing show folders |
| Anything else | `/media/Movies/<Title (Year)>/<Title (Year)>.mkv` |

Only video and subtitle files are kept; `.nfo`, `.jpg`, `.txt`, `.exe`, `.url`,
`.sfv` and similar files are deleted. Seeding is disabled (`ratio-limit` 0).

To sort files already sitting in `complete/`:

```sh
docker exec transmission /config/sort-all.sh
docker exec transmission cat /config/sort.log
```

## Reliability

Problems seen on this setup were the SMB share disappearing and the USB drive
needing an NTFS repair from a laptop. What is in place and what to check:

- **Persistent journal.** `autostart.sh` stores the journal on the SD card
  (capped at 50 MB) so logs survive a reboot. After a failure, inspect the
  previous boot:

  ```sh
  journalctl -k -b -1 | grep -i -E "ntfs|usb|reset|I/O error|voltage"
  journalctl --list-boots
  ```

- **WiFi power-save is disabled** at boot, since it causes intermittent
  unreachability. Verify with `iw dev wlan0 get power_save`.
- **Keep the drive under about 85% full.** NTFS at 99% fragments heavily and is
  more likely to be left dirty after an unclean disconnect.
- **Power.** A bus-powered HDD on a Pi 5 needs the official 27 W (5 A) supply.
  Check `vcgencmd get_throttled` (`0x0` = no undervoltage since boot), or use a
  powered USB hub or a drive with its own supply.
- **Use Ethernet** if you can. A wired profile is already configured.
- **Repair a dirty NTFS volume** by plugging the drive into Windows and running
  `chkdsk X: /f`. LibreELEC does not ship `ntfsfix`, so repairs are not
  possible on the Pi itself.
- **Force a read-write mount** after an unclean shutdown:
  `mount -t ntfs3 -o force,rw /dev/sda1 /var/media/Elements`.
- Formatting the drive as ext4 is far more robust on Linux, but Windows cannot
  read it natively.

## Maintenance

- **Recreate the Transmission container** (for example after an image update):
  `docker stop transmission && docker rm transmission`, then re-run the
  `docker run` command from `setup.sh` / `LIBREELEC_SETUP.md`. Always use
  `/var/media/Elements/...` paths with `bind-propagation=rslave`, so the
  container sees the drive again after a reconnect.
- **Kodi logs:** `/storage/.kodi/temp/kodi.log`, `kodi.old.log` and
  `kodi_crashlog_*.log`.
- **Deploy a changed script** to the Pi, e.g.
  `scp config/autostart.sh root@<pi-ip>:/storage/.config/` and make it
  executable.
- Shell scripts and configs are kept as LF (see `.gitattributes`); CRLF endings
  will break them on the Pi.

## Known benign Kodi log messages

`CRssManager: error loading RssFeeds.xml`, `DBus error: UPower not provided`,
`[xkb] couldn't find Compose file`, `Failed to connect to sdpd` and
`[display-info] Error parsing EDID` appear at every start and can be ignored.
