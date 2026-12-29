
find . -type d -name img -prune -o \
    -type f \( -name '*3600x2400.jpg' -o -name '*2400x3600.jpg' \) -print0 |
while IFS= read -r -d '' src; do
    folder=$(dirname "$src")
    name=$(basename "$src")

    case "$name" in
        *3600x2400.jpg)
            small="${name%3600x2400.jpg}900x600.jpg"
            ;;
        *2400x3600.jpg)
            small="${name%2400x3600.jpg}600x900.jpg"
            ;;
    esac

    mkdir -p "$folder/img"
    dst="$folder/img/$small"

    if [ ! -e "$dst" ]; then
        if sips -Z 900 -s formatOptions 92 "$src" --out "$dst" >/dev/null; then
            echo "Created: $dst"
        fi
    fi
done
