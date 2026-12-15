include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

# Unit tests for GWBuildPreflight's header resolution and the catalog.
TEST_TOOL_NAME = t_PreflightHeaders t_CatalogLibraries t_BuildFailure \
	t_ProgressEstimate t_ProgressRow

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Wno-nullability-completeness

t_PreflightHeaders_OBJC_FILES = t_PreflightHeaders.m

# The catalog's Libraries key (CatalogEntry.m is included by the test).
t_CatalogLibraries_OBJC_FILES = t_CatalogLibraries.m

# The lines a failed build's dialog leads with (GWBuildFailure.m is included).
t_BuildFailure_OBJC_FILES = t_BuildFailure.m

# The time a build has left, worded like the file manager's progress window.
t_ProgressEstimate_OBJC_FILES = t_ProgressEstimate.m ../BWProgressEstimate.m

# The progress window's row: the file manager's layout and the stop button.
t_ProgressRow_OBJC_FILES = t_ProgressRow.m ../BWProgressRow.m
t_ProgressRow_TOOL_LIBS += -lgnustep-gui

# The preflight pulls in AppKit (NSAlert consent prompt) and PackageManager.
t_PreflightHeaders_TOOL_LIBS += -lgnustep-gui
ADDITIONAL_OBJCFLAGS += -I..
ADDITIONAL_LDFLAGS += -ldispatch
ADDITIONAL_LDFLAGS += -L/System/Library/Frameworks/PackageManager.framework/Versions/1 -lPackageManager
ADDITIONAL_LDFLAGS += -Wl,-rpath,/System/Library/Frameworks/PackageManager.framework/Versions/1

-include GNUmakefile.preamble
include $(GNUSTEP_MAKEFILES)/test-tool.make
