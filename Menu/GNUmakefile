GNUSTEP_INSTALLATION_DOMAIN = SYSTEM
# sudo drops GNUSTEP_MAKEFILES and the PATH to the GNUstep tools.
ifeq ($(GNUSTEP_MAKEFILES),)
 export PATH := $(PATH):/System/Library/Tools
 GNUSTEP_MAKEFILES := $(shell gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null || /System/Library/Tools/gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null)
endif
ifeq ($(GNUSTEP_MAKEFILES),)
 GNUSTEP_MAKEFILES := /System/Library/Makefiles
endif
export GNUSTEP_MAKEFILES
include $(GNUSTEP_MAKEFILES)/common.make

PACKAGE_NAME = Menu
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM
VERSION = 1.0
APP_NAME = Menu

# Ensure internal GNUstep install uses the canonical CoreServices path.
# This sets APP_INSTALL_DIR in $(GNUSTEP_MAKEFILES)/Instance/application.make
Menu_INSTALL_DIR = /System/Library/CoreServices/Applications

# App info
Menu_APPLICATION_ICON = Menu.png
Menu_PRINCIPAL_CLASS = MenuApplication

# Source files
Menu_OBJC_FILES = \
	main.m \
	MenuApplication.m \
	MenuController.m \
	MenuProfiler.m \
	MenuBarView.m \
	CustomMenuPanel.m \
	AppMenuWidget.m \
	MenuProtocolManager.m \
	CrashHandler.m \
	GNUStepMenuImporter.m \
	DBusMenuImporter.m \
	GTKMenuImporter.m \
	DBusMenuParser.m \
	DBusMenuLayout.m \
	MenuContentsMatch.m \
	MenuFocusReturn.m \
	MenuPowerKey.m \
	MenuPushGate.m \
	MenuExtraEnabledPreference.m \
	MenuTerminationSignals.m \
	MenuWindowMemory.m \
	ActionSearchFocus.m \
	ActionSearchBox.m \
	ActionSearchRules.m \
	MenuDBusWakeups.m \
	MenuTrackingKeyboard.m \
	MenuItemSubmenuSwizzle.m \
	GTKMenuParser.m \
	DBusMenuShortcutParser.m \
	MenuShortcutItems.m \
	GNUStepMenuActionHandler.m \
	DBusMenuActionHandler.m \
	GTKActionHandler.m \
	GTKActionTarget.m \
	MenuQuitController.m \
	MenuQuitPolicy.m \
	MenuDesktopEntryNames.m \
	MenuInfoSubmenu.m \
	MenuProcessLiveness.m \
	MenuDOWorker.m \
	MenuApplicationActivation.m \
	MenuLaunch.m \
	MenuTransientOwner.m \
	MenuBarStateMachine.m \
	MenuItemsFolder.m \
	DBusSubmenuManager.m \
	GTKSubmenuManager.m \
	DBusConnection.m \
	MenuUtils.m \
	MenuInstanceTakeover.m \
	MenuXErrorTrap.m \
	MenuKeycodes.m \
	MenuInspector.m \
	MenuBarLayout.m \
	MenuBarGeometry.m \
	PrimaryMonitor.m \
	MenuWindowWatchdog.m \
	X11ShortcutManager.m \
	RoundedCornersView.m \
	ActionSearch.m \
	SystemActions.m \
	RunningApplicationList.m \
	ProcessHogMonitor.m \
	../Processes/ProcessSampler.m \
	../Processes/ProcessInfo.m \
	../Processes/ProcessHealth.m \
	ForceQuitPanel.m \
	MenuCloseKey.m \
	AboutComputerInfo.m \
	AboutComputerPanel.m \
	MenuExtraManager.m \
	GSExtrasMenuView.m \
	GSMenuExtraContext.m \
	GSMenuExtraBundle.m \
	GSMenuExtraInstance.m \
	MenuExtrasPrefPanel.m \
	WindowMonitor.m \
	WindowSwitchContext.m \
	BacklightBackend.m \
	SysfsBacklightBackend.m \
	FreeBSDBacklightBackend.m \
	WsconsBacklightBackend.m \
	MediaKeyController.m \
	MPRISMediaController.m \
	MediaHub.m \
	TintedMenuItemCell.m

# The status items (PLAN.md "Status items" part 2) are shown by the host
# MenuNext shows them with, compiled from the rewrite so both Menus run the
# same code, over libStatusBar (the library built in this tree when there
# is one, as MenuNext links it).
REWRITE = ../rewrite/Menu/Sources
STATUSBAR = ../Libraries/StatusBar
Menu_OBJC_FILES += \
	MenuStatusItemsBar.m \
	$(REWRITE)/StatusItems/MBStatusItemsHost.m \
	$(REWRITE)/StatusItems/MBStatusItemsLayout.m \
	$(REWRITE)/BarUI/MBBarMenuView.m \
	$(REWRITE)/Model/MBMenuNode.m

# Header files
Menu_HEADER_FILES = \
	MenuRunLoopModes.h \
	MenuApplication.h \
	MenuController.h \
	MenuProfiler.h \
	MenuBarView.h \
	CustomMenuPanel.h \
	AppMenuWidget.h \
	MenuProtocolManager.h \
	CrashHandler.h \
	GNUStepMenuIPC.h \
	GNUStepMenuImporter.h \
	DBusMenuImporter.h \
	GTKMenuImporter.h \
	DBusMenuParser.h \
	DBusMenuLayout.h \
	MenuContentsMatch.h \
	MenuFocusReturn.h \
	MenuPowerKey.h \
	MenuPushGate.h \
	MenuExtraEnabledPreference.h \
	MenuTerminationSignals.h \
	MenuWindowMemory.h \
	ActionSearchFocus.h \
	ActionSearchBox.h \
	ActionSearchRules.h \
	MenuLaunch.h \
	MenuDBusWakeups.h \
	MenuTrackingKeyboard.h \
	GTKMenuParser.h \
	DBusMenuShortcutParser.h \
	GNUStepMenuActionHandler.h \
	DBusMenuActionHandler.h \
	GTKActionHandler.h \
	DBusSubmenuManager.h \
	GTKSubmenuManager.h \
	DBusConnection.h \
	MenuUtils.h \
	MenuInstanceTakeover.h \
	MenuWindowWatchdog.h \
	X11ShortcutManager.h \
	RoundedCornersView.h \
	ActionSearch.h \
	SystemActions.h \
	RunningApplicationList.h \
	ProcessHogMonitor.h \
	ForceQuitPanel.h \
	MenuCloseKey.h \
	AboutComputerInfo.h \
	AboutComputerPanel.h \
	GSMenuExtra.h \
	GSMenuExtraContext.h \
	GSMenuExtraBundle.h \
	GSMenuExtraInstance.h \
	MenuExtrasPrefPanel.h \
	MenuExtraManager.h \
	WindowMonitor.h \
	WindowSwitchContext.h \
	BacklightBackend.h \
	SysfsBacklightBackend.h \
	FreeBSDBacklightBackend.h \
	WsconsBacklightBackend.h \
	MediaKeyController.h \
	MPRISMediaController.h \
	MediaHub.h \
	TintedMenuItemCell.h \
	MenuStatusItemsBar.h

# Resources.  The menu extra glyphs are rendered from Resources/Icons/<name>.svg
# at build time (see the rules after application.make).
MENU_ICONS = \
	battery \
	battery-medium \
	battery-low \
	battery-charged \
	battery-charging \
	volume-high \
	volume-medium \
	volume-low \
	volume-muted \
	wlan \
	wlan-good \
	wlan-ok \
	wlan-weak \
	wlan-disabled \
	wlan-off \
	brightness \
	clock \
	cpu \
	ram \
	build-failed \
	build-unknown \
	build-running \
	build-passed \
	wlan-locked \
	wlan-good-locked \
	wlan-ok-locked \
	wlan-weak-locked \
	media-play \
	media-pause \
	media-stop \
	media-next \
	media-previous \
	bluetooth \
	bluetooth-off \
	bluetooth-disabled \
	bluetooth-connected
ICON_OUT_DIR = obj/Icons
ICON_TIFFS = $(foreach i,$(MENU_ICONS),$(ICON_OUT_DIR)/$(i).tiff)
Menu_RESOURCE_FILES = Menu.png $(ICON_TIFFS)
Menu_LANGUAGES = English German Japanese
Menu_LOCALIZED_RESOURCE_FILES = Localizable.strings

# Libraries and frameworks - configured by configure script
DBUS_LIBS = -ldbus-1
Menu_TOOL_LIBS += $(DBUS_LIBS) -lXrandr -lX11
Menu_GUI_LIBS += -L/System/Library/Libraries -lgnustep-gui -lgnustep-base -lobjc -ldispatch -lSoundBackend -lNetworkBackend -lEnergyBackend -lStatusBar
# Ahead of the domains' folders, so an installed older libStatusBar is not
# the one linked.
Menu_LDFLAGS += $(if $(wildcard $(STATUSBAR)/obj/libStatusBar.so),-L$(STATUSBAR)/obj)
Menu_LDFLAGS += -Wl,--export-dynamic -L/System/Library/Libraries -Wl,-rpath,/System/Library/Libraries -Wl,--no-as-needed

# Compiler flags - Force use of /System GNUstep and objc2 with ARC

# Platform-specific flags for Linux and BSD - configured by configure script
UNAME_S := $(shell uname -s)
DBUS_CFLAGS := $(shell pkg-config --cflags dbus-1 2>/dev/null || echo "-I/usr/include/dbus-1.0 -I/usr/lib/dbus-1.0/include")
ifeq ($(UNAME_S),Linux)
	ADDITIONAL_OBJCFLAGS = -Wall -Wextra -O2 -fobjc-runtime=gnustep-2.0 -fobjc-arc -Wno-unused-parameter -D_GNU_SOURCE -I.
	ADDITIONAL_CPPFLAGS = $(DBUS_CFLAGS)
endif
ifeq ($(UNAME_S),FreeBSD)
	ADDITIONAL_OBJCFLAGS = -Wall -Wextra -O2 -fobjc-runtime=gnustep-2.0 -fobjc-arc -Wno-unused-parameter -D_BSD_SOURCE -I.
	ADDITIONAL_CPPFLAGS = $(DBUS_CFLAGS)
	Menu_TOOL_LIBS += -lexecinfo -lintl
endif
ifeq ($(UNAME_S),NextBSD)
	ADDITIONAL_OBJCFLAGS = -Wall -Wextra -O2 -fobjc-runtime=gnustep-2.0 -fobjc-arc -Wno-unused-parameter -D_BSD_SOURCE -I.
	ADDITIONAL_CPPFLAGS = $(DBUS_CFLAGS)
	Menu_TOOL_LIBS += -lexecinfo -lintl
	Menu_GUI_LIBS += -L/usr/lib/system
	Menu_LDFLAGS += -Wl,-rpath,/usr/lib/system
endif
ifeq ($(UNAME_S),OpenBSD)
	ADDITIONAL_OBJCFLAGS = -Wall -Wextra -O2 -fobjc-runtime=gnustep-2.0 -fobjc-arc -Wno-unused-parameter -D_BSD_SOURCE -I.
	ADDITIONAL_CPPFLAGS = $(DBUS_CFLAGS)
	Menu_TOOL_LIBS += -L/usr/local/lib -lexecinfo -lintl
	Menu_GUI_LIBS += -lc++abi
endif

# Profiling: build with  make PROFILE=1  to enable CPU instrumentation.
# When enabled, a summary is printed every 10s and on SIGUSR1.
ifeq ($(PROFILE),1)
ADDITIONAL_OBJCFLAGS += -DMENU_PROFILING=1
endif

# The Force Quit panel reads the process table with the sampler the Processes
# application is built from, so there is one reader.  Those sources spell ARC
# as GS_WITH_ARC; the flags are keyed by the path exactly as listed above.
../Processes/ProcessSampler.m_FILE_FLAGS += -DGS_WITH_ARC=1
../Processes/ProcessInfo.m_FILE_FLAGS += -DGS_WITH_ARC=1
../Processes/ProcessHealth.m_FILE_FLAGS += -DGS_WITH_ARC=1

ADDITIONAL_OBJCFLAGS += -I$(REWRITE)/StatusItems -I$(REWRITE)/BarUI -I$(REWRITE)/Model -I$(STATUSBAR)
ADDITIONAL_OBJCFLAGS += -I../Processes -I../Sound -I../Network -I../Energy -I../MediaRemote -I/System/Library/Headers/SoundBackend -I/System/Library/Headers/NetworkBackend -I/System/Library/Headers/EnergyBackend
# --as-needed avoids unnecessary libm dependency (needed on FreeBSD)
ADDITIONAL_LDFLAGS = $(shell ld --help 2>/dev/null | grep -q -- '--as-needed' && echo '-Wl,--as-needed' || echo '')
AS_NEEDED_FLAG = $(shell ld --help 2>/dev/null | grep -q -- '--as-needed' && echo 'ADDITIONAL_LDFLAGS=-Wl,--as-needed' || echo '')

# ── libdbus, and the menu extras that need it ─────────────────────────────
# Menu's own bus connection needs libdbus, and configure will not write a
# makefile without it.  The MediaExtra and the NotificationsExtra are a
# separate matter: one steers media players over MPRIS2, the other serves
# org.freedesktop.Notifications, so where libdbus is not there they have
# nothing to talk over, and they are left out of the build and out of the
# installation instead of failing either.
#
# The answer comes from has-libdbus.sh, which compiles a program using both
# the header and the library rather than trusting pkg-config to be there.
# That matters because being wrong in the "no" direction costs the extra
# silently: it drops out of both lists below, so it is neither built nor
# installed and nothing says so.  An install run from the top of the tree
# runs under sudo, which may not have pkg-config on its path at all, and the
# hard-coded include path a fallback would need is not the same on every
# system - so the probe asks pkg-config, then the flags already worked out
# here, then looks for the header where it actually is.  Run it with -v to
# hear which of those it settled on.
HAVE_LIBDBUS := $(shell CC="$(CC)" sh has-libdbus.sh "$(DBUS_CFLAGS) $(DBUS_LIBS)" 2>/dev/null)

# Every menu extra that Menu builds, and the bundle each one leaves behind,
# in one place so that the two lists cannot disagree about what there is.
MENU_EXTRA_DIRS = ClockExtra BatteryExtra CPUExtra RAMExtra WLANExtra SoundExtra BrightnessExtra BuildMonitorExtra KeyboardExtra BluetoothExtra
MENU_EXTRA_BUNDLES = ClockExtra/Clock BatteryExtra/Battery CPUExtra/CPU RAMExtra/RAM \
	WLANExtra/WLAN SoundExtra/Sound BrightnessExtra/Brightness BuildMonitorExtra/BuildMonitor KeyboardExtra/Keyboard BluetoothExtra/Bluetooth
ifeq ($(HAVE_LIBDBUS),yes)
MENU_EXTRA_DIRS += MediaExtra NotificationsExtra
MENU_EXTRA_BUNDLES += MediaExtra/Media NotificationsExtra/Notifications
endif

# Canonical install location for Menu.app
INSTALL_APPS_DIR = /System/Library/CoreServices/Applications

include $(GNUSTEP_MAKEFILES)/application.make

# The SVGs are drawn on the 18px menu extra grid and must be rendered 1:1;
# any resampling blurs their pixel-aligned edges.  Each TIFF carries an 18px
# 72 dpi page and a 36px 144 dpi page so NSImage picks a sharp bitmap at
# GSScaleFactor 1 and 2.  svgconvert (built from svgconvert/ in
# gershwin-components) renders the pages; it only writes PNG, so the small
# tiffpages tool in Tools/ joins them, as no external image converter may be
# used by the build.  A missing svgconvert is a hard error, there is no
# fallback image.  Defined after application.make so these rules do not
# become the default goal.
SVGCONVERT := $(shell command -v svgconvert 2>/dev/null || { test -x /System/Library/Tools/svgconvert && echo /System/Library/Tools/svgconvert; })
TIFFPAGES = Tools/tiffpages/obj/tiffpages

$(TIFFPAGES): Tools/tiffpages/main.m Tools/tiffpages/GNUmakefile
	@(cd Tools/tiffpages && GNUSTEP_MAKEFILES=$(GNUSTEP_MAKEFILES) MAKEFLAGS= $(MAKE) all)

$(ICON_OUT_DIR)/%.tiff: Resources/Icons/%.svg $(TIFFPAGES)
	@test -n "$(SVGCONVERT)" || { echo "error: svgconvert not found in PATH or /System/Library/Tools; Menu renders its icons with it (build and install svgconvert/ from gershwin-components first)" >&2; exit 1; }
	@mkdir -p $(ICON_OUT_DIR)
	@$(SVGCONVERT) -background none $< -resize 18x18! $@.1x.png
	@$(SVGCONVERT) -background none $< -resize 36x36! $@.2x.png
	@$(TIFFPAGES) $@ $@.1x.png 72 $@.2x.png 144
	@rm -f $@.1x.png $@.2x.png

before-all:: $(ICON_TIFFS)

after-clean::
	@(cd Tools/tiffpages && GNUSTEP_MAKEFILES=$(GNUSTEP_MAKEFILES) MAKEFLAGS= $(MAKE) clean)

# Build standalone .gsmenuextra bundles after main app is compiled.
# This runs inside Menu's own nested build, whose GNUSTEP_TYPE/INSTANCE/
# OPERATION overrides ride along in MAKEFLAGS.  Handed to an extra's makefile
# they say "you are building the Menu application", so it defines no `all`
# target and every extra was skipped - invisibly, because stderr was thrown
# away.  MAKEFLAGS= gives each sub-make a clean slate.  The install target
# below needs the same thing: an install started from the top of the tree is
# a deeper nest again, and an extra skipped there is not built and not
# installed, which is how the Media extra went missing from an install.
after-Menu-all::
	@echo "Building standalone menu extra bundles..."
	@for d in $(MENU_EXTRA_DIRS); do \
		(cd MenuExtras/$$d && GNUSTEP_MAKEFILES=$(GNUSTEP_MAKEFILES) MAKEFLAGS= $(MAKE) $(AS_NEEDED_FLAG) all) || echo "  ($$d skipped - see the errors above)"; \
	done
	@(cd MenuExtras/WLANExtra/wlanauth && GNUSTEP_MAKEFILES=$(GNUSTEP_MAKEFILES) MAKEFLAGS= $(MAKE) all || echo "  (wlanauth skipped)")
	@echo "Building the toolkit modules (GTK, Qt)..."
	@(cd ToolkitModules && MAKEFLAGS= $(MAKE) all) || echo "  (toolkit modules skipped - see the errors above)"
	@cp MenuExtras/WLANExtra/wlanauth/obj/wlanauth Resources/ 2>/dev/null || true
	@echo "Done building bundles."

# A running Menu has the installed binaries of itself and of every extra
# mapped, and cp rewrites an existing file in place, which crashed Menu on
# every install.  The new copy is therefore built under another name and
# renamed into place: the old files live on unchanged until Menu restarts,
# and the bundle path is missing only between two renames, far shorter than
# the extras rescan interval.
replace_installed_bundle = rm -rf "$(2).new" "$(2).old" && cp -R "$(1)" "$(2).new" && \
	{ if [ -e "$(2)" ]; then mv "$(2)" "$(2).old"; fi; } && \
	mv "$(2).new" "$(2)" && rm -rf "$(2).old"

# Custom install target that completely overrides built-in behavior
.PHONY: custom-install custom-uninstall

install:: custom-install

custom-install: $(APP_NAME).app
	@echo "Building menu extra bundles..."
	@for d in $(MENU_EXTRA_DIRS); do \
		(cd MenuExtras/$$d && GNUSTEP_MAKEFILES=$(GNUSTEP_MAKEFILES) MAKEFLAGS= $(MAKE) $(AS_NEEDED_FLAG) all) || exit 1; \
	done
	@(cd MenuExtras/WLANExtra/wlanauth && GNUSTEP_MAKEFILES=$(GNUSTEP_MAKEFILES) $(MAKE) all)
	@if [ -f MenuExtras/WLANExtra/wlanauth/obj/wlanauth ]; then \
		cp MenuExtras/WLANExtra/wlanauth/obj/wlanauth $(APP_NAME).app/Resources/; \
	fi
	@echo "Menu extra bundles built successfully"
	@echo "Installing $(APP_NAME) to $(DESTDIR)$(INSTALL_APPS_DIR)"
	@rm -rf $(DESTDIR)/System/Applications/$(APP_NAME).app $(DESTDIR)/System/CoreServices/Applications/$(APP_NAME).app
	@mkdir -p $(APP_NAME).app/Resources $(DESTDIR)$(INSTALL_APPS_DIR) $(DESTDIR)/System/Library/MenuExtras
	@cp Menu.png $(APP_NAME).app/Resources/
	@$(call replace_installed_bundle,$(APP_NAME).app,$(DESTDIR)$(INSTALL_APPS_DIR)/$(APP_NAME).app)
	@echo "Installing the toolkit modules (GTK, Qt)..."
	@(cd ToolkitModules && MAKEFLAGS= $(MAKE) all) && \
		(cd ToolkitModules && MAKEFLAGS= $(MAKE) install DESTDIR=$(DESTDIR)) || exit 1
	@echo "Installing menu extra bundles..."
	@for d in $(MENU_EXTRA_BUNDLES); do \
		$(call replace_installed_bundle,MenuExtras/$$d.gsmenuextra,$(DESTDIR)/System/Library/MenuExtras/$$(basename $$d).gsmenuextra) || exit 1; \
	done
# Override uninstall target to properly support DESTDIR and PREFIX
uninstall:: custom-uninstall

custom-uninstall:
	@rm -rf $(DESTDIR)/System/Library/Libraries/appmenu-do
	@if [ -n "$(DESTDIR)" ]; then \
		echo "Uninstalling $(APP_NAME) from $(DESTDIR)$(INSTALL_APPS_DIR)"; \
		rm -rf $(DESTDIR)$(INSTALL_APPS_DIR)/$(APP_NAME).app; \
	else \
		echo "Uninstalling $(APP_NAME) from $(INSTALL_APPS_DIR)"; \
		rm -rf $(INSTALL_APPS_DIR)/$(APP_NAME).app; \
	fi
