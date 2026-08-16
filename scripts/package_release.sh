#!/usr/bin/env bash
# Build an Analogue Pocket openFPGA install zip (Cores + Platforms + Assets JSON).
# Does NOT include packed *.rom files — those stay local / user-built.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CORE_DIR="$ROOT/dist/Cores/finn2k1.MCatAdv"
VERSION="$(python3 -c "import json; print(json.load(open('$CORE_DIR/core.json'))['core']['metadata']['version'])")"
DATE="$(python3 -c "import json; print(json.load(open('$CORE_DIR/core.json'))['core']['metadata']['date_release'].replace('-',''))")"
ZIP_NAME="finn2k1.MCatAdv_${VERSION}_${DATE}.zip"
OUT_DIR="$ROOT/releases"
STAGE="$(mktemp -d)"

cleanup() { rm -rf "$STAGE"; }
trap cleanup EXIT

mkdir -p "$OUT_DIR" \
  "$STAGE/Cores/finn2k1.MCatAdv" \
  "$STAGE/Platforms/_images" \
  "$STAGE/Assets/mcatadv/finn2k1.MCatAdv"

cp -f "$CORE_DIR"/* "$STAGE/Cores/finn2k1.MCatAdv/"
cp -f "$ROOT/dist/Platforms/mcatadv.json" "$STAGE/Platforms/"
if [[ -f "$ROOT/dist/Platforms/_images/mcatadv.bin" ]]; then
  cp -f "$ROOT/dist/Platforms/_images/mcatadv.bin" "$STAGE/Platforms/_images/"
fi
cp -f "$ROOT/dist/Assets/mcatadv/finn2k1.MCatAdv/"*.json \
  "$STAGE/Assets/mcatadv/finn2k1.MCatAdv/"
find "$STAGE" -name '.DS_Store' -delete

(cd "$STAGE" && zip -r -X "$OUT_DIR/$ZIP_NAME" Cores Platforms Assets)
echo "Wrote $OUT_DIR/$ZIP_NAME"
unzip -l "$OUT_DIR/$ZIP_NAME"
