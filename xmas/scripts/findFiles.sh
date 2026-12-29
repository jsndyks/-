find 2026/img -type f \( -name '*900x600.jpg' \
    -o -name '*600x900.jpg' \) -print0 |
while IFS= read -r -d '' thumb; do

    case "$thumb" in
        *900x600.jpg)
            medium="${thumb%900x600.jpg}1200x800.jpg"
            ;;
        *600x900.jpg)
            medium="${thumb%600x900.jpg}800x1200.jpg"
            ;;
    esac

    [ -f "$medium" ] || echo "Missing: $medium"

done
