#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

# --- Configuration (override via environment variables) ---
# Recommended defaults for Android/Termux.
SRC=${SRC:-"/storage/emulated/0/Music"}
# Required. Example: "user@192.168.57.195:/d/Music"
DST=${DST:-""}
TMP=${TMP:-"$HOME/music_sync"}

usage() {
    cat <<'EOF'
Usage:
    DST="user@host:/path/to/Music" [SRC="/path/on/phone"] ./sync_music.sh

Environment variables:
    SRC            Source folder on the phone (default: /storage/emulated/0/Music)
    DST            Destination in rsync remote format (required)
    TMP            Local temp dir for cache/index (default: $HOME/music_sync)
    PROGRESS_EVERY Print a progress line every N files (default: 200)
    DEBUG          Set to 1 to print cache-hit lines (default: 0)
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    usage
    exit 0
fi

if [[ -z "$DST" ]]; then
    echo "ERROR: DST is required."
    echo
    usage
    exit 2
fi

if [[ ! -d "$SRC" ]]; then
    echo "ERROR: SRC directory not found: $SRC"
    exit 2
fi

CACHE="$TMP/hash_cache.tsv"
OUT="$TMP/musica.sha256"

mkdir -p "$TMP"
touch "$CACHE"

cd "$SRC"

declare -A HASHCACHE

# Basic telemetry
PROGRESS_EVERY=${PROGRESS_EVERY:-200}
DEBUG=${DEBUG:-0}                      # 1 = also print cache hit lines
HIT_COUNT=0
REHASH_COUNT=0
NEW_COUNT=0
START_EPOCH=$(date +%s)

echo "==> Loading existing hash cache..."
while IFS=$'\t' read -r hash size mtime path; do

    hash=${hash%$'\r'}
    size=${size%$'\r'}
    mtime=${mtime%$'\r'}
    path=${path%$'\r'}

    [[ -z "${path:-}" ]] && continue
    HASHCACHE["$path"]="$hash"$'\t'"$size"$'\t'"$mtime"
done < "$CACHE"

TOTAL=$(find . -type f | wc -l)
COUNT=0

> "$OUT"
NEW_CACHE=$(mktemp -p "$TMP" hash_cache.XXXXXX)

echo "==> Building hash index (using cache hits when size+mtime match)..."

while IFS= read -r -d '' file; do
    COUNT=$((COUNT+1))

    rel="${file#./}"

    size=$(stat -c %s "$file")
    mtime=$(stat -c %Y "$file")

    key="${HASHCACHE[$rel]:-}"

    if [[ -n "$key" ]]; then
        IFS=$'\t' read -r cached_hash cached_size cached_mtime <<< "$key"

        if [[ "$cached_size" == "$size" && "$cached_mtime" == "$mtime" ]]; then
            hash="$cached_hash"
            HIT_COUNT=$((HIT_COUNT+1))
            if [[ "$DEBUG" -ge 1 ]]; then
                echo "[$COUNT/$TOTAL] Cache hit: $rel"
            fi
        else
            echo "[$COUNT/$TOTAL] Rehash (changed): $rel"
            hash=$(sha256sum "$file" | cut -d' ' -f1)
            REHASH_COUNT=$((REHASH_COUNT+1))
        fi
    else
        echo "[$COUNT/$TOTAL] New file: $rel"
        hash=$(sha256sum "$file" | cut -d' ' -f1)
        NEW_COUNT=$((NEW_COUNT+1))
    fi

    if (( PROGRESS_EVERY > 0 )) && (( COUNT % PROGRESS_EVERY == 0 )); then
        echo "[..] Progress: $COUNT/$TOTAL (hits=$HIT_COUNT rehash=$REHASH_COUNT new=$NEW_COUNT)"
    fi

    echo "$hash  ./$rel" >> "$OUT"
    printf "%s\t%s\t%s\t%s\n" "$hash" "$size" "$mtime" "$rel" >> "$NEW_CACHE"

done < <(find . -type f -print0)

END_EPOCH=$(date +%s)
ELAPSED=$((END_EPOCH-START_EPOCH))
echo "==> Index summary: total=$TOTAL hits=$HIT_COUNT rehash=$REHASH_COUNT new=$NEW_COUNT time=${ELAPSED}s"

mv "$NEW_CACHE" "$CACHE"

echo "==> Syncing files (rsync)..."
rsync -av --progress --inplace \
  --exclude ".index" \
  --exclude ".snapshots" \
  "$SRC/" "$DST/"

echo "==> Uploading hash index file..."
rsync -av "$OUT" "$DST/.index/"

echo "✔ Incremental sync completed"
