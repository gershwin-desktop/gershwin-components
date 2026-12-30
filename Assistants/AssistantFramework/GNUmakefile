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
	GSStepViewLayout.m \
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
	GSStepViewLayout.h \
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
# The framework's classes inherit from AppKit and Foundation classes, so its
# library has to name theirs as needed. Without that the run-time linker of
# NetBSD initializes this library before libgnustep-gui, and the Objective-C
# runtime then loses the link between a class here and its superclass there.
GSAssistantFramework_LIBRARIES_DEPEND_UPON += $(GUI_LIBS) $(FND_LIBS) $(OBJC_LIBS)

# Compiler and linker flags
GSAssistantFramework_CPPFLAGS += -Wall -Wextra -fobjc-arc -Werror -Wno-unused-parameter -O2 -I/usr/include
GSAssistantFramework_LDFLAGS += -ldispatch -lX11 -lutil

# Installation directory.  An empty GNUSTEP_SYSTEM_LIBRARY (a broken
# GNUstep environment under sudo) would make this /Frameworks, and the
# install would scatter the framework and its links over /.
ifeq ($(filter /%,$(GNUSTEP_SYSTEM_LIBRARY)),)
 $(error GNUSTEP_SYSTEM_LIBRARY is "$(GNUSTEP_SYSTEM_LIBRARY)", not an absolute path; source GNUstep.sh or use sudo -E)
endif
FRAMEWORK_INSTALL_DIR = $(GNUSTEP_SYSTEM_LIBRARY)/Frameworks

include $(GNUSTEP_MAKEFILES)/framework.make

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

