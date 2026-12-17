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

# Framework configuration
FRAMEWORK_NAME = GSAssistantFramework
VERSION = 1.0

# Source files
GSAssistantFramework_OBJC_FILES = \
	GSAssistantWindow.m \
	GSAssistantSteps.m \
	GSAssistantUtilities.m \
	GSNetworkUtilities.m \
	GSDiskUtilities.m \
	GSSelectionStep.m \
	GSEnhancedProgressStep.m \
	GSStepBulletView.m \
	GSAccountCreationStep.m \
	GSLocaleHelper.m \
	KeyboardConfiguration.m \
	KeyboardManager.m

# Header files to install
GSAssistantFramework_HEADER_FILES = \
	GSAssistantFramework.h \
	GSAssistantUtilities.h \
	GSNetworkUtilities.h \
	GSDiskUtilities.h \
	GSSelectionStep.h \
	GSEnhancedProgressStep.h \
	GSStepBulletView.h \
	GSAccountCreationStep.h \
	GSLocaleHelper.h \
	KeyboardManager.h \
	AppearanceMetrics.h

# Headers that should be included in the framework headers
GSAssistantFramework_HEADER_FILES_INSTALL_DIR = GSAssistantFramework

# Resource files to include in the framework.
GSAssistantFramework_RESOURCE_FILES = \
	Resources/Background.png \
	Resources/check.png \
	Resources/cross.png

# The framework's own texts.  They have to be part of the framework wrapper
# itself: its code looks every text up in its own bundle (see
# GSAssistantLocalization.h), never in the application's.
GSAssistantFramework_LANGUAGES = English German Japanese
GSAssistantFramework_LOCALIZED_RESOURCE_FILES = Localizable.strings

# Required frameworks and libraries
GSAssistantFramework_FRAMEWORKS_DEPEND_UPON = AppKit Foundation

# Compiler and linker flags
GSAssistantFramework_CPPFLAGS += -Wall -Wextra -fobjc-arc -Werror -Wno-unused-parameter -O2 -I/usr/include
GSAssistantFramework_LDFLAGS += -ldispatch -lX11 -lutil

# Installation directory
FRAMEWORK_INSTALL_DIR = $(GNUSTEP_SYSTEM_LIBRARY)/Frameworks

include $(GNUSTEP_MAKEFILES)/framework.make

# Custom install target that completely overrides built-in behavior.  The
# localized tables are inside the built wrapper, so the copy carries them.
.PHONY: custom-install custom-uninstall

install:: custom-install

# A framework bundle contains symlinks (Versions/Current, Resources, Headers).
# Copying over an existing install makes cp descend into those symlinked
# directories: GNU cp replaces the link, but BSD cp refuses with
#   "cannot overwrite directory ... with non-directory"
# which broke reinstalls on OpenBSD. Remove the old bundle first so the copy
# always lands on a clean target.
custom-install: $(FRAMEWORK_NAME).framework
	@if [ -n "$(DESTDIR)" ]; then \
		echo "Installing $(FRAMEWORK_NAME) to $(DESTDIR)$(FRAMEWORK_INSTALL_DIR)"; \
		mkdir -p $(DESTDIR)$(FRAMEWORK_INSTALL_DIR); \
		rm -rf $(DESTDIR)$(FRAMEWORK_INSTALL_DIR)/$(FRAMEWORK_NAME).framework; \
		cp -R $(FRAMEWORK_NAME).framework $(DESTDIR)$(FRAMEWORK_INSTALL_DIR)/; \
	else \
		echo "Installing $(FRAMEWORK_NAME) to $(FRAMEWORK_INSTALL_DIR)"; \
		mkdir -p $(FRAMEWORK_INSTALL_DIR); \
		rm -rf $(FRAMEWORK_INSTALL_DIR)/$(FRAMEWORK_NAME).framework; \
		cp -R $(FRAMEWORK_NAME).framework $(FRAMEWORK_INSTALL_DIR)/; \
	fi

# Override uninstall target to properly support DESTDIR
uninstall:: custom-uninstall

custom-uninstall:
	@if [ -n "$(DESTDIR)" ]; then \
		echo "Uninstalling $(FRAMEWORK_NAME) from $(DESTDIR)$(FRAMEWORK_INSTALL_DIR)"; \
		rm -rf $(DESTDIR)$(FRAMEWORK_INSTALL_DIR)/$(FRAMEWORK_NAME).framework; \
	else \
		echo "Uninstalling $(FRAMEWORK_NAME) from $(FRAMEWORK_INSTALL_DIR)"; \
		rm -rf $(FRAMEWORK_INSTALL_DIR)/$(FRAMEWORK_NAME).framework; \
	fi

# Override built-in install targets to do nothing
internal-framework-install::
	@true

shared-instance-framework-install::
	@true

# Development helpers
debug:
	@echo "Framework files:"
	@echo "  Source files: $(GSAssistantFramework_OBJC_FILES)"
	@echo "  Header files: $(GSAssistantFramework_HEADER_FILES)"
	@echo "  Install dir: $(FRAMEWORK_INSTALL_DIR)"
	@echo "  DESTDIR: $(DESTDIR)"

clean::
	@echo "Cleaning $(FRAMEWORK_NAME)..."
	rm -rf $(FRAMEWORK_NAME).framework
	rm -rf obj
	rm -rf derived_src

# Test target
test: TestNewLayout
	@echo "Running layout test..."
	@echo "Note: Run './obj/TestNewLayout' to test both layout styles"

