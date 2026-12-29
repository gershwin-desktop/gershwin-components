#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# End to end: the file dialogs of GTK 2, 3 and 4 programs are answered by a
# mock file panel server, never shown, and the programs get the chosen files.
# Runs on $GAD_TEST_DISPLAY (an Xvfb is started there) or on a display of
# xvfb-run.  Needs `make all obj/mock-filepanel-server`; the GTK 2 and 3 cases
# need the GTK development files, the GTK 4 cases PyGObject.
set -u
cd "$(dirname "$0")/.."
ROOT=$PWD

if [ -z "${GAD_FILEPANEL_INNER:-}" ]; then
  export GAD_FILEPANEL_INNER=1
  if [ -n "${GAD_TEST_DISPLAY:-}" ]; then
    Xvfb "$GAD_TEST_DISPLAY" -screen 0 1280x800x24 -nolisten tcp >/dev/null 2>&1 &
    XVFB=$!
    sleep 1
    DISPLAY=$GAD_TEST_DISPLAY bash "$0"
    status=$?
    kill $XVFB
    exit $status
  fi
  exec xvfb-run -a bash "$0"
fi

OUT=$(mktemp -d "${TMPDIR:-/tmp}/gad-filepanel.XXXXXX")
mkdir -p "$OUT/modules" "$OUT/lib" "$OUT/gio/modules" "$OUT/gs"
cp obj/modules/libgtk-appmenu-do.so "$OUT/modules/"
cp obj/lib/libgad-gtk4-core.so "$OUT/lib/"
cp obj/gio/libgad-gio.so "$OUT/gio/modules/"
export GTK_PATH=$OUT GTK_MODULES=gtk-appmenu-do GIO_EXTRA_MODULES=$OUT/gio/modules
export GNUSTEP_USER_ROOT=$OUT/gs
# Leave any real Menu.app and panel server of the session alone.
export GAD_MENU_SERVER_NAME=io.github.gershwin-desktop.MenuServer.PanelTest$$
# No session bus: GTK 4 would hand its native dialogs to a portal it finds
# there, and without an address GLib would start a bus of its own.
export DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent NO_AT_BRIDGE=1

D=$OUT/files
mkdir -p "$D/sub"
echo a > "$D/a.txt"
echo b > "$D/b.txt"

fail=0
pass=0
check() { # name file pattern
  if grep -q -- "$3" "$2"; then pass=$((pass + 1)); else echo "FAIL [$1]: missing $3"; fail=1; fi
}
absent() { # name file pattern
  if ! grep -q -- "$3" "$2"; then pass=$((pass + 1)); else echo "FAIL [$1]: unwanted $3"; fail=1; fi
}

# case name, paths the panel answers with (separated by ':', "" for Cancel,
# none for no server), program and arguments...
# Leaves $OUT/<name>.server and $OUT/<name>.app.
run() {
  local name=$1 paths=$2
  shift 2
  export GAD_FILEPANEL_SERVER_NAME=io.github.gershwin-desktop.FilePanelServer.Test$$$name
  if [ "$paths" != none ]; then
    MOCK_PANEL_PATHS=$paths MOCK_PANEL_FILTER=0 MOCK_PANEL_DELAY=${MOCK_PANEL_DELAY:-0.2} \
      obj/mock-filepanel-server > "$OUT/$name.server" 2>&1 &
    local server=$!
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      grep -q READY "$OUT/$name.server" 2>/dev/null && break
      sleep 0.2
    done
  else
    : > "$OUT/$name.server"
  fi
  timeout 20 "$@" > "$OUT/$name.app" 2>&1
  [ "$paths" != none ] && kill "$server" 2>/dev/null
  wait 2>/dev/null
}

ok() { # paths...
  local IFS=:
  echo "$*"
}

gtk_cases() { # version app
  local v=$1 app=$2 n

  n=gtk$v-open
  run $n "$(ok "$D/a.txt")" "$app" open "$D"
  check $n $OUT/$n.server "Mode = Open"
  check $n $OUT/$n.server "Title = \"Open Test\""
  check $n $OUT/$n.server "Prompt = Open"
  check $n $OUT/$n.server "Folder = \"$D\""
  check $n $OUT/$n.server "MIMETypes = (\"text/plain\"); Name = Text; Patterns = (\"\\*.txt\")"
  check $n $OUT/$n.server "CurrentFilter = 1"
  check $n $OUT/$n.server "ParentWindow = [1-9]"
  check $n $OUT/$n.server "AllowsMultiple = 0"
  check $n $OUT/$n.app "BUTTON CLICKED"
  check $n $OUT/$n.app "RESPONSE -3"
  check $n $OUT/$n.app "FILE $D/a.txt"
  check $n $OUT/$n.app "FILTER Text"
  absent $n $OUT/$n.app "DIALOG MAPPED"

  n=gtk$v-multiple
  run $n "$(ok "$D/a.txt" "$D/b.txt")" "$app" multiple "$D"
  check $n $OUT/$n.server "AllowsMultiple = 1"
  check $n $OUT/$n.app "FILE $D/a.txt"
  check $n $OUT/$n.app "FILE $D/b.txt"
  absent $n $OUT/$n.app "DIALOG MAPPED"

  n=gtk$v-save
  run $n "$(ok "$D/sub/new.txt")" "$app" save "$D"
  check $n $OUT/$n.server "Mode = Save"
  check $n $OUT/$n.server "Name = \"Untitled.txt\""
  check $n $OUT/$n.server "ConfirmOverwrite = 1"
  check $n $OUT/$n.app "RESPONSE -3"
  check $n $OUT/$n.app "FILE $D/sub/new.txt"
  absent $n $OUT/$n.app "DIALOG MAPPED"

  # The panel asked whether to replace the file; GTK must not ask again.
  n=gtk$v-replace
  run $n "$(ok "$D/b.txt")" "$app" save "$D"
  check $n $OUT/$n.app "RESPONSE -3"
  check $n $OUT/$n.app "FILE $D/b.txt"
  absent $n $OUT/$n.app "MAPPED"

  n=gtk$v-folder
  run $n "$(ok "$D/sub")" "$app" folder "$D"
  check $n $OUT/$n.server "Mode = ChooseFolder"
  check $n $OUT/$n.app "RESPONSE -3"
  check $n $OUT/$n.app "FILE $D/sub$"
  absent $n $OUT/$n.app "DIALOG MAPPED"

  n=gtk$v-cancel
  run $n "" "$app" open "$D"
  check $n $OUT/$n.app "RESPONSE -6"
  absent $n $OUT/$n.app "FILE"
  absent $n $OUT/$n.app "DIALOG MAPPED"

  n=gtk$v-signal
  run $n "$(ok "$D/b.txt")" "$app" signal "$D"
  check $n $OUT/$n.app "RESPONSE -3"
  check $n $OUT/$n.app "FILE $D/b.txt"
  absent $n $OUT/$n.app "DIALOG MAPPED"

  n=gtk$v-closes
  MOCK_PANEL_DELAY=5 run $n "$(ok "$D/b.txt")" "$app" closes "$D"
  check $n $OUT/$n.app "PROGRAM CLOSES"
  check $n $OUT/$n.server "CANCEL "
  absent $n $OUT/$n.app "RESPONSE"
  absent $n $OUT/$n.app "DIALOG MAPPED"

  # Without a server the program shows its own dialog, as before.
  n=gtk$v-noserver
  run $n none timeout 4 "$app" open "$D"
  check $n $OUT/$n.app "DIALOG MAPPED"
}

for v in 2.0 3.0; do
  app=$OUT/chooser-app-$v
  if pkg-config --exists gtk+-$v \
      && cc -std=gnu11 -Wno-deprecated-declarations -o "$app" tests/chooser-app.c \
           $(pkg-config --cflags --libs gtk+-$v) 2>"$OUT/build-$v.log"; then
    gtk_cases ${v%.0} "$app"
  else
    echo "SKIP GTK $v: no development files"
  fi
done

if [ -x "$OUT/chooser-app-2.0" ]; then
  n=gtk2-selection
  run $n "$(ok "$D/sub/sel.txt")" "$OUT/chooser-app-2.0" selection "$D"
  check $n $OUT/$n.server "Mode = Save"
  check $n $OUT/$n.server "Name = \"draft.txt\""
  check $n $OUT/$n.app "BUTTON CLICKED"
  check $n $OUT/$n.app "FILE $D/sub/sel.txt"
  absent $n $OUT/$n.app "DIALOG MAPPED"
fi

if [ -x "$OUT/chooser-app-3.0" ]; then
  n=gtk3-native
  run $n "$(ok "$D/a.txt")" "$OUT/chooser-app-3.0" native "$D"
  check $n $OUT/$n.server "Title = \"Native Open\""
  check $n $OUT/$n.app "RESPONSE -3"
  check $n $OUT/$n.app "FILE $D/a.txt"
fi

# Chromium and Electron take GTK_MODULES out of their environment; the GIO
# module starts the file dialogs then.
if [ -x "$OUT/chooser-app-3.0" ]; then
  n=gtk3-giomodule
  run $n "$(ok "$D/a.txt")" env -u GTK_MODULES "$OUT/chooser-app-3.0" open "$D"
  check $n $OUT/$n.server "Title = \"Open Test\""
  check $n $OUT/$n.app "FILE $D/a.txt"
  absent $n $OUT/$n.app "DIALOG MAPPED"
fi

# AWT's FileDialog: the JVM opens GTK 3 with RTLD_LOCAL.
if command -v javac >/dev/null && javac -d "$OUT" tests/AwtFileDialogApp.java 2>"$OUT/build-awt.log"; then
  n=awt-open
  run $n "$(ok "$D/a.txt")" java -cp "$OUT" AwtFileDialogApp "$D" open
  check $n $OUT/$n.server "Title = \"AWT Open\""
  check $n $OUT/$n.server "Folder = \"$D\""
  check $n $OUT/$n.app "FILE $D/a.txt"
  absent $n $OUT/$n.app "CRITICAL"
  n=awt-save
  run $n "$(ok "$D/b.txt")" java -cp "$OUT" AwtFileDialogApp "$D" save
  check $n $OUT/$n.server "Mode = Save"
  check $n $OUT/$n.server "Name = \"Untitled.txt\""
  check $n $OUT/$n.app "FILE $D/b.txt"
  absent $n $OUT/$n.app "CRITICAL"
else
  echo "SKIP AWT: no JDK"
fi

if python3 -c 'import gi; gi.require_version("Gtk", "4.0")' 2>/dev/null; then
  for mode in open save folder multiple native filedialog; do
    n=gtk4-$mode
    case $mode in
      save) reply=$(ok "$D/b.txt") ;;
      folder) reply=$(ok "$D/sub") ;;
      multiple) reply=$(ok "$D/a.txt" "$D/b.txt") ;;
      *) reply=$(ok "$D/a.txt") ;;
    esac
    run $n "$reply" python3 tests/gtk4-chooser-app.py $mode "$D"
    check $n $OUT/$n.app "RESPONSE accept"
    absent $n $OUT/$n.app "MAPPED"
  done
  check gtk4-open $OUT/gtk4-open.server "Prompt = Open"
  check gtk4-open $OUT/gtk4-open.server "Patterns = (\"\\*.txt\")"
  check gtk4-open $OUT/gtk4-open.app "FILE $D/a.txt"
  check gtk4-save $OUT/gtk4-save.server "Name = \"Untitled.txt\""
  check gtk4-save $OUT/gtk4-save.app "FILE $D/b.txt"
  check gtk4-folder $OUT/gtk4-folder.app "FILE $D/sub$"
  # GTK 4 can be given one file only.
  check gtk4-multiple $OUT/gtk4-multiple.app "FILE $D/a.txt"
  check gtk4-multiple $OUT/gtk4-multiple.app "takes only the first of 2 files"
  check gtk4-native $OUT/gtk4-native.app "FILE $D/a.txt"
  check gtk4-filedialog $OUT/gtk4-filedialog.app "FILE $D/a.txt"
else
  echo "SKIP GTK 4: no PyGObject for GTK 4"
fi

echo "filepanel: $pass checks passed"
if [ $fail -ne 0 ]; then
  echo "logs in $OUT"
  exit 1
fi
rm -rf "$OUT"
exit 0
