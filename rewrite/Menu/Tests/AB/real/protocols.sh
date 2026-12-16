#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Which source of Menu serves each real program (rewrite/Menu/PLAN.md,
# R0.6): every program below that is installed is started twice in a
# private session of its own, once with the toolkit module environment and
# once without, its window is brought forward, and the inspector says which
# source gave each menu of the bar ("gnustep", "toolkitModule", "dbusmenu",
# "gtkMenus", or "menu" for Menu's own) and when the menus came.  The whole
# measurement runs twice and the table says whether the two runs agree.
#
#   sh real/protocols.sh [BINARY [OUT.md]]
#
# BINARY: the Menu to measure (default the installed one); its inspector
# must name sources (the old Menu does since R0.6).  OUT.md: where the table
# goes (default rewrite/Menu/PROTOCOLS.md).  PROTO_RUNS (default 2) and
# PROTO_PROGRAMS (default all below) narrow it down.  Not a scene of
# `ab.sh run --real`: it compares nothing, it measures.
#
# QUIRKS: Q100 (one source per window), Q138, Q140 (Chromium's D-Bus menus),
# Q187 (gedit and org.gtk.Menus), Q191, Q210 (the Qt module), section 6
# (org.gtk.Menus).

# name|class|title|toolkit
proto_table='gimp|gimp|GNU Image|GTK 3
gedit|gedit||GTK 3
featherpad|featherpad||Qt 6
qterminal|qterminal||Qt 6
chromium|Chromium||Chromium (menus over D-Bus)
xterm|xterm||Xt (Athena)
Terminal|Terminal||GNUstep
TextEdit|TextEdit||GNUstep
Workspace|Workspace||GNUstep (the desktop window)'

proto_field() {
  echo "$proto_table" | awk -F'|' -v n="$1" -v f="$2" '$1 == n { print $f }'
}

# ---- One measurement (the driver below runs this file once per program,
# environment and run, with AB_N, AB_RESULT and PROTO_PROGRAM set) ----

if [ -n "${PROTO_PROGRAM:-}" ]; then
  . "$(dirname "$0")/../lib.sh"
  found_desktop() {
    DESKTOP=
    for w in $(xdotool search --onlyvisible --class '^Workspace$' 2> /dev/null); do
      if xprop -id "$w" _NET_WM_WINDOW_TYPE 2> /dev/null | grep -q _NET_WM_WINDOW_TYPE_DESKTOP; then
        DESKTOP=$w
      fi
    done
    [ -n "$DESKTOP" ]
  }
  name=$PROTO_PROGRAM
  class=$(proto_field "$name" 2)
  title=$(proto_field "$name" 3)
  result=$AB_RESULT/result
  : > "$result"
  if [ -z "$(program_path "$name")" ]; then
    echo "missing=yes" >> "$result"
    exit 0
  fi
  start=$("$inspect" now)
  case "$name" in
    chromium) chromium_program ;;
    xterm) program xterm -geometry 40x10+300+500 ;;
    *) program "$name" ;;
  esac
  if [ "$name" = Workspace ]; then
    # The Workspace opens no normal window, only the desktop (and its dock):
    # the desktop window is the one whose menus count.
    wait_for 60 found_desktop
    win=$DESKTOP
  else
    wait_window "$class" "$title" 120
    win=$WINDOW
  fi
  if [ -z "$win" ]; then
    echo "shows=no window" >> "$result"
    exit 0
  fi
  # The program's own menus, or Menu's added menu once that has stayed for
  # 6 s (Menu stops waiting for menus after about 2.5 s); the window is
  # brought forward again every 2 s while the bar is not for it.
  added_since=
  i=0
  while [ "$i" -lt 100 ]; do
    if [ $((i % 10)) -eq 0 ] && ! bar_window_is "$win"; then
      activate_window "$win"
    fi
    if shows_for windowMenus "$win" || shows_for applicationMenus "$win"; then
      break
    fi
    if shows_for addedMenu "$win"; then
      [ -n "$added_since" ] || added_since=$i
      if [ $((i - added_since)) -ge 30 ]; then
        break
      fi
    else
      added_since=
    fi
    sleep 0.2
    i=$((i + 1))
  done
  settle
  shows=$(shows_now)
  w=$(printf '%d' "$win")
  # The inspector's clock: when Menu first saw the window in front, and when
  # it first showed what it shows now for it.
  "$inspect" lines > "$AB_RESULT/events.txt" 2> /dev/null
  focus_t=$(awk -v w="$w" '$2 == "focus" && $0 ~ (" window=" w "( |$)") { print $1; exit }' "$AB_RESULT/events.txt")
  menu_t=$(awk -v w="$w" -v s="$shows" '$2 == "state" && $0 ~ (" shows=" s "( |$)") \
    && $0 ~ (" window=" w "( |$)") { print $1; exit }' "$AB_RESULT/events.txt")
  "$inspect" sources > "$AB_RESULT/sources.txt" 2> /dev/null
  sources=$(sed 1d "$AB_RESULT/sources.txt" | cut -f2 | awk '$0 != "menu" && !seen[$0]++' | paste -sd+ -)
  menus=$(sed 1d "$AB_RESULT/sources.txt" | awk -F'\t' '{ printf "%s%s (%s)", sep, $1, $2; sep = ", " }')
  {
    echo "shows=$shows"
    echo "sources=${sources:-none}"
    echo "menus=$menus"
    if [ -n "$focus_t" ] && [ -n "$menu_t" ]; then
      awk -v a="$focus_t" -v b="$menu_t" 'BEGIN { printf "focus_ms=%d\n", b - a }'
    fi
    if [ -n "$menu_t" ]; then
      awk -v a="$start" -v b="$menu_t" 'BEGIN { printf "start_ms=%d\n", b - a }'
    fi
  } >> "$result"
  exit 0
fi

# ---- The driver ----

here=$(cd "$(dirname "$0")/.." && pwd)
binary=${1:-/System/Library/CoreServices/Applications/Menu.app/Menu}
out=${2:-$here/../../PROTOCOLS.md}
display=${AB_DISPLAY:-243}
runs=${PROTO_RUNS:-2}
programs=${PROTO_PROGRAMS:-$(echo "$proto_table" | cut -d'|' -f1)}
export AB_ROOT=${AB_ROOT:-/tmp/ab-session}
if [ -e "/tmp/.X11-unix/X$display" ]; then
  echo "protocols.sh: display :$display is in use" >&2
  exit 2
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/ab-protocols.XXXXXX")

# measure RUN NAME ENV: one session, one measurement.
measure() {
  r=$work/$1/$2-$3
  mkdir -p "$r"
  rm -rf "${AB_ROOT:?}/$display"
  if ! MENU_BINARY=$binary sh "$here/session.sh" start "$display" > "$r/session.log" 2>&1; then
    echo "shows=no session" > "$r/result"
  else
    no_modules=0
    [ "$3" = plain ] && no_modules=1
    AB_N=$display AB_RESULT=$r AB_MENU_BINARY=$binary PROTO_PROGRAM=$2 \
      AB_NO_TOOLKIT_MODULES=$no_modules timeout 240 sh "$0" > "$r/scenario.log" 2>&1
  fi
  sh "$here/session.sh" stop "$display" >> "$r/session.log" 2>&1
}

# value RUN NAME ENV KEY
value() {
  sed -n "s/^$4=//p" "$work/$1/$2-$3/result" 2> /dev/null | sed -n 1p
}

run=1
while [ "$run" -le "$runs" ]; do
  for p in $programs; do
    for e in modules plain; do
      measure "$run" "$p" "$e"
      echo "run $run $p $e: $(value "$run" "$p" "$e" shows), $(value "$run" "$p" "$e" sources)," \
        "$(value "$run" "$p" "$e" focus_ms) ms"
    done
  done
  run=$((run + 1))
done

# across KEY NAME ENV: the value of every run, "a / b" (one value when all
# runs agree).
across() {
  vals=
  r=1
  while [ "$r" -le "$runs" ]; do
    v=$(value "$r" "$2" "$3" "$1")
    vals="$vals${vals:+ / }${v:--}"
    r=$((r + 1))
  done
  echo "$vals" | awk -F' / ' '{ for (i = 2; i <= NF; i++) if ($i != $1) { print; exit } print $1 }'
}

disagree=0
{
  echo "# Which source of the old Menu serves each real program (R0.6)"
  echo
  echo "Measured by \`rewrite/Menu/Tests/AB/real/protocols.sh\` with the Menu at"
  echo "\`$binary\`, $runs runs, on $(date -u +%Y-%m-%d). Every program was started"
  echo "in a private session of its own (dummy X server, window manager, D-Bus,"
  echo "one Menu), once with the toolkit module environment of a desktop session"
  echo "(\`GTK_MODULES=gtk-appmenu-do\`, \`QT_QPA_PLATFORMTHEME=gad\` and the"
  echo "paths) and once without, and its window was brought forward."
  echo
  echo "- Source: what the inspector names for the program's menus on the bar:"
  echo "  \`gnustep\` (a GNUstep program over Distributed Objects, through"
  echo "  GershwinBehaviors), \`toolkitModule\` (a GTK or Qt program through the"
  echo "  toolkit modules: the same importer, a menu marked complete),"
  echo "  \`dbusmenu\` (com.canonical.dbusmenu), \`gtkMenus\` (org.gtk.Menus);"
  echo "  \`none\` when only Menu's own menus are shown (its added application"
  echo "  menu)."
  echo "- Bar: the state of the bar for the window at the end."
  echo "- Focus to menu: from the inspector's first focus event for the window to"
  echo "  the first state event showing what the bar ends with (Menu's own clock)."
  echo "  Start to menu: from the program's start to the same event."
  echo "- org.gtk.Menus only: whether org.gtk.Menus served this program in a run"
  echo "  where the toolkit modules did not serve it."
  echo "- Values of the runs are separated by \` / \` where they differ."
  echo
  echo "| Program | Toolkit | Environment | Source | Bar | Focus to menu (ms) | Start to menu (ms) | org.gtk.Menus only |"
  echo "|---------|---------|-------------|--------|-----|--------------------|--------------------|--------------------|"
  for p in $programs; do
    toolkit=$(proto_field "$p" 4)
    if [ "$(value 1 "$p" modules missing)" = yes ]; then
      echo "| $p | $toolkit | - | not installed | - | - | - | - |"
      continue
    fi
    mod_src=$(across sources "$p" modules)
    for e in modules plain; do
      src=$(across sources "$p" "$e")
      shows=$(across shows "$p" "$e")
      case "$src$shows" in
        */*) disagree=$((disagree + 1)) ;;
      esac
      gtk_only=no
      case "$src" in
        *gtkMenus*)
          case "$mod_src" in
            *toolkitModule*) ;;
            *) gtk_only=yes ;;
          esac
          if [ "$e" = modules ]; then
            gtk_only=yes
          fi
          ;;
      esac
      label="toolkit modules"
      [ "$e" = plain ] && label="without"
      echo "| $p | $toolkit | $label | $src | $shows | $(across focus_ms "$p" "$e") |" \
        "$(across start_ms "$p" "$e") | $gtk_only |"
    done
  done
  echo
  echo "## The menus each run showed (run 1)"
  echo
  echo "Top-level menus after the system menu, each with its source."
  echo
  for p in $programs; do
    [ "$(value 1 "$p" modules missing)" = yes ] && continue
    for e in modules plain; do
      label="toolkit modules"
      [ "$e" = plain ] && label="without"
      echo "- $p, $label: $(value 1 "$p" "$e" menus)"
    done
  done
  echo
  echo "## Findings"
  echo
  gtk_rows=$(for p in $programs; do for e in modules plain; do
      case "$(across sources "$p" "$e")" in *gtkMenus*) echo "$p ($e)" ;; esac
    done; done | paste -sd, - | sed 's/,/, /g')
  if [ -z "$gtk_rows" ]; then
    echo "- org.gtk.Menus served no program in any run, with or without the"
    echo "  toolkit modules."
  else
    echo "- org.gtk.Menus served: $gtk_rows."
  fi
  if [ "$disagree" -eq 0 ]; then
    echo "- The $runs runs agree on the source and the bar state of every row."
  else
    echo "- $disagree rows differ between the runs in source or bar state (see the"
    echo "  values separated by \` / \`)."
  fi
} > "$out"

echo "protocols.sh: wrote $out ($disagree rows disagree between runs)"
if [ "${AB_KEEP:-0}" = 1 ]; then
  echo "protocols.sh: results kept in $work"
else
  rm -rf "${work:?}"
fi
[ "$disagree" -eq 0 ]
