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

GNUSTEP_SYSTEM_APPS := $(GNUSTEP_SYSTEM_APPS)/Utilities
GNUSTEP_LOCAL_APPS := $(GNUSTEP_LOCAL_APPS)/Utilities

APP_NAME = Keychain

Keychain_OBJC_FILES = \
	main.m \
	Model/KCCrypto.m \
	Model/KCSecretSession.m \
	Model/KCItem.m \
	Model/KCCollection.m \
	Model/KCKeyring.m \
	DBus/KCDBusMarshal.m \
	DBus/KCDBusConnection.m \
	DBus/KCSecretService.m \
	UI/KCUI.m \
	UI/KCPasswordPanel.m \
	UI/KCItemInspector.m \
	UI/KCItemEditor.m \
	UI/KCKeychainWindowController.m \
	UI/KCAppDelegate.m

# Generated below with the installed executable's path in it.
Keychain_APPLICATION_ICON = Keychain.png
Keychain_RESOURCE_FILES = \
	Resources/Keychain.png \
	org.freedesktop.secrets.service \
	Resources/README-dbus-activation.txt

ADDITIONAL_OBJCFLAGS += -fobjc-arc -fobjc-arc-exceptions -Wall
ADDITIONAL_INCLUDE_DIRS += -IModel -IDBus -IUI
# One call per module: a missing module must not drop the other's flags too.
ADDITIONAL_CPPFLAGS += $(shell pkg-config --cflags dbus-1)
ADDITIONAL_CPPFLAGS += $(shell pkg-config --cflags libcrypto)
ADDITIONAL_GUI_LIBS += $(shell pkg-config --libs dbus-1)
ADDITIONAL_GUI_LIBS += $(shell pkg-config --libs libcrypto)

Keychain_LANGUAGES = English Japanese
Keychain_LOCALIZED_RESOURCE_FILES = Localizable.strings

include $(GNUSTEP_MAKEFILES)/application.make

# dbus-daemon starts the app by absolute path, which depends on where
# this build installs to.
KEYCHAIN_EXEC = $(GNUSTEP_SYSTEM_APPS)/Keychain.app/Keychain

org.freedesktop.secrets.service: Resources/org.freedesktop.secrets.service.in GNUmakefile
	sed -e 's|@KEYCHAIN_EXEC@|$(KEYCHAIN_EXEC)|' $< > $@

before-all:: org.freedesktop.secrets.service

after-clean::
	rm -f org.freedesktop.secrets.service

before-install::
	mkdir -p $(GNUSTEP_APPS)
