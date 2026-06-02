#!/bin/sh
# Manually sort all files already sitting in /downloads/complete/
# Run inside the Transmission container:
#   docker exec transmission /config/sort-all.sh

for f in /downloads/complete/*; do
    [ ! -e "$f" ] && continue
    NAME=$(basename "$f")
    TR_TORRENT_DIR=/downloads/complete TR_TORRENT_NAME="$NAME" /config/torrent-sort.sh
done
