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

APP_NAME = SetupAssistant

SetupAssistant_OBJC_FILES = \
	SetupAssistant.m \
	SetupAssistantSteps.m \
	SAWelcomeRules.m \
	SAWorldMap.m \
	../../Keyboard/KeyboardBackend.m \
	../../Player/StreamPlayer.m

SetupAssistant_APPLICATION_ICON = SetupAssistant.png

# The land of the time zone map (Natural Earth, public domain).
SetupAssistant_RESOURCE_FILES = \
	Resources/WorldLand.txt \
	Resources/SetupAssistant.png

# Whether a keyboard with Command keys is attached, and how the Keyboard
# pane keeps that choice, are the pane's own; compiled in, as the login
# window does.
../../Keyboard/KeyboardBackend.m_FILE_FLAGS = -fobjc-arc -fobjc-arc-exceptions

# The welcome music is played by Player's engine (FFmpeg and libao), built
# from Player's own sources; it is written with manual reference counting.
../../Player/StreamPlayer.m_FILE_FLAGS = -fno-objc-arc
FFMPEG_PACKAGES = libavformat libavcodec libavutil libswresample libswscale ao

# Each language keeps its own table in its .lproj folder.
SetupAssistant_LANGUAGES = English German Japanese
SetupAssistant_LOCALIZED_RESOURCE_FILES = Localizable.strings

SetupAssistant_GUI_LIBS += -lgnustep-gui -lgnustep-base

SetupAssistant_CPPFLAGS += -Wall -Wextra -fobjc-arc -I$(shell pwd)/../AssistantFramework/GSAssistantFramework.framework/Versions/1/Headers -I$(shell pwd)/../../Keyboard -I$(shell pwd)/../../Player $(shell pkg-config --cflags $(FFMPEG_PACKAGES))
SetupAssistant_LDFLAGS += -L$(shell pwd)/../AssistantFramework/GSAssistantFramework.framework/Versions/1 -lGSAssistantFramework -Wl,-rpath,'$$ORIGIN/Frameworks/GSAssistantFramework.framework/Versions/1'
SetupAssistant_GUI_LIBS += $(shell pkg-config --libs $(FFMPEG_PACKAGES))

include $(GNUSTEP_MAKEFILES)/application.make

after-all::
	@mkdir -p $(APP_NAME).app/Frameworks
	@cp -R ../AssistantFramework/GSAssistantFramework.framework $(APP_NAME).app/Frameworks/
	@echo "Framework embedded in $(APP_NAME).app/Frameworks/"

.PHONY: custom-install custom-uninstall

install:: custom-install

custom-install: $(APP_NAME)$(EXEEXT)
	@if [ -n "$(DESTDIR)" ]; then \
		echo "Installing $(APP_NAME) to $(DESTDIR)$(GNUSTEP_SYSTEM_APPS)"; \
		mkdir -p $(DESTDIR)$(GNUSTEP_SYSTEM_APPS); \
		rm -rf $(DESTDIR)$(GNUSTEP_SYSTEM_APPS)/$(APP_NAME).app; \
		cp -R $(APP_NAME).app $(DESTDIR)$(GNUSTEP_SYSTEM_APPS)/; \
	else \
		echo "Installing $(APP_NAME) to $(GNUSTEP_SYSTEM_APPS)"; \
		mkdir -p $(GNUSTEP_SYSTEM_APPS); \
		rm -rf $(GNUSTEP_SYSTEM_APPS)/$(APP_NAME).app; \
		cp -R $(APP_NAME).app $(GNUSTEP_SYSTEM_APPS)/; \
	fi

uninstall:: custom-uninstall

custom-uninstall:
	@if [ -n "$(DESTDIR)" ]; then \
		echo "Uninstalling $(APP_NAME) from $(DESTDIR)$(GNUSTEP_SYSTEM_APPS)"; \
		rm -rf $(DESTDIR)$(GNUSTEP_SYSTEM_APPS)/$(APP_NAME).app; \
	else \
		echo "Uninstalling $(APP_NAME) from $(GNUSTEP_SYSTEM_APPS)"; \
		rm -rf $(GNUSTEP_SYSTEM_APPS)/$(APP_NAME).app; \
	fi

internal-application-install::

internal-application-uninstall::
