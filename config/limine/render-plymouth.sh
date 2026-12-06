#!/usr/bin/env bash
# Render the plymouth frames and the kernel image picture from the wallpaper page.
# Needs helium-browser and imagemagick. Frame 0 matches the wallpaper.
set -euo pipefail
cd "$(dirname "$0")"
frames=48       # ~4 MB of memory each
swing=14        # degrees the sun travels
# name:X,Y,W,H in art pixels
parts=("planet:820,454,620,392" "moon-a:237,282,96,96" "moon-b:175,720,30,30")
cols=8          # frames per sheet row

out="../plymouth/textmode"
script="$out/textmode.script"
page="file://$PWD/themes/textmode.html"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/new"

# 1-bit pngs
png=(-strip -define png:bit-depth=1 -define png:color-type=3)

# shot <file> <width> <height> <query>
shot() {
  helium-browser --headless=new --disable-gpu --hide-scrollbars --no-first-run \
    --user-data-dir="$work/profile" --force-device-scale-factor=1 --window-size="$2,$3" \
    --screenshot="$1" "$page?$4" 2>/dev/null
  [[ -s $1 ]] || { echo "the browser wrote no screenshot for ?$4" >&2; exit 1; }
}

shot "$work/background.png" 2880 1920 "bare"
magick "$work/background.png" "${png[@]}" "$work/new/background.png"

# 1-bit BMP for the kernel image. ImageMagick only writes those in black and white,
# so patch the real colours into the palette
magick "$work/background.png" -threshold 50% -type Bilevel "BMP3:$work/handoff.bmp"
[[ $(od -An -tu4 -j10 -N4 "$work/handoff.bmp" | tr -d ' ') == 62 ]] || { echo "unexpected BMP layout" >&2; exit 1; }
printf '\x26\x19\x18\x00\xf6\xa0\xc6\x00' | dd of="$work/handoff.bmp" bs=1 seek=54 conv=notrunc status=none

# all frames in one screenshot
rows=$(((frames + cols - 1) / cols))
query="" width=0 height=0
for part in "${parts[@]}"; do
  IFS=, read -r _ _ w h <<<"${part#*:}"
  query+="${query:+;}${part#*:}"
  ((cols * w > width)) && width=$((cols * w))
  height=$((height + rows * h))
done
shot "$work/sheet.png" "$width" "$height" "sheet=$frames&swing=$swing&cols=$cols&parts=$query"

# cut the sheet up at 2x, a job per row
y=0 lines=() n=0 jobs=()
for part in "${parts[@]}"; do
  name=${part%%:*}
  IFS=, read -r px py w h <<<"${part#*:}"
  for ((r = 0; r < rows; r++)); do
    magick "$work/sheet.png" -crop "$((cols * w))x${h}+0+$((y + r * h))" +repage -crop "${w}x${h}" +repage \
      -scale 200% "${png[@]}" -scene "$((r * cols))" "$work/new/$name-%d.png" &
    jobs+=($!)
  done
  y=$((y + rows * h))
  lines+=("part[$n].name = \"$name\"; part[$n].x = $((2 * px)); part[$n].y = $((2 * py));")
  n=$((n + 1))
done
lines+=("PARTS = $n;")
for job in "${jobs[@]}"; do wait "$job"; done
for part in "${parts[@]}"; do   # pad the last row
  for ((i = frames; i < rows * cols; i++)); do rm "$work/new/${part%%:*}-$i.png"; done
done

# swap in once everything has rendered
count=$(find "$work/new" -name '*.png' | wc -l)
((count == frames * n + 1)) || { echo "expected $((frames * n + 1)) images, made $count" >&2; exit 1; }
rm -f "$out"/*.png
mv "$work/new"/*.png "$out/"
mv "$work/handoff.bmp" renders/handoff.bmp

# update the theme script
block=$(printf '%s\n' "${lines[@]}")
awk -v frames="$frames" -v block="$block" '
  /^FRAMES = / { sub(/^FRAMES = [0-9]+;/, "FRAMES = " frames ";") }
  /^# parts:end/ { skip = 0 }
  !skip { print }
  /^# parts:begin/ { print block; skip = 1 }
' "$script" > "$work/script" && cat "$work/script" > "$script"

echo "wrote $count images to $out ($(du -sh "$out" | cut -f1))"
