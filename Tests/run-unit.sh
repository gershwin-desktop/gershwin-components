#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# CI entry point for the unit suites of every component: builds each suite
# and runs its tools, then prints a summary and exits non-zero when anything
# failed.  A suite with a makefile of its own is built with GNU make and
# each obj/t_* tool is run; one with only a TestInfo file runs through
# gnustep-tests, which writes its makefile (and would overwrite one in git,
# such as Menu's).
#
#   sh Tests/run-unit.sh [SUITE_DIR...]
#
# Environment:
#   UNIT_KEEP      directory for the logs (default: a fresh temp dir)
#   UNIT_DISPLAY   display number for the private X server, 200 or higher
#                  (default: the first free one from 200 up)
#   UNIT_JOBS      parallel make jobs per suite (default 1: tools of one suite share object directories, which parallel builds race to create)
#   UNIT_REQUIRE_X 1 = a missing X server is a failure; otherwise the tools
#                  that need one are reported as skipped
#
# The tools that open windows or look up fonts get a private X server: Xvfb
# when it is installed, else the dummy Xorg of Display/Tests/live-multihead.sh.
# It never uses an inherited DISPLAY and never touches a display below 200;
# the server it starts is stopped on exit, nothing else is killed.  The tools
# run with a private HOME and GNUSTEP_HOME so no setting lands in a real home
# directory, and with the fonts and font configuration of a Gershwin session.

root=$(cd "$(dirname "$0")/.." && pwd)
harness=$root/Display/Tests/live-multihead.sh
unset DISPLAY

# The suites, relative to the top of the tree.  "x" marks those with tools
# that need an X server, "build=DIR" a component to build first because the
# tests run what it makes, "os=NAME" the only system (uname -s) to run on,
# "check" a suite in plain C whose "make check" builds and runs it.  Left out: live tests, which need a real daemon,
# hardware or a uitest slot, and the multi-monitor suites that
# Tests/run-multihead.sh runs on its 16-output server.
SUITES="
AddressBook/Tests/Model
AppGarden/Tests/Unit x
AppGarden/Windows/Tests/Unit
AppImageUpdate/Tests build=AppImageUpdate/Helper
Assistants/AssistantFramework/Tests/Unit x
Assistants/BackupAssistant/Tests/Unit
Assistants/CreateLiveMediaAssistant/Tests/Unit
Assistants/InstallDevuanRuntime/Tests/Unit
Assistants/SetupAssistant/Tests/Unit
Bluetooth/Tests
Books/Tests/Archive
Books/Tests/Comics x
Books/Tests/Bookshelf x
Books/Tests/OPDS
Books/Tests/PageNumbers
Books/Tests/Selection x
BootEnvironments/Tests
Bottler/Tests/Engine
Bottler/Tests/List x
Bottler/Tests/Menus
Bottler/Tests/TaskWindows x
Bottler/Tests/Unit
Build/Tests x
Color/Tests/Unit x
Console/Tests/Unit
CrashReporter/Tests
DirectoryServices/Tests
DirectoryServices/nss_gershwin check
Display/Tests/Unit
Energy/Tests
GlobalShortcuts/Tests
Help/Tests/Core
Help/Tests/GSDoc
Help/Tests/Man
Help/Tests/Markdown
Help/Tests/Navigation
Help/Tests/RenderFonts x
Help/Tests/Text
ItemFlow/Tests
Keyboard/Tests/Unit
Keychain/Tests/Model
Libraries/CatalogTaskUI/Tests x
Libraries/MIDINetworkBackend/Tests
Libraries/PaneTabs/Tests x
Libraries/StatusBar/Tests x build=Libraries/StatusBar
LoginWindow/Tests
MIDI/Tests
Mail/Tests/Unit x
MarkdownTextConverter/Tests x
Menu/Tests/Unit x build=Menu
Menu/ToolkitModules/tests/Unit
MenuPrefPane/Tests/Unit
Mouse/Tests
Network/Tests
NetworkBrowser/Tests/Unit
Phone/Tests/Unit
PictureLibrary/Tests
Player/Tests/Unit x
Preview/Tests x
Printers/Tests
Processes/Tests/Unit
Profiler/Tests/Unit
RemoteDesktop/Tests/Unit x
Rewind/Tests/Unit x build=Rewind
Scanner/Tests/Core x
Screenshot/Tests/Unit
SettingsApply/Tests
Sharing/Tests build=Sharing
SoftwareUpdate/Tests/Models
SoftwareUpdate/Tests/Window x
Sound/Tests/Unit
SoundLibrary/Tests x
StartupDisk/Tests
Stickies/Tests/Unit x
Storage/Tests/Unit
Storage/Tests/Window x
SudoAskPass/Tests
SystemProfiler/Tests/Unit
Todo/Tests/Model
UIBridge/Server/Tests/Unit
Whisper/Tests/Unit
Windows/Tests
Xephyr/Tests/Unit x
appwrap/Tests/Unit x
gershwin-session/Tests
make_appimage/Tests/Unit
make_services/Tests
minibus/Tests build=minibus os=Linux
networkmidid/Tests/Unit
"

# Tools left out here: run by run-multihead.sh with its DUMMY outputs.
# Live tools drive a real daemon or a second monitor; they are not unit tests.
SKIP_TOOLS="t_PrimaryMonitorLive t_JackSupportLive t_JackSupervisorLive"

# Tools that call a program; skipped, with the reason, where it is missing.
#   t_TextRecognizer: tesseract does the text recognition
#   t_NotificationBus: runs a dbus-daemon of its own
#   t_ImageWriter:    poppler's pdfinfo, pdfimages and pdftoppm read the PDFs
#   t_AppImageReader: mksquashfs makes the sample AppImage
#   t_Updater:        python3 serves the updates
#   t_Signature:      gpg signs and verifies
NEEDS="t_TextRecognizer:tesseract t_NotificationBus:dbus-daemon t_ImageWriter:pdfinfo t_ImageWriter:pdfimages t_ImageWriter:pdftoppm t_AppImageReader:mksquashfs t_Updater:python3 t_Signature:gpg"

# The program a tool needs and the system lacks, or nothing.
missing_program() {
  for need in $NEEDS; do
    [ "${need%%:*}" = "$1" ] || continue
    command -v "${need#*:}" >/dev/null 2>&1 || { echo "${need#*:}"; return; }
  done
}

passes=0
fails=0
skips=0
failed=""
xpid=""
xnum=""

ok() { passes=$((passes + 1)); echo "PASS: $1"; }
bad() { fails=$((fails + 1)); failed="$failed
  $1"; echo "FAIL: $1"; }
skip() { skips=$((skips + 1)); echo "SKIP: $1"; }

[ -r "${GNUSTEP_MAKEFILES:-/System/Library/Makefiles}/GNUstep.sh" ] || {
  echo "FATAL: GNUstep.sh not found; install the Gershwin stack first" >&2
  exit 1
}
. "${GNUSTEP_MAKEFILES:-/System/Library/Makefiles}/GNUstep.sh"
set -u

if command -v gmake >/dev/null 2>&1; then
  gnumake=gmake
elif make --version 2>/dev/null | grep -q 'GNU Make'; then
  gnumake=make
else
  echo "FATAL: GNU make not found" >&2
  exit 1
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/unit.XXXXXX") || exit 1
logs=${UNIT_KEEP:-$work/logs}
mkdir -p "$logs" "$work/home"
HOME=$work/home
export HOME

# GNUstep takes the home directory from the password database, not from
# HOME, so without GNUSTEP_HOME the tools would write the defaults of the
# user running the tests.
GNUSTEP_HOME=$work/home
export GNUSTEP_HOME

# The fonts of a Gershwin session: Gershwin.sh points fontconfig at the
# desktop's own configuration, which finds Inter and the other fonts in
# /System/Library/Fonts and maps the generic families to them.
fontconf=${GNUSTEP_SYSTEM_LIBRARY:-/System/Library}/Preferences/fonts.conf
if [ -r "$fontconf" ]; then
  FONTCONFIG_PATH=$(dirname "$fontconf")
  FONTCONFIG_FILE=$fontconf
  export FONTCONFIG_PATH FONTCONFIG_FILE
else
  echo "fonts: $fontconf is missing, so the GUI tools lay out text in other fonts than Gershwin's"
fi

stop_x() {
  if [ -n "$xpid" ]; then
    kill "$xpid" 2>/dev/null
    wait "$xpid" 2>/dev/null
    xpid=""
  elif [ -n "$xnum" ]; then
    sh "$harness" stop "$xnum" >/dev/null 2>&1
  fi
  xnum=""
}

cleanup() {
  stop_x
  rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

display_in_use() {
  [ -e "/tmp/.X11-unix/X$1" ] || [ -e "/tmp/.X$1-lock" ] && return 0
  grep -q "@/tmp/.X11-unix/X$1\$" /proc/net/unix 2>/dev/null
}

pick_display() {
  if [ -n "${UNIT_DISPLAY:-}" ]; then
    echo "$UNIT_DISPLAY"; return
  fi
  n=200
  while [ $n -lt 400 ]; do
    display_in_use "$n" || { echo "$n"; return; }
    n=$((n + 1))
  done
  echo ""
}

# Starts the private X server once, on first need.  0 when one runs.
need_x() {
  [ -n "$xnum" ] && return 0
  [ "${x_failed:-}" = 1 ] && return 1
  n=$(pick_display)
  if [ -z "$n" ]; then
    x_failed=1; return 1
  fi
  if command -v Xvfb >/dev/null 2>&1; then
    # Without -noreset it starts anew when a tool ends, and throws out the
    # next one when that connects meanwhile.
    Xvfb ":$n" -screen 0 1280x800x24 -nolisten tcp -noreset > "$logs/xvfb.log" 2>&1 &
    xpid=$!
    i=0
    while [ $i -lt 50 ] && ! display_in_use "$n"; do sleep 0.2; i=$((i + 1)); done
    if display_in_use "$n"; then
      xnum=$n; return 0
    fi
    kill "$xpid" 2>/dev/null; xpid=""
  fi
  if sh "$harness" start "$n" "$work/xorg" > "$logs/xorg-start.log" 2>&1; then
    xnum=$n; return 0
  fi
  x_failed=1
  return 1
}

tracked_makefile() {
  [ -f "$1/GNUmakefile" ] || return 1
  grep -q TEST_TOOL_NAME "$1/GNUmakefile" || return 1
  if command -v git >/dev/null 2>&1 && git -C "$root" rev-parse >/dev/null 2>&1; then
    git -C "$root" ls-files --error-unmatch "$1/GNUmakefile" >/dev/null 2>&1
  else
    return 0
  fi
}

logname() { echo "$1" | tr / _; }

# check_log NAME LOG RC: ObjectTesting prints "Passed test:" and
# "Failed test:" lines; a tool passes when it exits 0, passed at least one
# test and failed none.
check_log() {
  name=$1; log=$2; rc=$3
  np=$(grep -c '^Passed test:' "$log")
  nf=$(grep -cE '^(Failed test|Failed set|Failed build|Failed file|Uncaught exception|Dashed hope):' "$log")
  if [ "$rc" -eq 0 ] && [ "$nf" -eq 0 ] && [ "$np" -gt 0 ]; then
    ok "$name ($np tests)"
  elif [ "$rc" -eq 0 ] && [ "$nf" -eq 0 ] && grep -q '^SKIP' "$log"; then
    # Live tools say SKIP and test nothing when what they drive (jackd,
    # a second monitor) is not there.
    skip "$name ($(grep -m1 '^SKIP' "$log"))"
  else
    bad "$name (exit $rc, $np passed, $nf failed; log $log)"
    grep -E '^(Failed|Uncaught|Dashed)' "$log" | head -5
    # Some CI systems keep no logs, so say why a tool crashed or a set
    # gave up (an exception's reason) right here.
    grep -iE 'exception|reason|signal|abort|assert|error|failed to|cannot|can.t' "$log" \
      | grep -vE '^(Failed (test|set|file|build)|Passed test)' | head -8 | sed 's/^/  | /'
    if [ "$rc" -ne 0 ] || [ "$np" -eq 0 ]; then
      tail -n 8 "$log" | sed 's/^/  > /'
    fi
  fi
}

run_suite() {
  dir=$1; opts=$2
  abs=$root/$dir
  [ -d "$abs" ] || { bad "$dir (no such suite)"; return; }
  gui=""
  # The system comes first, so nothing is built where the suite is not run.
  for o in $opts; do
    case $o in
      os=*)
        if [ "$(uname -s)" != "${o#os=}" ]; then
          skip "$dir (built and tested on ${o#os=} only so far)"; return
        fi
        ;;
    esac
  done
  for o in $opts; do
    case $o in
      x) gui=x ;;
      os=*|check) ;;
      build=*)
        c=${o#build=}
        if ! ( cd "$root/$c" && $gnumake -j"${UNIT_JOBS:-1}" ) > "$logs/build-$(logname "$c").log" 2>&1; then
          bad "$dir: building $c first (log $logs/build-$(logname "$c").log)"
          return
        fi
        ;;
    esac
  done
  env_display=""
  if [ "$gui" = x ]; then
    if need_x; then
      env_display=":$xnum"
    elif [ "${UNIT_REQUIRE_X:-}" = 1 ]; then
      bad "$dir (no X server could be started)"; return
    else
      skip "$dir (needs an X server)"; return
    fi
  fi

  # Plain C suites (no ObjectTesting) say how they went in their exit
  # status, and in a last line of their own.
  case " $opts " in
    *" check "*)
      log=$logs/$(logname "$dir").log
      ( cd "$abs" && DISPLAY=$env_display $gnumake -s --no-print-directory check ) > "$log" 2>&1
      rc=$?
      if [ "$rc" -eq 0 ]; then
        ok "$dir ($(tail -n 1 "$log"))"
      else
        bad "$dir (exit $rc; log $log)"
        tail -n 8 "$log" | sed 's/^/  > /'
      fi
      return
      ;;
  esac

  # A suite with a makefile of its own in git builds with GNU make;
  # gnustep-tests would overwrite that makefile.  Only the others go
  # through gnustep-tests, which writes one.
  if [ -f "$abs/TestInfo" ] && ! tracked_makefile "$abs"; then
    log=$logs/$(logname "$dir").log
    ( cd "$abs" && DISPLAY=$env_display gnustep-tests --sequential . ) > "$log" 2>&1
    rc=$?
    # gnustep-tests sums up in tests.sum; its own exit status is 0 even
    # when a test failed.
    if [ -f "$abs/tests.sum" ]; then
      cat "$abs/tests.sum" >> "$log"
    fi
    check_log "$dir" "$log" "$rc"
    # The summary names a failed set only; why it failed is in tests.log.
    if grep -qE '^(Failed|Uncaught|Dashed)' "$log" && [ -f "$abs/tests.log" ]; then
      cp "$abs/tests.log" "$logs/$(logname "$dir").tests.log"
      grep -iE 'exception|reason|aborted|signal' "$abs/tests.log" | sort -u | head -8 | sed 's/^/  | /'
    fi
    return
  fi

  blog=$logs/build-$(logname "$dir").log
  if ! ( cd "$abs" && $gnumake -j"${UNIT_JOBS:-1}" ) > "$blog" 2>&1; then
    bad "$dir: build (log $blog)"
    tail -n 20 "$blog"
    return
  fi
  found=0
  for tool in "$abs"/obj/t_*; do
    [ -x "$tool" ] && [ -f "$tool" ] || continue
    t=$(basename "$tool")
    case " $SKIP_TOOLS " in *" $t "*) continue;; esac
    found=1
    m=$(missing_program "$t")
    if [ -n "$m" ]; then
      skip "$dir/$t (needs $m)"
      continue
    fi
    log=$logs/$(logname "$dir/$t").log
    ( cd "$abs" && DISPLAY=$env_display ./obj/"$t" ) > "$log" 2>&1
    check_log "$dir/$t" "$log" $?
  done
  [ $found = 1 ] || bad "$dir (built no t_* tool)"
}

if [ $# -gt 0 ]; then
  for d in "$@"; do
    g=$(echo "$SUITES" | awk -v d="$d" '$1 == d { $1 = ""; print }')
    run_suite "$d" "$g"
  done
else
  echo "$SUITES" | while read -r d g; do
    [ -n "$d" ] && echo "$d ${g:-}"
  done > "$work/suites"
  while read -r d g; do
    run_suite "$d" "${g:-}"
  done < "$work/suites"
fi

echo
echo "== unit tests: $passes passed, $fails failed, $skips skipped"
if [ $fails -gt 0 ]; then
  echo "== failed:$failed"
  exit 1
fi
exit 0
