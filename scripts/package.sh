#!/usr/bin/env bash
# Lints the channel with the BrighterScript compiler, then zips it for the Roku dev installer.
set -euo pipefail
cd "$(dirname "$0")/.."
npx bsc --project bsconfig.json --noEmit
VERSION=$(grep -E '^(major|minor)_version' manifest | cut -d= -f2 | paste -sd. -)
OUT="${1:-out}"
mkdir -p "$OUT"
ZIP="$OUT/bookorbit-roku-$VERSION.zip"
rm -f "$ZIP"
python3 - "$ZIP" <<'PY'
import os, sys, zipfile
zip_path = sys.argv[1]
with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as z:
    z.write("manifest", "manifest")
    for top in ("source", "components", "images"):
        for root, _, files in os.walk(top):
            for name in sorted(files):
                if name == ".DS_Store":
                    continue
                path = os.path.join(root, name)
                z.write(path, path.replace(os.sep, "/"))
PY
echo "Built $ZIP"
