#!/bin/bash

set -e
set -o pipefail

manifest="thumbnail-map-$(date +%y%m%d-%H%M%S).tsv"

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT

printf 'Original\tThumbnail\n' > "$manifest"

while IFS= read -r -d '' src; do

    folder=$(dirname "$src")
    name=$(basename "$src")
    stem="${name%.*}"

    tmp="$tmpdir/thumbnail.jpg"

    # Resize, preserving aspect ratio
    if ! sips -Z 900 -s format jpeg -s formatOptions 92 \
        "$src" --out "$tmp" >/dev/null; then
        echo "Failed: $src"
        continue
    fi

    # Determine actual output dimensions
    size=$(sips -g pixelWidth -g pixelHeight "$tmp" |
        awk '/pixelWidth:/ {w=$2}
             /pixelHeight:/ {h=$2}
             END {print w "x" h}')

    # Create destination folder
    mkdir -p "$folder/img"

    dst="$folder/img/$stem.$size.jpg"

    # Do not overwrite existing thumbnails
    if [ ! -e "$dst" ]; then
        mv "$tmp" "$dst"
        echo "Created: $dst"
    else
        echo "Already exists: $dst"
    fi

    printf '%s\t%s\n' "$src" "$dst" >> "$manifest"

done < <(
    find . -type d \( -name img -o -name .git \) -prune -o \
        -type f \( -iname '*.jpg' -o -iname '*.jpeg' \) \
        ! -iname '*3600x2400.*' \
        ! -iname '*2400x3600.*' \
        ! -iname '*900x600.*' \
        ! -iname '*600x900.*' \
        -print0
)

echo
echo "Finished."
echo "Thumbnail mapping saved to: $manifest"

