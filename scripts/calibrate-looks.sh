#!/bin/bash
# Fits the built-in camera looks to what the cameras really produce, from sample RAWs.
#
#   scripts/calibrate-looks.sh sony            everything: download, validate, fit, report
#   scripts/calibrate-looks.sh fujifilm fit    one step (fetch, validate, fit or report)
#
# Needs uv and exiftool (brew install uv exiftool). Downloads about 1 GB of sample RAWs per
# brand into ~/Library/Caches/LightEditor-looks (LOOKS_CACHE changes that). Results go to
# build/looks/<camera>/. See docs/LOOK-CALIBRATION.md.
set -euo pipefail
cd "$(dirname "$0")/.."

for tool in uv exiftool; do
    command -v "$tool" >/dev/null || { echo "$tool is missing: brew install $tool" >&2; exit 1; }
done
python=build/looks/venv/bin/python
if [ ! -x "$python" ]; then
    uv venv --quiet --python 3.12 build/looks/venv
    uv pip install --quiet --python "$python" numpy==2.5.5 pillow==13.0.0 rawpy==0.28.0
fi
exec "$python" scripts/looks/calibrate.py "${1:?which camera? see scripts/looks/cameras}" "${2:-all}"
