#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# End to end: programs of each toolkit with the modules loaded talk to a mock Menu.app.
set -u
cd "$(dirname "$0")/.."
ROOT=$PWD
OUT=$(mktemp -d "${TMPDIR:-/tmp}/gad-smoke.XXXXXX")
mkdir -p "$OUT/modules" "$OUT/platformthemes" "$OUT/lib" "$OUT/gio/modules"
cp obj/modules/libgtk-appmenu-do.so "$OUT/modules/"
cp obj/platformthemes/*.so "$OUT/platformthemes/"
cp obj/lib/libgad-qt-core.so obj/lib/libgad-gtk4-core.so obj/lib/libgad-egui*.so obj/lib/libgad-java*.so "$OUT/lib/"
cp obj/gio/libgad-gio.so "$OUT/gio/modules/"
export GTK_PATH=$OUT GTK_MODULES=gtk-appmenu-do
export GIO_EXTRA_MODULES=$OUT/gio/modules
export QT_PLUGIN_PATH=$OUT QT_QPA_PLATFORMTHEME=gad
export GNUSTEP_USER_ROOT=$OUT/gs

# xvfb-run picks the first free display from 99 down; XVFB_ARGS="-a -n 88" starts elsewhere.
XVFB_ARGS=${XVFB_ARGS:--a}

fail=0
check() { # name file pattern
  grep -q -- "$3" "$2" || { echo "FAIL [$1]: missing $3"; fail=1; }
}
absent() { # name file pattern
  ! grep -q -- "$3" "$2" || { echo "FAIL [$1]: unwanted $3"; fail=1; }
}

run() { # name script activate-path [script argument]
  export GAD_MENU_SERVER_NAME=io.github.gershwin-desktop.MenuServer.GadTest$$$1
  xvfb-run $XVFB_ARGS bash -c '
    MOCK_ACTIVATE_PATH=$3 "$0"/obj/mock-menu-server > "$1/$2.server" 2>&1 &
    SERVER=$!
    sleep 1
    if [ -x "$1/$2" ]; then LD_PRELOAD=${GAD_PRELOAD:-} "$1/$2" $5; else python3 "$0"/tests/$2.py $4 8; fi > "$1/$2.app" 2>&1
    kill $SERVER
  ' "$ROOT" "$OUT" "$2" "$3" "${4:-}" "${PROGRAM_ARGUMENT-8}"
  check "$1" "$OUT/$2.server" "UPDATE window="
}

# name command: the command runs with the preload next to a mock file panel server
panels() {
  export GAD_FILEPANEL_SERVER_NAME=io.github.gershwin-desktop.FilePanelServer.GadTest$$$1
  xvfb-run -a bash -c '
    "$0"/obj/mock-filepanel-server > "$1/$2.server" 2>&1 &
    SERVER=$!
    sleep 1
    LD_PRELOAD=${GAD_PRELOAD:-} timeout 60 $3 > "$1/$2.app" 2>&1
    kill $SERVER
  ' "$ROOT" "$OUT" "$1" "$2"
  check "$1" "$OUT/$1.server" "FIELDS"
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

# menus kept as a libdbusmenu tree (Firefox), with no session bus to export it on
DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent run dbusmenu dbusmenu-app 0,0
S=$OUT/dbusmenu-app.server
check dbusmenu $S "keyEquivalent = t; keyEquivalentModifierMask = 1048576; shortcutViaMenu = 1; state = 0; title = \"New Tab 0\""
check dbusmenu $S "title = \"New Tab 1\""
check dbusmenu $S "state = 1; title = \"Full Screen\""
check dbusmenu $S "enabled = 0;[^{]*title = Nothing"
check dbusmenu $S "title = \"Page 1\""
check dbusmenu $S "^REFRESH.*title = \"Replaced "
absent dbusmenu $OUT/dbusmenu-app.app "CRITICAL"
check dbusmenu $S "UNREGISTER window="
check dbusmenu $OUT/dbusmenu-app.app "ACTIVATED New Tab"

# a tray icon made with appindicator, with no session bus
tray() {
  export GAD_STATUS_SERVER_NAME=io.github.gershwin-desktop.StatusItems.GadTest$$
  export GAD_MENU_SERVER_NAME=io.github.gershwin-desktop.MenuServer.GadTest$$tray
  MOCK_CHOOSE_PATH=2 DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent xvfb-run $XVFB_ARGS bash -c '
    "$0"/obj/mock-menu-server > "$1/tray.menu" 2>&1 &
    MENU=$!
    "$0"/obj/mock-status-server > "$1/tray.server" 2>&1 &
    SERVER=$!
    sleep 1
    python3 "$0"/tests/tray-app.py > "$1/tray.app" 2>&1
    kill $SERVER $MENU
  ' "$ROOT" "$OUT"
}
tray
S=$OUT/tray.server
check tray $S "ITEM name=gad-tray title= tip=Tray Test png=1"
check tray $S "state = 1; title = Mute"
check tray $S "separator = 1"
check tray $S "title = Quit"
check tray $OUT/tray.app "CHOSEN Quit"
for q in 5 6; do
  python3 -c "import PyQt$q.QtWidgets" 2>/dev/null || continue
  export GAD_STATUS_SERVER_NAME=io.github.gershwin-desktop.StatusItems.GadTest$$qt$q
  export GAD_MENU_SERVER_NAME=io.github.gershwin-desktop.MenuServer.GadTest$$qt$q
  MOCK_CHOOSE_PATH=2 DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent xvfb-run $XVFB_ARGS bash -c '
    "$0"/obj/mock-status-server > "$1/trayqt$2.server" 2>&1 &
    SERVER=$!
    sleep 1
    python3 "$0"/tests/tray-qt-app.py $2 > "$1/trayqt$2.app" 2>&1
    kill $SERVER
  ' "$ROOT" "$OUT" $q
  S=$OUT/trayqt$q.server
  check trayqt$q $S "name=tray-qt-app.py title= tip=Qt Tray Test png=1"
  check trayqt$q $S "state = 1; title = Mute"
  check trayqt$q $S "separator = 1"
  check trayqt$q $OUT/trayqt$q.app "CHOSEN Quit"
done
unset GAD_STATUS_SERVER_NAME GAD_MENU_SERVER_NAME

# programs without a menu bar: menu buttons in a header bar
run gtk3header gtk3-header-app 0,0
S=$OUT/gtk3-header-app.server
check gtk3header $S "VALIDATE ((File, 1, 0), (\"New Window\", 1, 0), (Wrap, 1, 1), (Off, 0, 0)"
check gtk3header $S "keyEquivalent = n; keyEquivalentModifierMask = 1048576; shortcutViaMenu = 1; state = 0; title = \"New Window\""
check gtk3header $S "title = Larger; }); title = Zoom; }"
check gtk3header $S "title = \"Recent 1\""
check gtk3header $S "^REFRESH.*title = \"Recent 2\""
check gtk3header $S "enabled = 0;[^{]*title = \"Built Off\""
check gtk3header $S "enabled = 1;[^{]*title = \"Built Off\""
check gtk3header $S "(Help, 1, 0), (\"About Test\", 1, 0)"
absent gtk3header $S "title = Plain"
check gtk3header $OUT/gtk3-header-app.app "ACTIVATED new"

if python3 -c 'import gi; gi.require_version("Gtk", "4.0")' 2>/dev/null; then
  for mode in header bar; do
    run gtk4$mode gtk4-header-app 0,0 $mode
    S=$OUT/gtk4-header-app.server
    check gtk4$mode $S "(\"New Window\", 1, 0), (Wrap, 1, 1), (Off, 0, 0), (\"Page Off\", 0, 0), (Order, 0, 0), (\"By Name\", 1, 0), (\"By Size\", 1, 1)"
    check gtk4$mode $S "enabled = 1;[^{]*title = Off; }"
    check gtk4$mode $S "title = \"Never Seen\""
    absent gtk4$mode $S "VALIDATE.*Never Seen"
    absent gtk4$mode $S "Lone Heading"
    check gtk4$mode $S "isSeparator = 1"
    check gtk4$mode $S "^REFRESH.*title = \"Device [2-9]"
    check gtk4$mode $OUT/gtk4-header-app.app "ACTIVATED new"
    check gtk4$mode $OUT/gtk4-header-app.app "FOCUS KEPT True"
    if [ $mode = header ]; then
      check gtk4$mode $S "title = \"Made Item\""
      check gtk4$mode $S "^REFRESH.*title = \"Recent 2\""
      absent gtk4$mode $S "title = Plain"
    else
      check gtk4$mode $OUT/gtk4-header-app.app "MENUBAR VISIBLE False"
    fi
  done
fi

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
cp obj/egui-app "$OUT/gridcraft"
cp obj/egui-app "$OUT/othercraft"
cp obj/egui-app "$OUT/soundcraft"
cp obj/egui-app "$OUT/solvecraft"
export XDG_CACHE_HOME=$OUT/cache
unset XDG_RUNTIME_DIR
run egui photocraft 0,0
S=$OUT/photocraft.server
check egui $S "keyEquivalent = o; keyEquivalentModifierMask = 1048576; shortcutViaMenu = 1; state = 0; title = \"Open"
check egui $S "isSeparator = 1"
check egui $S "enabled = 0;.*title = Save"
check egui $S "state = 0; title = Rulers"
check egui $OUT/photocraft.app "TOKEN MODE 600"
check egui $OUT/photocraft.app "TOKEN FILE GONE"
check egui $OUT/photocraft.app "AUTH 1"
check egui $OUT/photocraft.app "HIDDEN TOP 48"
check egui $OUT/photocraft.app "KEY 6f STATE 4"
absent egui $OUT/photocraft.app "CHILD INHERITS"
absent egui $OUT/photocraft.app "RUN"
FIRST=$(sed -n 's/^FIRST TOKEN //p' $OUT/photocraft.app)
[ -n "$FIRST" ] && [ ! -e "$(dirname "$FIRST")" ] || { echo "FAIL [egui]: first token left"; fail=1; }
# in an AppImage the program is started as AppRun, a link to it
if [ "$(uname -s)" = Linux ]; then
  ln -s photocraft "$OUT/AppRun"
  run eguiapprun AppRun 0,0
  check eguiapprun $OUT/AppRun.server "title = \"Open"
  check eguiapprun $OUT/AppRun.app "AUTH 1"
fi
run eguitoggle photocraft 1,0,0
check eguitoggle $OUT/photocraft.app "RUN ui.menu.invoke view.rulers"
check eguitoggle $S "state = 1; title = Rulers"
run eguiribbon wordcraft 0,1
check eguiribbon $OUT/wordcraft.server "title = Home"
check eguiribbon $OUT/wordcraft.server "state = 1; title = Bold"
check eguiribbon $OUT/wordcraft.app "RUN engine.execute format.clear"
absent eguiribbon $OUT/wordcraft.app "HIDDEN TOP"
run eguigrid gridcraft 0,2
check eguigrid $OUT/gridcraft.server "title = Gridlines"
check eguigrid $OUT/gridcraft.app "GIVEN TOKEN FILE NO"
check eguigrid $OUT/gridcraft.app "TOKEN MODE 600"
check eguigrid $OUT/gridcraft.app "AUTH 1"
check eguigrid $OUT/gridcraft.app "TOKEN FILE GONE"
check eguigrid $OUT/gridcraft.app "RUN ui.dialog zoom"
mkdir -m 700 "$OUT/login"
export XDG_RUNTIME_DIR=$OUT/login
run eguilogin gridcraft 0,2
check eguilogin $OUT/gridcraft.server "title = Gridlines"
check eguilogin $OUT/gridcraft.app "AUTH 1"
check eguilogin $OUT/gridcraft.app "TOKEN FILE GONE"
# Programs whose server asks for no token.
run eguisound soundcraft 1,0
check eguisound $OUT/soundcraft.server "title = \"Session..."
check eguisound $OUT/soundcraft.server "state = 1; title = Transport"
check eguisound $OUT/soundcraft.app "NO TOKEN FILE"
check eguisound $OUT/soundcraft.app "RUN ui.menu.invoke Window > Transport"
absent eguisound $OUT/soundcraft.app "AUTH ASKED"
absent eguisound $OUT/soundcraft.app "RUN ui.home"
run eguisolve solvecraft 0,0
check eguisolve $OUT/solvecraft.server "title = Undo"
check eguisolve $OUT/solvecraft.app "KEY 7a STATE 4"
absent eguisolve $OUT/solvecraft.app "AUTH ASKED"
absent eguisolve $OUT/solvecraft.app "RUN ui.home"
# Started without a file it would show its start screen, had it no server.
PROGRAM_ARGUMENT= run eguihome solvecraft 0,0
check eguihome $OUT/solvecraft.app "RUN ui.home 1"
unset XDG_RUNTIME_DIR
DISPLAY=:none LD_PRELOAD=$GAD_PRELOAD "$OUT/othercraft" > "$OUT/othercraft.app" 2>&1
check eguiother $OUT/othercraft.app "NO SERVER"
# rfd's file dialogs (tests/rfd-app.c) answered by the desktop's panels, and
# given the real libdbus when there is no desktop
MOCK_PANEL_REPLY='({Result=OK;Paths=("/tmp/a b.png");},{Result=OK;Paths=("/tmp/picture.png");},{Result=Cancel;})' \
  panels eguipanel "$ROOT/obj/rfd/photocraft"
S=$OUT/eguipanel.server
A=$OUT/eguipanel.app
check eguipanel $S "CurrentFilter=0 Filters=({Name = Pictures; Patterns = (\"\\*.png\"); }) Folder=/tmp Mode=Open PID=[0-9]* ParentWindow=44040196 RequestID=[0-9-]* Title=Open Picture"
check eguipanel $S "ConfirmOverwrite=1 .*Folder=/tmp Mode=Save Name=picture.png"
check eguipanel $A "open HANDLE matches"
check eguipanel $A "open RESULT file:///tmp/a%20b.png"
check eguipanel $A "save RESULT file:///tmp/picture.png"
check eguipanel $A "cancelled RESULT CANCEL"
GAD_FILEPANEL_SERVER_NAME=io.github.gershwin-desktop.FilePanelServer.None$$ \
  xvfb-run -a bash -c "LD_PRELOAD=$GAD_PRELOAD $ROOT/obj/rfd/photocraft" > "$OUT/eguiown.app" 2>&1
absent eguiown $OUT/eguiown.app "RESULT file:"
absent eguiown $OUT/eguiown.app "Uncaught"
unset GAD_PRELOAD XDG_CACHE_HOME

# Java: a Swing program, with the default java and those named in GAD_JAVAS
JAVAS="$(command -v java) ${GAD_JAVAS:-}"
if command -v javac > /dev/null; then
  export GAD_PRELOAD=$OUT/lib/libgad-java.so
  mkdir "$OUT/classes"
  javac -Xlint:-options --release 8 -d "$OUT/classes" tests/SwingApp.java tests/FileChooserApp.java || fail=1
  number=0
  for java in $JAVAS; do
    number=$((number + 1))
    for try in open toggle; do
      name=java$number$try
      # The module looks for the windows a window manager lists; there is none here.
      printf '#!/bin/bash\n"%s/obj/client-list" & LIST=$!\n"%s" -cp "%s/classes" SwingApp "$1"\nkill $LIST\n' \
        "$ROOT" "$java" "$OUT" > "$OUT/$name"
      chmod +x "$OUT/$name"
    done
    run java$number java${number}open 0,0
    S=$OUT/java${number}open.server
    check java$number $S "keyEquivalent = o; keyEquivalentModifierMask = 262144; state = 0; title = \"Open"
    check java$number $S "keyEquivalent = l; keyEquivalentModifierMask = 1048576; shortcutViaMenu = 1; state = 1; title = Wrap"
    check java$number $S "keyEquivalent = F5; .*title = Reload"
    check java$number $S "enabled = 0;.*title = Save"
    check java$number $S "isSeparator = 1"
    check java$number $S "title = \"Bold & plain\""
    check java$number $S "REFRESH {items = ("
    check java$number $S "title = \"Recent 2\""
    check java$number $S "title = \"Older 2\""
    absent java$number $S "title = Extra;"
    check java$number $OUT/java${number}open.app "NATURAL HEIGHT true"
    check java$number $OUT/java${number}open.app "RUN Open.* HEIGHT 0 QUEUE true"
    check java$number $OUT/java${number}open.app "PAIRS OPEN 0 FILLS true"
    run java${number}toggle java${number}toggle 2,1
    S=$OUT/java${number}toggle.server
    check java${number}toggle $S "state = 1; title = Changed"
    check java${number}toggle $S "enabled = 1;.*title = Save"
    check java${number}toggle $S "title = Extra;"
    LD_PRELOAD=$GAD_PRELOAD DISPLAY=:none "$java" -version > "$OUT/with" 2>&1
    "$java" -version > "$OUT/without" 2>&1
    cmp "$OUT/with" "$OUT/without" || { echo "FAIL [java$number]: a command says something else"; fail=1; }
    # JFileChooser answered by the desktop's panels, and Swing's dialog without them
    printf '#!/bin/bash\n"%s/obj/client-list" & LIST=$!\n"%s" -cp "%s/classes" FileChooserApp 3000 "$1"\nkill $LIST\n' \
      "$ROOT" "$java" "$OUT" > "$OUT/choosers"
    chmod +x "$OUT/choosers"
    MOCK_PANEL_REPLY='({Result=OK;Paths=("/tmp/a.png");CurrentFilter=2;},{Result=OK;Paths=("/etc/hostname","/etc/passwd");},{Result=OK;Paths=("/tmp/out.txt");},{Result=OK;Paths=("/usr/share");},{Result=OK;Paths=("/etc/one");},{Result=OK;Paths=("/etc/two");},{Result=Cancel;})' \
      panels javapanel$number "$OUT/choosers"
    S=$OUT/javapanel$number.server
    A=$OUT/javapanel$number.app
    check javapanel$number $S "CurrentFilter=1 Filters=({Name = \"All Files\"; Patterns = (\"\\*\"); }, {Name = \"Text Files\"; Patterns = (\"\\*.txt\", \"\\*.text\"); }, {Name = Images; Patterns = (\"\\*.png\", \"\\*.gif\"); }) Folder=/tmp Mode=Open PID=[0-9]* ParentWindow=[1-9][0-9]* RequestID=[0-9-]* Title=Open Text"
    check javapanel$number $S "AllowsMultiple=1 .*File=/etc/hostname .*Folder=/etc Mode=Open"
    check javapanel$number $S "ConfirmOverwrite=1 .*Folder=/tmp Mode=Save Name=report.txt"
    check javapanel$number $S "Folder=/usr Mode=ChooseFolder .*Prompt=Choose"
    check javapanel$number $A "open RESULT 0 /tmp/a.png FILES \[\] FILTER Images"
    check javapanel$number $A "multiple RESULT 0 /etc/hostname FILES \[/etc/hostname, /etc/passwd\]"
    check javapanel$number $A "save RESULT 0 /tmp/out.txt"
    check javapanel$number $A "folder RESULT 0 /usr/share"
    check javapanel$number $A "APPROVE /etc/one"
    check javapanel$number $A "picky RESULT 0 /etc/two"
    check javapanel$number $A "cancelled RESULT 1 null"
    check javapanel$number $A "TICKS true"
    GAD_FILEPANEL_SERVER_NAME=io.github.gershwin-desktop.FilePanelServer.None$$ \
      xvfb-run -a bash -c "LD_PRELOAD=$GAD_PRELOAD $OUT/choosers own" > "$OUT/javaown$number.app" 2>&1
    check javaown$number $OUT/javaown$number.app "OWN DIALOG decorated true shaped false"
  done
  unset GAD_PRELOAD
else
  echo "SKIP Java: no javac"
fi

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

# Tk's file dialogs answered by the desktop's panels (tests/mock-filepanel-server.m),
# and Tk's own dialog when there is no desktop
export MOCK_PANEL_REPLY='({Result=OK;Paths=("/tmp/a.txt");CurrentFilter=2;},{Result=OK;Paths=("/etc/hostname","/etc/passwd");},{Result=OK;Paths=("/tmp/report");},{Result=OK;Paths=("/usr/share");},{Result=Cancel;})'
for t in 8.6 9.0 inter; do
  if [ $t = inter ]; then
    python3 -c "import tkinter" 2>/dev/null || continue
    command="python3 $ROOT/tests/tk-filedialog.py"
  else
    command -v wish$t > /dev/null || continue
    command="wish$t $ROOT/tests/tk-filedialog.tcl"
  fi
  panels tkpanel$t "$command"
  S=$OUT/tkpanel$t.server
  A=$OUT/tkpanel$t.app
  if [ $t = inter ]; then
    check tkpanel$t $A "open RESULT '/tmp/a.txt'"
    check tkpanel$t $A "multiple RESULT ('/etc/hostname', '/etc/passwd')"
    check tkpanel$t $A "save RESULT '/tmp/report.txt'"
    check tkpanel$t $A "folder RESULT '/usr/share'"
    continue
  fi
  check tkpanel$t $S "Filters=({Name = \"Text Files\"; Patterns = (\"\*.md\", \"\*.text\", \"\*.txt\"); }, {Name = Images; Patterns = (\"\*.gif\", \"\*.png\"); }"
  check tkpanel$t $S "Folder=/tmp Mode=Open PID=[0-9]* ParentWindow=[1-9][0-9]* RequestID=[0-9-]* Title=Open Text"
  check tkpanel$t $S "AllowsMultiple=1 .*File=/etc/hostname Folder=/etc Mode=Open"
  check tkpanel$t $S "ConfirmOverwrite=0 .*Mode=Save Name=report .*Title=Save Report"
  check tkpanel$t $S "Folder=/usr Mode=ChooseFolder"
  check tkpanel$t $A "TICK"
  check tkpanel$t $A "open RESULT /tmp/a.txt"
  check tkpanel$t $A "TYPE All Files"
  check tkpanel$t $A "multiple RESULT {/etc/hostname /etc/passwd}"
  check tkpanel$t $A "save RESULT /tmp/report.txt"
  check tkpanel$t $A "folder RESULT /usr/share"
  check tkpanel$t $A "bad ERROR bad option \"-nosuchoption\": must be -defaultextension, -filetypes"
  check tkpanel$t $A "cancelled RESULT {}"
  GAD_TEST_OWN_DIALOG=1 GAD_FILEPANEL_SERVER_NAME=io.github.gershwin-desktop.FilePanelServer.None$$ \
    xvfb-run -a bash -c "LD_PRELOAD=$GAD_PRELOAD $command" > "$OUT/tkown$t.app" 2>&1
  check tkown$t $OUT/tkown$t.app "OWN DIALOG 1"
done
unset MOCK_PANEL_REPLY
unset GAD_PRELOAD

# Qt file dialogs go to a mock file panel service; without one Qt shows its own.
panel() { # name qt-version case paths [filter [delay]]
  export GAD_FILEPANEL_SERVER_NAME=io.github.gershwin-desktop.FilePanelServer.GadTest$$$1
  export MOCK_PANEL_PATHS=$4 MOCK_PANEL_FILTER=${5:-} MOCK_PANEL_DELAY=${6:-0.5}
  mkdir -p "$OUT/start"
  xvfb-run $XVFB_ARGS bash -c '
    if [ "$3" != fallback ]; then "$0"/obj/mock-filepanel-server > "$1/$4.server" 2>&1 & SERVER=$!; sleep 1; fi
    python3 "$0"/tests/qt-filedialog-app.py $2 $3 "$1/start" 10 > "$1/$4.app" 2>&1
    [ -n "${SERVER:-}" ] && kill $SERVER
  ' "$ROOT" "$OUT" "$2" "$3" "$1"
  unset GAD_FILEPANEL_SERVER_NAME MOCK_PANEL_PATHS MOCK_PANEL_FILTER MOCK_PANEL_DELAY
}
for q in 5 6; do
  if python3 -c "import PyQt$q.QtWidgets" 2>/dev/null; then
    P=qtpanel$q
    panel ${P}open $q open /tmp/b.png 1
    S=$OUT/${P}open.server
    check ${P}open $S "Mode = Open;"
    check ${P}open $S "Title = \"Pick One\";"
    check ${P}open $S "Folder = \"$OUT/start\";"
    check ${P}open $S "CurrentFilter = 1;"
    check ${P}open $S "{Name = \"Text files\"; Patterns = (\"\*.txt\", \"\*.text\"); }, {Name = Images; Patterns = (\"\*.png\", \"\*.jpg\"); }"
    check ${P}open $S "AllowsMultiple = 0;"
    check ${P}open $OUT/${P}open.app "^RESULT /tmp/b.png Images (\*.png \*.jpg)"
    absent ${P}open $OUT/${P}open.app "did not answer"
    panel ${P}multi $q multi /tmp/c.txt:/tmp/d.txt
    check ${P}multi $OUT/${P}multi.server "AllowsMultiple = 1;"
    check ${P}multi $OUT/${P}multi.app "^RESULT 2 /tmp/c.txt /tmp/d.txt"
    panel ${P}save $q save /tmp/e.txt 0
    S=$OUT/${P}save.server
    check ${P}save $S "Mode = Save;"
    check ${P}save $S "Name = \"report.txt\";"
    check ${P}save $S "ConfirmOverwrite = 1;"
    check ${P}save $S "ParentWindow = [1-9]"
    check ${P}save $OUT/${P}save.app "^RESULT /tmp/e.txt Text files"
    panel ${P}folder $q folder /tmp
    check ${P}folder $OUT/${P}folder.server "Mode = ChooseFolder;"
    check ${P}folder $OUT/${P}folder.app "^RESULT /tmp$"
    panel ${P}nonmodal $q nonmodal /tmp/f.csv
    S=$OUT/${P}nonmodal.server
    check ${P}nonmodal $S "Prompt = Export;"
    check ${P}nonmodal $S "ConfirmOverwrite = 0;"
    check ${P}nonmodal $OUT/${P}nonmodal.app "OPEN RETURNED"
    check ${P}nonmodal $OUT/${P}nonmodal.app "^RESULT /tmp/f.csv"
    panel ${P}cancel $q cancel ""
    check ${P}cancel $OUT/${P}cancel.server "ANSWER Cancel"
    check ${P}cancel $OUT/${P}cancel.app "^RESULT *$"
    panel ${P}close $q close "" "" 8
    check ${P}close $OUT/${P}close.server "CANCEL "
    check ${P}close $OUT/${P}close.app "RESULT rejected"
    panel ${P}early $q early /tmp/g.txt
    check ${P}early $OUT/${P}early.app "^RESULT /tmp/g.txt"
    panel ${P}fallback $q fallback ""
    check ${P}fallback $OUT/${P}fallback.app "QT DIALOG SHOWN"
  fi
done

[ -n "${GAD_KEEP:-}" ] && cp $OUT/gtk3-app.app $GAD_KEEP
[ $fail = 0 ] && echo "PASS" || { tail -n 20 $OUT/*.server $OUT/*.app; }
rm -rf "$OUT"
exit $fail
