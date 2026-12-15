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

APP_NAME = Build

Build_OBJC_FILES = \
	main.m \
	BuildController.m \
	BuildApplication.m \
	CatalogEntry.m \
	CatalogController.m \
	CatalogEntryCell.m \
	GWBuildPreflight.m \
	GWBuildFailure.m \
	BWProgressRow.m \
	BWProgressEstimate.m

Build_HEADERS = \
	BuildController.h \
	BuildApplication.h \
	CatalogEntry.h \
	CatalogController.h \
	CatalogEntryCell.h \
	GWBuildPreflight.h \
	GWBuildFailure.h \
	BWProgressRow.h \
	BWProgressEstimate.h

ADDITIONAL_GUI_LIBS += -ldispatch

# The PackageManager framework headers rely on nullability annotations; keep
# the app compile quiet about them.
ADDITIONAL_OBJCFLAGS += -Wno-nullability-completeness

# Link against the PackageManager framework, which is installed system-wide to
# /System/Library/Frameworks by 'gmake install' in the PackageManager/ dir.
# The app does not embed the framework; it resolves it via the system install.
ADDITIONAL_OBJCFLAGS += -I/System/Library/Headers
ADDITIONAL_LDFLAGS += -L/System/Library/Frameworks/PackageManager.framework/Versions/1 -lPackageManager
ADDITIONAL_LDFLAGS += -Wl,-rpath,/System/Library/Frameworks/PackageManager.framework/Versions/1

Build_APPLICATION_ICON = Build.png

Build_RESOURCE_FILES = \
	Resources/Build.png \
	Resources/check.png \
	Resources/Blacklist.plist \
	Resources/GNUstep.info.plist \
	Resources/English.lproj \
	Resources/German.lproj \
	Resources/Japanese.lproj

include $(GNUSTEP_MAKEFILES)/application.make

