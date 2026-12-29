# GNUmakefile for LoginWindow GNUstep Application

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
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM
GNUSTEP_APPS = $(GNUSTEP_SYSTEM_SERVICES)

APP_NAME = LoginWindow
VERSION = 1.0

LoginWindow_OBJC_FILES = \
    LoginWindow_main.m \
    LoginWindow.m \
    LoginWindowPAM.m \
    KeyboardManager.m \
    LWLanguageNames.m \
    LWAutoLogin.m \
    LWLoginDaemons.m \
    LWLocalLogin.m \
    LWCJKFont.m \
    LWCJKFontInstaller.m \
    LWConsoleSession.m \
    LWDisplayScale.m \
    ../Display/DisplaySystemDefaults.m \
    ../Display/DisplayScaleHeuristic.m \
    ../Assistants/AssistantFramework/KeyboardConfiguration.m \
    ../Keyboard/KeyboardBackend.m

# The system-wide scale file and the scale heuristic are the Display pane's
# own Foundation-only sources, so LoginWindow, displayconfig and the pane can
# never disagree about them.
ADDITIONAL_INCLUDE_DIRS += -I../Display

# The keyboard detection is the assistant framework's, compiled in rather
# than linked so that the login screen does not depend on an installed
# framework; both then detect the same layout.
ADDITIONAL_INCLUDE_DIRS += -I../Assistants/AssistantFramework

# Whether a keyboard with Command keys is attached is the Keyboard pane's
# own check, compiled in for the same reason; it is written for ARC.
ADDITIONAL_INCLUDE_DIRS += -I../Keyboard
../Keyboard/KeyboardBackend.m_FILE_FLAGS = -fobjc-arc -fobjc-arc-exceptions

LoginWindow_RESOURCE_FILES = \
    Resources/English.lproj \
    Resources/German.lproj \
    Resources/French.lproj \
    Resources/Spanish.lproj \
    Resources/SarasaGothic-OFL.txt

LoginWindow_PRINCIPAL_CLASS = LoginWindow

# Additional libraries
# Ensure we search /usr/local/lib (FreeBSD ports) for libXau
LoginWindow_LDFLAGS += -L/usr/local/lib -lpam -lutil -lX11 -lXrandr -lXau

# Installation directories
INSTALL_APPS_DIR = $(GNUSTEP_SYSTEM_LIBRARY)/CoreServices/Applications

include $(GNUSTEP_MAKEFILES)/application.make

# Install target
install:: all
	@echo "Installing LoginWindow.app..."
	@if [ -n "$(DESTDIR)" ]; then \
		echo "Installing to $(DESTDIR)$(INSTALL_APPS_DIR)"; \
		/System/Library/Makefiles/mkinstalldirs "$(DESTDIR)$(INSTALL_APPS_DIR)"; \
		(cd .; tar chfX - /System/Library/Makefiles/tar-exclude-list $(APP_NAME).app) | (cd "$(DESTDIR)$(INSTALL_APPS_DIR)"; tar xf -); \
	else \
		echo "Installing to $(INSTALL_APPS_DIR)"; \
		/System/Library/Makefiles/mkinstalldirs "$(INSTALL_APPS_DIR)"; \
		(cd .; tar chfX - /System/Library/Makefiles/tar-exclude-list $(APP_NAME).app) | sh -c 'cd "$(INSTALL_APPS_DIR)" && tar xf -'; \
	fi
	@echo "Installing service script..."
	@if [ -n "$(DESTDIR)" ]; then \
		echo "Installing to $(DESTDIR)/usr/local/etc/rc.d/loginwindow (staged install)"; \
		mkdir -p $(DESTDIR)/usr/local/etc/rc.d; \
		install -m 555 loginwindow $(DESTDIR)/usr/local/etc/rc.d/loginwindow; \
	elif [ -e /bin/nextbsd-version ]; then \
		echo "NextBSD starts LoginWindow from launchd, which never reads rc.d; skipping service script."; \
	elif [ -d "/usr/local/etc/rc.d" ]; then \
		echo "Installing to /usr/local/etc/rc.d/loginwindow (FreeBSD rc.d)"; \
		install -m 555 loginwindow /usr/local/etc/rc.d/loginwindow; \
	elif command -v systemctl >/dev/null 2>&1; then \
		echo "Installing loginwindow.service (systemd)"; \
		install -m 644 loginwindow.service /etc/systemd/system/loginwindow.service; \
	elif [ -d /etc/init.d ]; then \
		echo "Installing loginwindow init script (sysvinit)"; \
		install -m 755 loginwindow.init /etc/init.d/loginwindow; \
	else \
		echo "No supported init system detected, skipping service install."; \
	fi
	@echo "Note: PAM configuration will be auto-generated to enable X11 authorization"
	@echo "Installation complete."

# NextBSD: lw-displaywait (DisplayWait/), which LoginWindow runs to wait for
# the display by IOKit notification before it starts Xorg. Built only where
# NextBSD's IOKit is, as Workspace's gw-diskarb.
ifneq ($(wildcard /usr/include/IOKit/IOKitLib.h),)
after-all::
	$(MAKE) -C DisplayWait

install::
	$(MAKE) -C DisplayWait install

after-clean::
	$(MAKE) -C DisplayWait clean
endif

# Uninstall target
uninstall::
	@echo "Removing LoginWindow from $(INSTALL_APPS_DIR)..."
	rm -rf $(INSTALL_APPS_DIR)/$(APP_NAME).app
	@echo "Uninstallation complete."

# Override built-in install targets to do nothing
$(APP_NAME).install.application.variables::
	@true

shared-instance-application-install::
	@true

internal-application-install::
	@true

.PHONY: install uninstall

