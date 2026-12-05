#!/bin/sh
# Checks the menu extra glyphs that the build renders from Resources/Icons/*.svg with svgconvert and joins into
# two-page TIFFs with Tools/tiffpages: every SVG is listed in MENU_ICONS of GNUmakefile and every listed name has
# an SVG, each rendered TIFF in obj/Icons has an 18x18 72 dpi page and a 36x36 144 dpi page and is in the built
# Menu.app, and neither GNUmakefile nor GNUmakefile.in calls an external image converter. Run after gmake, from
# any directory. Needs no image converter.
cd "$(dirname "$0")/.." || exit 2
fail=0
icons=Resources/Icons

# u16/u32 <file> <offset>: little-endian unsigned integer at <offset>; tiffpages writes "II" TIFFs.
u16() {
  set -- $(od -An -tu1 -j"$2" -N2 "$1")
  echo $(( $1 + $2 * 256 ))
}
u32() {
  set -- $(od -An -tu1 -j"$2" -N4 "$1")
  echo $(( $1 + $2 * 256 + $3 * 65536 + $4 * 16777216 ))
}
# pages <tiff>: prints "<width>x<height>@<x dpi>" for every page (IFD).
pages() {
  ifd=$(u32 "$1" 4)
  out=""
  while [ "$ifd" -ne 0 ]; do
    n=$(u16 "$1" "$ifd")
    w=0 h=0 dpi=0 i=0
    while [ "$i" -lt "$n" ]; do
      e=$(( ifd + 2 + i * 12 ))
      tag=$(u16 "$1" "$e")
      type=$(u16 "$1" $(( e + 2 )))
      case "$tag" in
        256|257)
          if [ "$type" -eq 3 ]; then v=$(u16 "$1" $(( e + 8 ))); else v=$(u32 "$1" $(( e + 8 ))); fi
          if [ "$tag" -eq 256 ]; then w=$v; else h=$v; fi
          ;;
        282)
          # RATIONAL is stored at an offset: numerator / denominator.
          off=$(u32 "$1" $(( e + 8 )))
          den=$(u32 "$1" $(( off + 4 )))
          [ "$den" -ne 0 ] && dpi=$(( $(u32 "$1" "$off") / den ))
          ;;
      esac
      i=$(( i + 1 ))
    done
    out="$out ${w}x${h}@$dpi"
    ifd=$(u32 "$1" $(( ifd + 2 + n * 12 )))
  done
  echo $out
}

# The names between "MENU_ICONS = \" and the next line without a trailing backslash.
listed=" $(sed -n '/^MENU_ICONS = /,/[^\\]$/p' GNUmakefile | sed '1d; s/[\\[:space:]]//g' | tr '\n' ' ') "
for svg in "$icons"/*.svg; do
  n=$(basename "$svg" .svg)
  case "$listed" in
    *" $n "*) ;;
    *) echo "UNLISTED $svg is not in MENU_ICONS of GNUmakefile"; fail=1 ;;
  esac
done
for n in $listed; do
  [ -f "$icons/$n.svg" ] || { echo "MISSING SVG $icons/$n.svg for MENU_ICONS entry $n"; fail=1; }
  tiff=obj/Icons/$n.tiff
  if [ ! -f "$tiff" ]; then
    echo "NOT RENDERED $tiff (run gmake)"
    fail=1
    continue
  fi
  if [ "$(od -An -c -N4 "$tiff" | tr -d ' ')" != 'II*\0' ]; then
    echo "NOT A LITTLE-ENDIAN TIFF $tiff"
    fail=1
    continue
  fi
  p=$(pages "$tiff")
  if [ "$p" != "18x18@72 36x36@144" ]; then
    echo "WRONG PAGES $tiff: $p, expected 18x18@72 36x36@144"
    fail=1
  fi
  [ -f "Menu.app/Resources/$n.tiff" ] || { echo "NOT IN APP $n.tiff (run gmake)"; fail=1; }
done
for mk in GNUmakefile GNUmakefile.in; do
  if grep -v '^[[:space:]]*#' "$mk" | grep -i -E 'magick|\bconvert\b|rsvg|inkscape' >/dev/null; then
    echo "$mk calls an image converter; the build renders with svgconvert only"
    fail=1
  fi
done
[ $fail -eq 0 ] && echo "icons OK"
exit $fail
