#!/bin/bash

set -e
set -o pipefail

tmpdir=$(mktemp -d "${TMPDIR:-/tmp}/lightbox.XXXXXX")
trap 'rm -rf "$tmpdir"' EXIT

while IFS= read -r -d '' thumb; do

    folder=$(dirname "$thumb")
    name=$(basename "$thumb")

    # Only process thumbnails inside img folders
    [ "$(basename "$folder")" = "img" ] || continue

    parent=$(dirname "$folder")

    # Determine orientation and target dimensions
    case "$name" in
        *900x600.jpg)
            prefix="${name%900x600.jpg}"
            large="3600x2400"
            medium="1200x800"
            ;;
        *600x900.jpg)
            prefix="${name%600x900.jpg}"
            large="2400x3600"
            medium="800x1200"
            ;;
        *)
            continue
            ;;
    esac

    stem="${prefix%[.-]}"
    dst="$folder/${prefix}${medium}.jpg"

    # Skip existing lightbox images
    if [ -e "$dst" ]; then
        echo "Already exists: $dst"
        continue
    fi

    # Find the original photograph
    original=""

    for candidate in \
        "$parent/${prefix}${large}.jpg" \
        "$parent/${prefix}${large}.JPG" \
        "$parent/${stem}.jpg" \
        "$parent/${stem}.JPG" \
        "$parent/${stem}.jpeg" \
        "$parent/${stem}.JPEG"
    do
        if [ -f "$candidate" ]; then
            original="$candidate"
            break
        fi
    done

    if [ -z "$original" ]; then
        echo "Original not found: $thumb"
        continue
    fi

    tmp="$tmpdir/lightbox.jpg"
    rm -f "$tmp"

    # Extract exact target dimensions
    width="${medium%x*}"
    height="${medium#*x}"

    # Resize directly from the original photograph
    # sips -z requires height first, then width
    if ! sips -z "$height" "$width" \
        -s format jpeg \
        -s formatOptions 92 \
        "$original" --out "$tmp" >/dev/null; then

        echo "Failed: $original"
        continue
    fi

    # Verify output dimensions
    size=$(sips -g pixelWidth -g pixelHeight "$tmp" |
        awk '/pixelWidth:/ {w=$2}
             /pixelHeight:/ {h=$2}
             END {print w "x" h}')

    if [ "$size" = "$medium" ]; then
        mv -n "$tmp" "$dst"
        echo "Created: $dst"
    else
        echo "Unexpected dimensions ($size): $original"
    fi

done < <(
    find . -type d -name .git -prune -o \
        -type f \( -name '*900x600.jpg' \
        -o -name '*600x900.jpg' \) -print0
)

echo
echo "Finished creating lightbox images."
