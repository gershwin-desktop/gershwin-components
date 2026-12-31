# SPDX-License-Identifier: BSD-2-Clause
# Builds without GTK, GDK, GLib or Qt: only GNUstep base is needed at build time.
#
#   GTK 2 and 3:  GTK_PATH=$(PREFIX) GTK_MODULES=gtk-appmenu-do
#   GTK 4:        GIO_EXTRA_MODULES=$(PREFIX)/gio/modules
#   Qt 5 and 6:   QT_PLUGIN_PATH=$(PREFIX) QT_QPA_PLATFORMTHEME=gad
#   egui:         LD_PRELOAD=$(PREFIX)/lib/libgad-egui.so
#   Java:         LD_PRELOAD=$(PREFIX)/lib/libgad-java.so
#   Tk 8.6 and 9: LD_PRELOAD=$(PREFIX)/lib/libgad-tk.so
# The egui, Java and Tk cores also need libxcb; no JDK is needed.

PREFIX ?= /System/Library/Libraries/MenuIntegration
CC = clang
GS_FLAGS := $(shell gnustep-config --objc-flags)
GS_LIBS := $(shell gnustep-config --base-libs)

OBJDIR := obj
GTK_MODULE := $(OBJDIR)/modules/libgtk-appmenu-do.so
GTK4_CORE := $(OBJDIR)/lib/libgad-gtk4-core.so
GTK4_STUB := $(OBJDIR)/gio/libgad-gio.so
QT_CORE := $(OBJDIR)/lib/libgad-qt-core.so
# Qt 6 loads a platform plugin only for the exact minor version it runs, so one
# small file per minor version (6.2 up to 6.40) points at the single QT_CORE.
QT6_MINORS := $(shell i=2; while [ $$i -le 40 ]; do echo $$i; i=$$((i+1)); done)
QT_STUBS := $(OBJDIR)/platformthemes/libgad-qt5.so \
	$(foreach m,$(QT6_MINORS),$(OBJDIR)/platformthemes/libgad-qt6-$(m).so)
EGUI_CORE := $(OBJDIR)/lib/libgad-egui-core.so
EGUI_PRELOAD := $(OBJDIR)/lib/libgad-egui.so
JAVA_CORE := $(OBJDIR)/lib/libgad-java-core.so
JAVA_PRELOAD := $(OBJDIR)/lib/libgad-java.so
TK_CORE := $(OBJDIR)/lib/libgad-tk-core.so
TK_PRELOAD := $(OBJDIR)/lib/libgad-tk.so
XCB_CFLAGS := $(shell pkg-config --cflags xcb)
XCB_LIBS := $(shell pkg-config --libs xcb)
CORE_OBJS := $(OBJDIR)/core/node.o $(OBJDIR)/core/mainsync.o $(OBJDIR)/core/bridge.o
POLLER_OBJS := $(OBJDIR)/core/poller.o
HEADER_OBJS := $(OBJDIR)/gtk/popover.o $(OBJDIR)/gtk/headerrules.o
PRELOAD_FLAGS := -std=gnu11 -Wall -Wextra -O2 -fPIC -fvisibility=hidden -shared -Icore

# dlopen lives in libdl on Linux and in the C library on the BSDs
DL_LIBS := $(if $(filter Linux,$(shell uname -s)),-ldl,)

all: $(GTK_MODULE) $(GTK4_CORE) $(GTK4_STUB) $(QT_CORE) $(QT_STUBS) $(EGUI_CORE) $(EGUI_PRELOAD) $(JAVA_CORE) $(JAVA_PRELOAD) $(TK_CORE) $(TK_PRELOAD)

$(HEADER_OBJS) $(OBJDIR)/gtk/module.o $(OBJDIR)/gtk4/gtk4.o: gtk/header.h

$(OBJDIR)/gtk/module.o $(OBJDIR)/gtk/dbusmenu.o: gtk/dbusmenu.h

$(OBJDIR)/gtk/module.o $(OBJDIR)/gtk/tray.o: gtk/tray.h core/gad.h

$(OBJDIR)/core/tray.o: core/tray.m core/gad.h ../../Libraries/StatusBar/SBRemoteProtocols.h
	mkdir -p $(dir $@)
	$(CC) $(filter-out -MMD -MP,$(GS_FLAGS)) -fobjc-arc -Wextra -Icore -c $< -o $@

$(OBJDIR)/%.o: %.c core/gad.h
	mkdir -p $(dir $@)
	$(CC) -std=gnu11 -Wall -Wextra -O2 -g -fPIC -Icore -Igtk -c $< -o $@

# ARC: the bridge keeps connections in instance variables across run loop
# iterations, and a manually released autoreleased connection died right after
# it was made, so the module never saw Menu.app as reachable.
$(OBJDIR)/core/bridge.o: core/bridge.m core/gad.h
	mkdir -p $(dir $@)
	$(CC) $(filter-out -MMD -MP,$(GS_FLAGS)) -fobjc-arc -Wno-deprecated-declarations -Icore -c $< -o $@

# The file dialogs of GTK 2, 3 and 4 answered by the desktop's panels
CHOOSER_OBJS := $(OBJDIR)/gtk/chooser.o $(OBJDIR)/gtk/chooserrules.o $(OBJDIR)/core/panelclient.o

$(CHOOSER_OBJS) $(OBJDIR)/gtk/module.o $(OBJDIR)/gtk4/gtk4.o: gtk/chooser.h core/panelclient.h

$(GTK_MODULE): $(OBJDIR)/gtk/module.o $(OBJDIR)/gtk/dbusmenu.o $(OBJDIR)/gtk/tray.o $(OBJDIR)/core/tray.o $(HEADER_OBJS) $(CHOOSER_OBJS) $(CORE_OBJS)
	mkdir -p $(dir $@)
	$(CC) -shared -o $@ $^ $(GS_LIBS) $(DL_LIBS) -lpthread

# GTK 4 has no modules; GLib loads GIO modules from $GIO_EXTRA_MODULES instead.
# Every GLib program loads the stub, only a GTK 4 program loads the core.
$(GTK4_CORE): $(OBJDIR)/gtk4/gtk4.o $(HEADER_OBJS) $(CHOOSER_OBJS) $(POLLER_OBJS) $(CORE_OBJS)
	mkdir -p $(dir $@)
	$(CC) -shared -o $@ $^ $(GS_LIBS) $(DL_LIBS) -lpthread

$(GTK4_STUB): gtk4/gio-stub.c
	mkdir -p $(dir $@)
	$(CC) -std=gnu11 -Wall -Wextra -O2 -fPIC -shared -o $@ $< $(DL_LIBS)

$(OBJDIR)/qt/qt.o $(OBJDIR)/qt/filedialog.o $(OBJDIR)/qt/tray.o: qt/qt-private.h core/gad.h core/panelclient.h

$(OBJDIR)/qt/tray.o: qt/tray.c
	mkdir -p $(dir $@)
	$(CC) -std=gnu11 -Wall -Wextra -O2 -g -fPIC $(XCB_CFLAGS) -Icore -c $< -o $@

# The file panel client, Foundation only like the bridge.
$(OBJDIR)/core/panelclient.o: core/panelclient.m core/panelclient.h core/filepanel.h
	mkdir -p $(dir $@)
	$(CC) $(filter-out -MMD -MP,$(GS_FLAGS)) -fobjc-arc -Wextra -Icore -c $< -o $@

$(QT_CORE): $(OBJDIR)/qt/qt.o $(OBJDIR)/qt/filedialog.o $(OBJDIR)/qt/tray.o $(OBJDIR)/core/tray.o $(OBJDIR)/core/panelclient.o $(POLLER_OBJS) $(CORE_OBJS)
	mkdir -p $(dir $@)
	$(CC) -shared -o $@ $^ $(GS_LIBS) $(DL_LIBS) -lpthread $(XCB_LIBS)

$(OBJDIR)/core/xwindows.o: core/xwindows.c core/xwindows.h
	mkdir -p $(dir $@)
	$(CC) -std=gnu11 -Wall -Wextra -O2 -g -fPIC $(XCB_CFLAGS) -Icore -c $< -o $@

$(OBJDIR)/java/%.o: java/%.c java/menu.h java/vm.h java/chooser.h core/gad.h core/xwindows.h core/panelclient.h
	mkdir -p $(dir $@)
	$(CC) -std=gnu11 -Wall -Wextra -O2 -g -fPIC $(XCB_CFLAGS) -Icore -c $< -o $@

# The GTK look and feel of Java loads the GTK module into the same process, and
# a process has room for one class of a name.
$(OBJDIR)/java/bridge.o: core/bridge.m core/gad.h
	mkdir -p $(dir $@)
	$(CC) $(filter-out -MMD -MP,$(GS_FLAGS)) -fobjc-arc -Wextra -DGADBridge=GADJavaBridge -Icore -c $< -o $@

$(JAVA_CORE): $(OBJDIR)/java/java.o $(OBJDIR)/java/menu.o $(OBJDIR)/java/vm.o $(OBJDIR)/java/bridge.o \
		$(OBJDIR)/java/filechooser.o $(OBJDIR)/java/chooserrules.o $(OBJDIR)/core/panelclient.o \
		$(OBJDIR)/core/xwindows.o $(POLLER_OBJS) $(filter-out %/bridge.o,$(CORE_OBJS))
	mkdir -p $(dir $@)
	$(CC) -shared -o $@ $^ $(GS_LIBS) $(XCB_LIBS) $(DL_LIBS) -lpthread

$(OBJDIR)/egui/%.o: egui/%.m egui/menu.h core/gad.h core/xwindows.h
	mkdir -p $(dir $@)
	$(CC) $(filter-out -MMD -MP,$(GS_FLAGS)) -fobjc-arc -Wextra $(XCB_CFLAGS) -Icore -c $< -o $@

$(OBJDIR)/egui/portal.o: egui/portal.c core/gad.h core/panelclient.h
	mkdir -p $(dir $@)
	$(CC) -std=gnu11 -Wall -Wextra -O2 -g -fPIC -Icore -c $< -o $@

$(EGUI_CORE): $(OBJDIR)/egui/egui.o $(OBJDIR)/egui/menu.o $(OBJDIR)/egui/portal.o $(OBJDIR)/core/panelclient.o \
		$(OBJDIR)/core/xwindows.o $(POLLER_OBJS) $(CORE_OBJS)
	mkdir -p $(dir $@)
	$(CC) -shared -o $@ $^ $(GS_LIBS) $(XCB_LIBS) $(DL_LIBS) -lpthread

# Every program loads these, so they export no symbol that could take the place
# of one of the program's own.
$(EGUI_PRELOAD): egui/preload.c egui/dialogs.c core/preload.c core/preload.h
	mkdir -p $(dir $@)
	$(CC) $(PRELOAD_FLAGS) -o $@ egui/preload.c egui/dialogs.c core/preload.c $(DL_LIBS) -lpthread

$(JAVA_PRELOAD): java/preload.c core/preload.c core/preload.h
	mkdir -p $(dir $@)
	$(CC) $(PRELOAD_FLAGS) -o $@ java/preload.c core/preload.c $(DL_LIBS) -lpthread

$(OBJDIR)/tk/%.o: tk/%.c tk/menu.h tk/tcl.h core/gad.h core/panelclient.h
	mkdir -p $(dir $@)
	$(CC) -std=gnu11 -Wall -Wextra -O2 -g -fPIC $(XCB_CFLAGS) -Icore -c $< -o $@

$(TK_CORE): $(OBJDIR)/tk/tk.o $(OBJDIR)/tk/menu.o $(OBJDIR)/tk/filedialog.o $(OBJDIR)/core/panelclient.o \
		$(POLLER_OBJS) $(CORE_OBJS)
	mkdir -p $(dir $@)
	$(CC) -shared -o $@ $^ $(GS_LIBS) $(XCB_LIBS) $(DL_LIBS) -lpthread

# Exports Tcl_CreateInterp and nothing else.
$(TK_PRELOAD): tk/preload.c tk/tcl.h
	mkdir -p $(dir $@)
	$(CC) -std=gnu11 -Wall -Wextra -O2 -fPIC -fvisibility=hidden -shared -o $@ $< $(DL_LIBS)

# Qt finds the metadata of a plugin in an ELF note that has to come first, so
# the linker must not put a build id note before it.
$(OBJDIR)/platformthemes/libgad-qt6-%.so: qt/qtplugin.c qt/qt-metadata.h
	mkdir -p $(dir $@)
	$(CC) -std=gnu11 -Wall -Wextra -O2 -fPIC -shared -Wl,--build-id=none -DGAD_QT6_MINOR=$* -Iqt -o $@ $< $(DL_LIBS)

$(OBJDIR)/platformthemes/libgad-qt5.so: qt/qtplugin.c qt/qt-metadata.h
	mkdir -p $(dir $@)
	$(CC) -std=gnu11 -Wall -Wextra -O2 -fPIC -shared -Wl,--build-id=none -Iqt -o $@ $< $(DL_LIBS)

# qt/qt-metadata.h is generated by qt/tools/gen-qt-metadata.py and checked in, so
# building needs no Python; run `make metadata` after changing the script.
metadata:
	python3 qt/tools/gen-qt-metadata.py qt/qt-metadata.h

$(OBJDIR)/mock-menu-server: tests/mock-menu-server.m
	mkdir -p $(dir $@)
	$(CC) $(filter-out -MMD -MP,$(GS_FLAGS)) -o $@ $< $(GS_LIBS)

$(OBJDIR)/mock-status-server: tests/mock-status-server.m
	mkdir -p $(dir $@)
	$(CC) $(filter-out -MMD -MP,$(GS_FLAGS)) -o $@ $< $(GS_LIBS)

$(OBJDIR)/mock-filepanel-server: tests/mock-filepanel-server.m core/filepanel.h
	mkdir -p $(dir $@)
	$(CC) $(filter-out -MMD -MP,$(GS_FLAGS)) -o $@ $< $(GS_LIBS)

$(OBJDIR)/egui-app: tests/egui-app.m
	mkdir -p $(dir $@)
	$(CC) $(filter-out -MMD -MP,$(GS_FLAGS)) -fobjc-arc $(XCB_CFLAGS) -o $@ $< $(GS_LIBS) $(XCB_LIBS)

install: all
	mkdir -p $(DESTDIR)$(PREFIX)/modules $(DESTDIR)$(PREFIX)/gio/modules \
		$(DESTDIR)$(PREFIX)/platformthemes $(DESTDIR)$(PREFIX)/lib
	install -m 755 $(GTK_MODULE) $(DESTDIR)$(PREFIX)/modules/
	install -m 755 $(GTK4_STUB) $(DESTDIR)$(PREFIX)/gio/modules/
	install -m 755 $(GTK4_CORE) $(QT_CORE) $(EGUI_CORE) $(EGUI_PRELOAD) $(JAVA_CORE) $(JAVA_PRELOAD) \
		$(TK_CORE) $(TK_PRELOAD) $(DESTDIR)$(PREFIX)/lib/
	install -m 755 $(QT_STUBS) $(DESTDIR)$(PREFIX)/platformthemes/

$(OBJDIR)/client-list: tests/client-list.c
	mkdir -p $(dir $@)
	$(CC) -std=gnu11 -Wall -Wextra -O2 $(XCB_CFLAGS) -o $@ $< $(XCB_LIBS)

# Linked as Rust programs are, with the table of the C library's functions read-only.
$(OBJDIR)/rfd/photocraft: tests/rfd-app.c
	mkdir -p $(dir $@)
	$(CC) -std=gnu11 -Wall -Wextra -O2 -fPIE -pie -Wl,-z,relro,-z,now -o $@ $< $(DL_LIBS)

test: all $(OBJDIR)/mock-menu-server $(OBJDIR)/mock-status-server $(OBJDIR)/mock-filepanel-server $(OBJDIR)/egui-app $(OBJDIR)/client-list \
		$(OBJDIR)/rfd/photocraft
	$(MAKE) -C tests/Unit
	cd tests/Unit && for t in obj/t_*; do [ -x $$t ] && [ -f $$t ] && ./$$t 2>&1; done | tee obj/unit.log | grep -E "Failed|Uncaught" ; \
	  ! grep -qE "Failed|Uncaught" obj/unit.log

check: test
	tests/smoke.sh
	tests/filepanel.sh

clean:
	rm -rf $(OBJDIR)
	-$(MAKE) -C tests/Unit clean

.PHONY: all install test check clean metadata
