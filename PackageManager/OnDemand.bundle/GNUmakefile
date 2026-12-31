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

BUNDLE_NAME = OnDemand
BUNDLE_EXTENSION = .bundle

OnDemand_OBJC_FILES = OnDemand.m
OnDemand_HEADER_FILES = OnDemand.h

OnDemand_PRINCIPAL_CLASS = OnDemand

OnDemand_LIBS = -lgnustep-gui -lgnustep-base -lobjc
ADDITIONAL_LDFLAGS = -L/System/Library/Frameworks/PackageManager.framework/Versions/1 -lPackageManager
ADDITIONAL_LDFLAGS += -Wl,-rpath,/System/Library/Frameworks/PackageManager.framework/Versions/1

# The progress window all applications share. The build tree comes first so an
# uninstalled build links the library it was built with.
ADDITIONAL_INCLUDE_DIRS += -I../../Libraries/CatalogTaskUI
ADDITIONAL_LDFLAGS += -L../../Libraries/CatalogTaskUI/obj
# Bundles are linked with these; without them the classes of the window stay
# unresolved and a program that loads the bundle fails.
OnDemand_BUNDLE_LIBS += -lCatalogTaskUI

ADDITIONAL_OBJCFLAGS = -Wall -Wextra -fobjc-arc -Wno-nullability-completeness -F/System/Library/Frameworks

after-install::
	@echo "OnDemand.bundle installed to /System/Library/Bundles/"

include $(GNUSTEP_MAKEFILES)/bundle.make
