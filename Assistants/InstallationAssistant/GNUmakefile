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

# Application configuration
APP_NAME = InstallationAssistant
InstallationAssistant_APPLICATION_ICON = InstallationAssistant.png

# Source files
InstallationAssistant_OBJC_FILES = InstallationAssistant.m InstallationSteps.m IAISORoute.m

# Resource files
InstallationAssistant_RESOURCE_FILES = \
	Resources/installer-FreeBSD.sh \
	Resources/installer-Linux.sh \
	Resources/installer-ISO.sh \
	Resources/make-iso-disk.sh \
	Resources/update-iso-disk.sh \
	Resources/InstallationAssistant.png

# Each language keeps its own table in English.lproj and German.lproj.
InstallationAssistant_LANGUAGES = English German Japanese
InstallationAssistant_LOCALIZED_RESOURCE_FILES = Localizable.strings

# Required frameworks and libraries - use GNUstep naming
InstallationAssistant_GUI_LIBS += -lgnustep-gui -lgnustep-base

# Compiler and linker flags - embed framework in bundle
InstallationAssistant_CPPFLAGS += -Wall -Wextra -Werror -Wno-unused-parameter -O2 -I$(shell pwd)/../AssistantFramework/GSAssistantFramework.framework/Versions/1/Headers
InstallationAssistant_LDFLAGS += -L$(shell pwd)/../AssistantFramework/GSAssistantFramework.framework/Versions/1 -lGSAssistantFramework -Wl,-rpath,'$$ORIGIN/Frameworks/GSAssistantFramework.framework/Versions/1' -ldispatch

include $(GNUSTEP_MAKEFILES)/application.make

# Copy framework into app bundle after building
after-all::
	@echo "Copying GSAssistantFramework into app bundle..."
	@mkdir -p $(APP_NAME).app/Frameworks
	@# after-all runs more than once. On OpenBSD, cp cannot overwrite the
	@# already-embedded framework's symlinked Versions/Current on the second
	@# pass, so remove the prior copy first there only. Linux/FreeBSD cp handle
	@# the re-copy fine, so their behaviour is unchanged.
	@if [ "$$(uname -s)" = "OpenBSD" ]; then rm -rf $(APP_NAME).app/Frameworks/GSAssistantFramework.framework; fi
	@cp -R ../AssistantFramework/GSAssistantFramework.framework $(APP_NAME).app/Frameworks/
	@echo "Framework embedded in $(APP_NAME).app/Frameworks/"
	@echo "Making installer scripts executable..."
	@chmod +x $(APP_NAME).app/Resources/installer-FreeBSD.sh 2>/dev/null || true
	@chmod +x $(APP_NAME).app/Resources/installer-Linux.sh 2>/dev/null || true
	@chmod +x $(APP_NAME).app/Resources/installer-ISO.sh
	@echo "Installer scripts ready"


