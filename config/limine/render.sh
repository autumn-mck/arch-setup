#!/usr/bin/env bash
# ./render.sh [margin] [seed] -> renders/textmode.png, renders/textmode-preview.png
set -euo pipefail
cd "$(dirname "$0")"
m=${1:-}; seed=${2:-}
page="themes/textmode.html"
mkdir -p renders
profile=$(mktemp -d)
trap 'rm -rf "$profile"' EXIT
q="x=1${m:+&m=$m}${seed:+&seed=$seed}"
shot() {
  rm -f "$1"
  helium-browser --headless=new --disable-gpu --hide-scrollbars --no-first-run \
    --user-data-dir="$profile" --force-device-scale-factor=1 --window-size=2880,1920 \
    --screenshot="$PWD/$1" "file://$PWD/$page?$2" 2>/dev/null
  [[ -s $1 ]] || { echo "the browser wrote no screenshot for $1" >&2; exit 1; }
}
shot "renders/textmode.png" "$q"
shot "renders/textmode-preview.png" "$q&preview"
echo "wrote renders/textmode.png and renders/textmode-preview.png${m:+ margin=$m}${seed:+ seed=$seed}"
