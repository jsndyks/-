Portrait calibration v1.0
=========================

Run on your Mac. No image files are created or modified.

1. In Terminal, cd to the top-level Xmas website folder containing
   the alma, nell, brook, fred and 20YY subfolders.

2. Unzip this package into that folder, then check whether Swift
   is installed:
      swift --version
   If necessary, install Apple's Command Line Tools:
      xcode-select --install

3. Verify the grid links:
      swift portrait-calibration.swift --dry-run

4. Try a single year first:
      swift portrait-calibration.swift --person alma --year 2026
   This creates portrait-alignment-alma-2026.json.

5. If the initial results look reasonable, run all person pages:
      swift portrait-calibration.swift 2>&1 | tee portrait-calibration.log
   This creates portrait-alignment.json.

The script reads active <a href="../20YY/NAMEYY-3600x2400.jpg">
links from each person's index.md. It follows the actual file references,
including historical names, and sorts by year. Comments are ignored.

The original JPEG is decoded and split into 12 in-memory crops.
The script looks for evenly spaced white vertical gutters to determine
the portrait area. If it cannot find these, it assumes four square
portraits across and three down, with a title strip to the right.
Months are assumed to run left to right, top to bottom (January first).

Apple Vision detects the eyes in each crop. The JSON records crop
coordinates and eye positions, distance and angle in pixels, with
top-left origin. It also records any detection failures. No face
identification is performed and no images are transmitted or saved.

Upload the JSON (and optionally the log) to ChatGPT so it can be used
to build the next lightbox version. Unaligned portraits will retain
their original framing. Gutter detection and eye alignment should be
checked on the first sample before relying on all results.

A fresh run writes the same JSON filename atomically. An existing output
JSON of that name will be replaced; the photographs always remain intact.
