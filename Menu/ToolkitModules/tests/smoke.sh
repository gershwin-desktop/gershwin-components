#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# End to end: GTK, Qt, egui and Tk programs with the modules loaded talk to a mock Menu.app.
set -u
cd "$(dirname "$0")/.."
ROOT=$PWD
OUT=$(mktemp -d "${TMPDIR:-/tmp}/gad-smoke.XXXXXX")
mkdir -p "$OUT/modules" "$OUT/platformthemes" "$OUT/lib"
cp obj/modules/libgtk-appmenu-do.so "$OUT/modules/"
cp obj/platformthemes/*.so "$OUT/platformthemes/"
cp obj/lib/libgad-qt-core.so obj/lib/libgad-egui*.so "$OUT/lib/"
export GTK_PATH=$OUT GTK_MODULES=gtk-appmenu-do
export QT_PLUGIN_PATH=$OUT QT_QPA_PLATFORMTHEME=gad
export GNUSTEP_USER_ROOT=$OUT/gs

fail=0
check() { # name file pattern
  grep -q -- "$3" "$2" || { echo "FAIL [$1]: missing $3"; fail=1; }
}

run() { # name script activate-path [script argument]
  export GAD_MENU_SERVER_NAME=io.github.gershwin-desktop.MenuServer.GadTest$$$1
  xvfb-run -a bash -c '
    MOCK_ACTIVATE_PATH=$3 "$0"/obj/mock-menu-server > "$1/$2.server" 2>&1 &
    SERVER=$!
    sleep 1
    if [ -x "$1/$2" ]; then LD_PRELOAD=${GAD_PRELOAD:-} "$1/$2" 8; else python3 "$0"/tests/$2.py $4 8; fi > "$1/$2.app" 2>&1
    kill $SERVER
  ' "$ROOT" "$OUT" "$2" "$3" "${4:-}"
  check "$1" "$OUT/$2.server" "UPDATE window="
}

run gtk3 gtk3-app 0,0
S=$OUT/gtk3-app.server
check gtk3 $S "keyEquivalent = o; keyEquivalentModifierMask = 1048576; shortcutViaMenu = 1; state = 0; title = Open"
check gtk3 $S "state = 1; title = Wrap"
check gtk3 $S "keyEquivalent = k; keyEquivalentModifierMask = 1048576; shortcutViaMenu = 1; state = 0; title = Own"
check gtk3 $S "title = Paste"
check gtk3 $S "title = Zoom"
check gtk3 $S "title = \"Recent 1\""
check gtk3 $S "REFRESH {items = ("
check gtk3 $S "title = \"Recent 2\""
check gtk3 $S "title = Options"
check gtk3 $OUT/gtk3-app.app "MAPPED TOPLEVELS 1"
check gtk3 $OUT/gtk3-app.app "MENUBAR VISIBLE False"
check gtk3 $OUT/gtk3-app.app "ACTIVATED Open"

run gmenu gtk3-gmenu-app 0,0
check gmenu $OUT/gtk3-gmenu-app.server "keyEquivalent = e; keyEquivalentModifierMask = 1048576; shortcutViaMenu = 1; state = 0; title = Export"
check gmenu $OUT/gtk3-gmenu-app.app "ACTIVATED Export"

# Qt 5 and Qt 6 through their Python bindings, when installed; no Qt headers needed
for q in 5 6; do
  if python3 -c "import PyQt$q.QtWidgets" 2>/dev/null; then
    run qt$q qt-app 0,0 $q
    S=$OUT/qt-app.server
    check qt$q $S "keyEquivalent = o; keyEquivalentModifierMask = 1048576; shortcutViaMenu = 1; state = 0; title = Open"
    check qt$q $S "state = 1; title = Wrap"
    check qt$q $S "isSeparator = 1"
    check qt$q $S "title = \"Recent 1\""
    check qt$q $S "title = \"Recent 2\""
    check qt$q $OUT/qt-app.app "MENUBAR VISIBLE False"
    check qt$q $OUT/qt-app.app "ACTIVATED Open"
  fi
done

# a menu bar in a plain widget, not a QMainWindow
for q in 5 6; do
  if python3 -c "import PyQt$q.QtWidgets" 2>/dev/null; then
    run qtplain$q qt-plain-app 0,0 $q
    check qtplain$q $OUT/qt-plain-app.server "title = \"Plain Item\""
    check qtplain$q $OUT/qt-plain-app.app "ACTIVATED Plain"
  fi
done

# GTK 2 needs its headers for the test program only; the module never does.
if pkg-config --exists gtk+-2.0; then
  cc -o "$OUT/gtk2-app" tests/gtk2-app.c $(pkg-config --cflags --libs gtk+-2.0) -Wno-deprecated-declarations
  run gtk2 gtk2-app 0,0
  check gtk2 $OUT/gtk2-app.server "keyEquivalent = o; keyEquivalentModifierMask = 1048576; shortcutViaMenu = 1; state = 0; title = Open"
  check gtk2 $OUT/gtk2-app.app "ACTIVATED Open"
fi

# egui: a stand-in for the programs, which are too big for a test
export GAD_PRELOAD=$OUT/lib/libgad-egui.so
cp obj/egui-app "$OUT/photocraft"
cp obj/egui-app "$OUT/wordcraft"
cp obj/egui-app "$OUT/othercraft"
absent() { # name file pattern
  ! grep -q -- "$3" "$2" || { echo "FAIL [$1]: unwanted $3"; fail=1; }
}
run egui photocraft 0,0
S=$OUT/photocraft.server
check egui $S "keyEquivalent = o; keyEquivalentModifierMask = 1048576; shortcutViaMenu = 1; state = 0; title = \"Open"
check egui $S "isSeparator = 1"
check egui $S "enabled = 0;.*title = Save"
check egui $S "state = 0; title = Rulers"
check egui $OUT/photocraft.app "TOKEN MODE 600"
check egui $OUT/photocraft.app "TOKEN FILE GONE"
check egui $OUT/photocraft.app "AUTH 1"
check egui $OUT/photocraft.app "KEY 6f STATE 4"
absent egui $OUT/photocraft.app "CHILD INHERITS"
absent egui $OUT/photocraft.app "RUN"
FIRST=$(sed -n 's/^FIRST TOKEN //p' $OUT/photocraft.app)
[ -n "$FIRST" ] && [ ! -e "$(dirname "$FIRST")" ] || { echo "FAIL [egui]: first token left"; fail=1; }
run eguitoggle photocraft 1,0,0
check eguitoggle $OUT/photocraft.app "RUN ui.menu.invoke view.rulers"
check eguitoggle $S "state = 1; title = Rulers"
run eguiribbon wordcraft 0,1
check eguiribbon $OUT/wordcraft.server "title = Home"
check eguiribbon $OUT/wordcraft.app "RUN engine.execute format.clear"
DISPLAY=:none LD_PRELOAD=$GAD_PRELOAD "$OUT/othercraft" > "$OUT/othercraft.app" 2>&1
check eguiother $OUT/othercraft.app "NO SERVER"
unset GAD_PRELOAD

# Tk: the same script in each wish and in Python's interpreter, when installed
export GAD_PRELOAD=$OUT/lib/libgad-tk.so
cp obj/lib/libgad-tk*.so "$OUT/lib/"
for t in 8.6 9.0 inter; do
  if [ $t = inter ]; then
    python3 -c "import tkinter" 2>/dev/null || continue
    cat > "$OUT/tkinter" << EOF
#!/usr/bin/env python3
import sys, tkinter
root = tkinter.Tk()
root.tk.call('set', 'argv', (sys.argv[1],))
root.tk.call('source', '$ROOT/tests/tk-app.tcl')
root.mainloop()
EOF
  else
    command -v wish$t > /dev/null || continue
    printf '#!/bin/sh\nexec wish%s "%s/tests/tk-app.tcl" "$1"\n' $t "$ROOT" > "$OUT/tk$t"
  fi
  chmod +x "$OUT/tk$t"
  run tk$t tk$t 0,0
  S=$OUT/tk$t.server
  check tk$t $S "keyEquivalent = o; keyEquivalentModifierMask = 1048576; shortcutViaMenu = 1; state = 0; title = \"Open"
  check tk$t $S "isSeparator = 1"
  check tk$t $S "enabled = 0;.*title = Save"
  check tk$t $S "title = \"Recent 1\""
  check tk$t $S "state = 1; title = Wrap"
  check tk$t $S "REFRESH {items = ("
  check tk$t $S "UNREGISTER"
  absent tk$t $S "tearoff"
  check tk$t $OUT/tk$t.app "BAR HEIGHT 1"
  check tk$t $OUT/tk$t.app "ACTIVATED Open"
done
unset GAD_PRELOAD

[ -n "${GAD_KEEP:-}" ] && cp $OUT/gtk3-app.app $GAD_KEEP
[ $fail = 0 ] && echo "PASS" || { tail -n 20 $OUT/*.server $OUT/*.app; }
rm -rf "$OUT"
exit $fail
