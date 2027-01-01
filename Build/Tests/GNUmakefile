include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

# Unit tests for GWBuildPreflight's header resolution and the catalog.
TEST_TOOL_NAME = t_PreflightHeaders t_CatalogLibraries t_BuildFailure \
	t_ProgressEstimate t_ProgressRow t_ProjectLabel t_BuildEnvironment \
	t_BundleSources t_Launcher t_BuildOutput

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_OBJCFLAGS += -Wall -Wextra -Wno-nullability-completeness

# Library sources are named without their directory and found through vpath:
# with a "../../" path each object would be written outside obj/, where
# "make clean" never removes it.
vpath %.m ../../Libraries/CatalogTaskUI

t_PreflightHeaders_OBJC_FILES = t_PreflightHeaders.m

# The catalog's Libraries key (CatalogEntry.m is included by the test).
t_CatalogLibraries_OBJC_FILES = t_CatalogLibraries.m

# The lines a failed build's dialog leads with (GWBuildFailure.m is included).
t_BuildFailure_OBJC_FILES = t_BuildFailure.m

# The label of a built project (GWProjectLabel.m is included).
t_ProjectLabel_OBJC_FILES = t_ProjectLabel.m

# The sources a bundle carries (GWBundleSources.m is included).
t_BundleSources_OBJC_FILES = t_BundleSources.m

# The launcher that stands where the program was.
t_Launcher_OBJC_FILES = t_Launcher.m

# What the output of a build tells (GWBuildOutput.m is included).
t_BuildOutput_OBJC_FILES = t_BuildOutput.m

# Where builds look for libraries (GWBuildEnvironment.m is included).
t_BuildEnvironment_OBJC_FILES = t_BuildEnvironment.m

# The time a build has left, worded like the file manager's progress window.
t_ProgressEstimate_OBJC_FILES = t_ProgressEstimate.m BWProgressEstimate.m

# The progress window's row: the file manager's layout and the stop button.
t_ProgressRow_OBJC_FILES = t_ProgressRow.m BWProgressRow.m
t_ProgressRow_TOOL_LIBS += -lgnustep-gui

# The preflight pulls in AppKit (NSAlert consent prompt) and PackageManager.
t_PreflightHeaders_TOOL_LIBS += -lgnustep-gui
ADDITIONAL_OBJCFLAGS += -I.. -I../../Libraries/CatalogTaskUI
ADDITIONAL_LDFLAGS += -ldispatch
ADDITIONAL_LDFLAGS += -L/System/Library/Frameworks/PackageManager.framework/Versions/1 -lPackageManager
ADDITIONAL_LDFLAGS += -Wl,-rpath,/System/Library/Frameworks/PackageManager.framework/Versions/1

-include GNUmakefile.preamble
include $(GNUSTEP_MAKEFILES)/test-tool.make
