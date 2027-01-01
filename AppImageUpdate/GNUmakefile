#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#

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

APP_NAME = Update

Update_OBJC_FILES = \
	main.m \
	AUApplication.m \
	AUUpdateController.m \
	AUUpdater.m \
	AURequest.m \
	AUUpdateSource.m \
	AUAppImage.m \
	AUZsyncHeader.m \
	AUSignature.m \
	AUHelper.m \
	AUBootChoice.m \
	AUInstaller.m \
	AUAlert.m \
	AUError.m

# The progress window, estimate, log window and tool search are those of
# Build (Libraries/CatalogTaskUI). The build tree comes first so an
# uninstalled build links the library it was built with.
ADDITIONAL_INCLUDE_DIRS += -I../Libraries/CatalogTaskUI
ADDITIONAL_LDFLAGS += -L../Libraries/CatalogTaskUI/obj
ADDITIONAL_GUI_LIBS += -lCatalogTaskUI

# The icons are those Filer shows (gershwin-filer).
ADDITIONAL_GUI_LIBS += -lGWCore
ADDITIONAL_OBJCFLAGS += -fobjc-arc -Wall -Wextra -Wno-unused-parameter

Update_APPLICATION_ICON = AppImageUpdate.png

# zsync2 lives in a helper program inside the bundle; see Helper/main.cpp.
Update_RESOURCE_FILES = \
	Resources/AppImageUpdate.png \
	Resources/English.lproj \
	Resources/German.lproj \
	Resources/Japanese.lproj \
	Helper/obj/zsync2-update

include $(GNUSTEP_MAKEFILES)/application.make

# After the include, so that these are not the default goal.
before-all::
	$(MAKE) -C Helper

after-clean::
	$(MAKE) -C Helper clean
