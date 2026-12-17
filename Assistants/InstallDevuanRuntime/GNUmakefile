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

# Application information
APP_NAME = InstallDevuanRuntime
VERSION = 1.0

# Source files
InstallDevuanRuntime_OBJC_FILES = \
	main.m \
	DRIController.m \
	DRIDownloader.m \
	DRIGitHubAPI.m \
	DRIInstaller.m \
	DRIIntroStep.m \
	DRIImageSelectionStep.m \
	DRIConfirmationStep.m \
	DRIInstallationStep.m \
	DRICompletionStep.m \
	DRINextBSDLinuxSetup.m \
	DRINextBSDOptionsStep.m

# Resource files
InstallDevuanRuntime_RESOURCE_FILES = \
	Resources/debian \
	Resources/install-debian-runtime.png \
	Resources/Background.png

# Each language keeps its own table in English.lproj and German.lproj.
InstallDevuanRuntime_LANGUAGES = English German
InstallDevuanRuntime_LOCALIZED_RESOURCE_FILES = Localizable.strings

# Required frameworks and libraries - use GNUstep naming (copy from working assistant)
InstallDevuanRuntime_GUI_LIBS += -lgnustep-gui -lgnustep-base

# Compiler and linker flags - embed framework in bundle
InstallDevuanRuntime_CPPFLAGS += -Wall -Wextra -I$(shell pwd)/../AssistantFramework/GSAssistantFramework.framework/Versions/1/Headers
InstallDevuanRuntime_LDFLAGS += -L$(shell pwd)/../AssistantFramework/GSAssistantFramework.framework/Versions/1 -lGSAssistantFramework -Wl,-rpath,'$$ORIGIN/Frameworks/GSAssistantFramework.framework/Versions/1'
InstallDevuanRuntime_LDFLAGS += -ldispatch

include $(GNUSTEP_MAKEFILES)/application.make

# Copy framework into app bundle after building
after-all::
	@echo "Copying GSAssistantFramework into app bundle..."
	@mkdir -p $(APP_NAME).app/Frameworks
	@cp -R ../AssistantFramework/GSAssistantFramework.framework $(APP_NAME).app/Frameworks/
	@echo "Framework embedded in $(APP_NAME).app/Frameworks/"

# Post-installation tasks
after-install::
	@echo "Install Devuan Runtime has been installed successfully."

clean::
	@echo "Cleaning InstallDevuanRuntime..."

