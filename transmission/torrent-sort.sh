#!/bin/sh
# Transmission post-download sort script
# Called with: TR_TORRENT_NAME, TR_TORRENT_DIR set by Transmission
# Deploy to: /var/media/Elements/torrents/config/torrent-sort.sh (host)
#            /config/torrent-sort.sh (inside container)

LOG=/config/sort.log
TV_DIR="/media/TV shows"
MOVIES_DIR=/media/Movies

KEEP_EXTS="mkv mp4 avi mov wmv m4v ts srt sub ass ssa idx vtt"

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') $1" >> "$LOG"
}

is_keepable() {
    ext=$(echo "$1" | sed 's/.*\.//' | tr '[:upper:]' '[:lower:]')
    for e in $KEEP_EXTS; do
        [ "$ext" = "$e" ] && return 0
    done
    return 1
}

clean_token() {
    echo "$1" | sed 's/[._]/ /g; s/  */ /g; s/^ //; s/ $//'
}

parse_movie_name() {
    RAW="$1"
    YEAR=$(echo "$RAW" | sed -n 's/.*\(\(19\|20\)[0-9][0-9]\).*/\1/p' | head -1)
    if [ -n "$YEAR" ]; then
        TITLE_RAW=$(echo "$RAW" | sed "s/[._]*${YEAR}.*//")
    else
        TITLE_RAW=$(echo "$RAW" | sed 's/[._][Ss]ub.*//; s/[._][Hh][Dd][Rr][Pp].*//; s/[._][Hh][Ee][Vv][Cc].*//; s/[._][Xx]26[45].*//; s/[._][Bb]lu[Rr]ay.*//; s/[._][Bb][Dd][Rr]ip.*//; s/[._][Dd][Vv][Dd].*//; s/[._][Ww][Ee][Bb][Rr]ip.*//; s/[._][Ww][Ee][Bb]-[Dd][Ll].*//; s/[._][12][0-9][0-9][0-9][pP].*//')
    fi
    MOVIE_TITLE=$(clean_token "$TITLE_RAW")
    MOVIE_YEAR="$YEAR"
}

movie_folder_name() {
    parse_movie_name "$1"
    if [ -n "$MOVIE_YEAR" ]; then
        echo "${MOVIE_TITLE} (${MOVIE_YEAR})"
    else
        echo "$MOVIE_TITLE"
    fi
}

is_tv() {
    echo "$1" | grep -qiE '[Ss][0-9]{1,2}[Ee][0-9]{1,2}'
}

tv_show_name() {
    echo "$1" | sed 's/[Ss][0-9]\{1,2\}[Ee][0-9]\{1,2\}.*//' | sed 's/[._]/ /g; s/  */ /g; s/^ //; s/ $//' | sed 's/- $//'
}

tv_episode_token() {
    echo "$1" | grep -oiE '[Ss][0-9]{1,2}[Ee][0-9]{1,2}' | head -1 | tr '[:lower:]' '[:upper:]'
}

tv_season_num() {
    echo "$1" | grep -oiE '[Ss][0-9]{1,2}' | sed 's/[Ss]//' | sed 's/^0*//'
}

tv_episode_title() {
    RAW=$(echo "$1" | sed 's/.*[Ss][0-9]\{1,2\}[Ee][0-9]\{1,2\}//')
    RAW=$(echo "$RAW" | sed 's/^[._-]*//')
    RAW=$(echo "$RAW" | sed 's/\.[a-zA-Z0-9]*$//')
    RAW=$(echo "$RAW" | sed 's/[._][12][0-9][0-9][0-9][pPiI].*//; s/[._][Bb]lu[Rr]ay.*//; s/[._][Bb][Dd][Rr]ip.*//; s/[._][Ww][Ee][Bb].*//; s/[._][Hh][Dd][Tt][Vv].*//; s/[._][Xx]26[45].*//; s/[._][Hh][Ee][Vv][Cc].*//; s/[._][Xx][Vv][Ii][Dd].*//')
    echo "$RAW" | sed 's/[._]/ /g; s/  */ /g; s/^ //; s/ $//'
}

find_folder_ci() {
    PARENT="$1"
    TARGET="$2"
    TARGET_LOWER=$(echo "$TARGET" | tr '[:upper:]' '[:lower:]')
    ls "$PARENT" 2>/dev/null | while IFS= read -r folder; do
        folder_lower=$(echo "$folder" | tr '[:upper:]' '[:lower:]')
        if [ "$folder_lower" = "$TARGET_LOWER" ]; then
            echo "$folder"
            return
        fi
    done
}

clean_junk() {
    TARGET_PATH="$1"
    find "$TARGET_PATH" -type f | while IFS= read -r f; do
        if ! is_keepable "$f"; then
            log "  DELETE junk: $f"
            rm -f "$f"
        fi
    done
    find "$TARGET_PATH" -type d -empty -not -path "$TARGET_PATH" -delete 2>/dev/null
}

process_tv_file() {
    VIDEO="$1"
    BASENAME=$(basename "$VIDEO")
    SHOW_GUESS=$(tv_show_name "$BASENAME")
    EP_TOKEN=$(tv_episode_token "$BASENAME")
    SEASON_NUM=$(tv_season_num "$EP_TOKEN")
    SEASON_NUM=${SEASON_NUM:-1}
    EP_TITLE=$(tv_episode_title "$BASENAME")
    EXT=$(echo "$BASENAME" | sed 's/.*\.//' | tr '[:upper:]' '[:lower:]')

    SEASON_PAD=$(printf '%02d' "$SEASON_NUM")
    SEASON_DIR="Season $SEASON_PAD"

    MATCHED_SHOW=$(find_folder_ci "$TV_DIR" "$SHOW_GUESS")
    if [ -z "$MATCHED_SHOW" ]; then
        MATCHED_SHOW="$SHOW_GUESS"
        log "  No existing folder for '$SHOW_GUESS' -- will create"
    else
        log "  Matched show folder: '$MATCHED_SHOW'"
    fi

    DEST_DIR="$TV_DIR/$MATCHED_SHOW/$SEASON_DIR"
    mkdir -p "$DEST_DIR"

    if [ -n "$EP_TITLE" ]; then
        NEW_NAME="${MATCHED_SHOW} - ${EP_TOKEN} - ${EP_TITLE}.${EXT}"
    else
        NEW_NAME="${MATCHED_SHOW} - ${EP_TOKEN}.${EXT}"
    fi

    DEST_FILE="$DEST_DIR/$NEW_NAME"
    log "  MOVE: $VIDEO -> $DEST_FILE"
    mv "$VIDEO" "$DEST_FILE"
}

# --- MAIN ---

log "=== torrent-sort called: TR_TORRENT_NAME=${TR_TORRENT_NAME} TR_TORRENT_DIR=${TR_TORRENT_DIR} ==="

SRC="${TR_TORRENT_DIR}/${TR_TORRENT_NAME}"

if [ ! -e "$SRC" ]; then
    log "ERROR: source not found: $SRC"
    exit 1
fi

if is_tv "$TR_TORRENT_NAME"; then
    log "Detected as TV"

    if [ -f "$SRC" ]; then
        process_tv_file "$SRC"
    else
        find "$SRC" -type f | grep -iE '\.(mkv|mp4|avi|mov|wmv|m4v|ts)$' | while IFS= read -r VIDEO; do
            process_tv_file "$VIDEO"
        done
        clean_junk "$SRC"
        find "$SRC" -type d -empty -delete 2>/dev/null
    fi

else
    log "Detected as Movie"

    FOLDER_NAME=$(movie_folder_name "$TR_TORRENT_NAME")
    DEST_DIR="$MOVIES_DIR/$FOLDER_NAME"
    mkdir -p "$DEST_DIR"
    log "  Movie folder: $DEST_DIR"

    if [ -f "$SRC" ]; then
        BASENAME=$(basename "$SRC")
        EXT=$(echo "$BASENAME" | sed 's/.*\.//' | tr '[:upper:]' '[:lower:]')
        if is_keepable "$SRC"; then
            NEW_NAME="${FOLDER_NAME}.${EXT}"
            log "  MOVE: $SRC -> $DEST_DIR/$NEW_NAME"
            mv "$SRC" "$DEST_DIR/$NEW_NAME"
        else
            log "  SKIP non-video single file: $SRC"
        fi
    else
        find "$SRC" -type f | while IFS= read -r f; do
            if is_keepable "$f"; then
                BNAME=$(basename "$f")
                log "  MOVE: $f -> $DEST_DIR/$BNAME"
                mv "$f" "$DEST_DIR/$BNAME"
            else
                log "  DELETE junk: $f"
                rm -f "$f"
            fi
        done
        find "$SRC" -type d -empty -delete 2>/dev/null
    fi
fi

log "=== done ==="
