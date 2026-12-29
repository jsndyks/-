#!/bin/bash

set -e

archive="markdown-$(date +%y%m%d-%H%M%S).zip"
files=()

# Find Markdown files containing topTitle
# Exclude existing .26.md backups and .git folders

while IFS= read -r -d '' file; do
    if grep -Fq 'class="topTitle"' "$file"; then
        files+=("$file")
    fi
done < <(find . -type d -name .git -prune -o \
    -type f -name '*.md' ! -name '*.26.md' -print0)

# Check that matching files were found

if [ ${#files[@]} -eq 0 ]; then
    echo "No Markdown files requiring conversion found."
    exit 0
fi

# Check for existing backup files

for file in "${files[@]}"; do
    backup="${file%.md}.26.md"

    if [ -e "$backup" ] || [ -L "$backup" ]; then
        echo "Backup already exists: $backup"
        echo "Aborting without renaming anything."
        exit 1
    fi
done

# Check that the ZIP does not already exist

if [ -e "$archive" ] || [ -L "$archive" ]; then
    echo "Archive already exists: $archive"
    exit 1
fi

# List files and request confirmation

echo "Found ${#files[@]} Markdown files:"
echo
printf '%s\n' "${files[@]}"
echo

read -r -p "Create ZIP and rename originals? [y/N] " answer

case "$answer" in
    y|Y) ;;
    *) exit 0 ;;
esac

# Create and verify ZIP with original filenames

zip -q "$archive" "${files[@]}"
unzip -tq "$archive"

# Rename original files after successful ZIP verification

for file in "${files[@]}"; do
    mv -n "$file" "${file%.md}.26.md"
    echo "Renamed: $file"
done

echo
echo "Created: $archive"
echo "Files included: ${#files[@]}"
