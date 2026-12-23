include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_Gad t_QtStub t_MainSync t_EguiMenu t_HeaderMenus

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework -I../../core -I../../gtk

t_Gad_OBJC_FILES = t_Gad.m
t_Gad_TOOL_LIBS += -ldispatch

t_MainSync_OBJC_FILES = t_MainSync.m
t_MainSync_TOOL_LIBS += -lpthread

# The test macros release by hand, the module does not.
t_EguiMenu_OBJC_FILES = t_EguiMenu.m ../../egui/menu.m
../../egui/menu.m_FILE_FLAGS = -fobjc-arc

t_HeaderMenus_OBJC_FILES = t_HeaderMenus.m

t_QtStub_OBJC_FILES = t_QtStub.m
t_QtStub_TOOL_LIBS += -ldl

include $(GNUSTEP_MAKEFILES)/test-tool.make
