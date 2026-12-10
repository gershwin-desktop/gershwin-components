# Font choices of GSHelpRenderer: body text weight under the running
# theme's font resolution. Needs a display (NSApplication + backend).

include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_Render_BodyFont

NEEDS_GUI = yes

# Testing.h is not ARC-clean, so only the app sources are compiled with
# ARC (per-file flags); the test TU stays reference-counted.
ADDITIONAL_OBJCFLAGS += -fobjc-runtime=gnustep-2.0
ARCFLAGS = -fobjc-arc -fobjc-runtime=gnustep-2.0
../../Sources/Core/GSHelpNode.m_FILE_FLAGS = $(ARCFLAGS)
../../Sources/Core/GSHelpDocument.m_FILE_FLAGS = $(ARCFLAGS)
../../Sources/Core/GSHelpURL.m_FILE_FLAGS = $(ARCFLAGS)
../../Sources/Core/GSHelpManLocator.m_FILE_FLAGS = $(ARCFLAGS)
../../Sources/Rendering/GSHelpRenderer.m_FILE_FLAGS = $(ARCFLAGS)

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework \
                       -I../../Sources/Core \
                       -I../../Sources/Rendering

t_Render_BodyFont_OBJC_FILES = t_Render_BodyFont.m \
                               ../../Sources/Core/GSHelpNode.m \
                               ../../Sources/Core/GSHelpDocument.m \
                               ../../Sources/Core/GSHelpURL.m \
                               ../../Sources/Core/GSHelpManLocator.m \
                               ../../Sources/Rendering/GSHelpRenderer.m

# GUI tools start in the plain theme (GSTestPlainTheme.h says why)
ADDITIONAL_INCLUDE_DIRS += -I../../../Tests

include $(GNUSTEP_MAKEFILES)/test-tool.make
