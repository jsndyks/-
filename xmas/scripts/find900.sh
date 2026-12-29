find . -type d -name .git -prune -o \
    -type f -name '*.md' ! -name '*.26.md' \
    -exec grep -nHE 'src="[^"]*(900x600|600x900)\.jpg"' {} + |
    grep -vE 'src="([^"]*/)?img/'
