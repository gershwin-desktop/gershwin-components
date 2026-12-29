include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_Gad t_QtStub t_MainSync t_EguiMenu t_HeaderMenus t_Poller t_JavaMenu t_JavaChooser t_TkMenu t_FilePanel t_GtkChooser \
  mock-filepanel-server

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework -I../../core -I../../gtk

t_Gad_OBJC_FILES = t_Gad.m
t_Gad_TOOL_LIBS += -ldispatch

t_MainSync_OBJC_FILES = t_MainSync.m
t_MainSync_TOOL_LIBS += -lpthread

# The test macros release by hand, the module does not.
t_Poller_OBJC_FILES = t_Poller.m
t_Poller_TOOL_LIBS += -lpthread

t_EguiMenu_OBJC_FILES = t_EguiMenu.m ../../egui/menu.m
../../egui/menu.m_FILE_FLAGS = -fobjc-arc

t_HeaderMenus_OBJC_FILES = t_HeaderMenus.m
t_JavaMenu_OBJC_FILES = t_JavaMenu.m
t_JavaMenu_C_FILES = ../../java/menu.c ../../core/node.c
t_TkMenu_OBJC_FILES = t_TkMenu.m

t_FilePanel_OBJC_FILES = t_FilePanel.m ../../core/panelclient.m
../../core/panelclient.m_FILE_FLAGS = -fobjc-arc
t_FilePanel_TOOL_LIBS += -lpthread -ldl
# The stand-in for Workspace that t_FilePanel starts, built with the tests so
# that building this directory alone is enough to run them.
mock-filepanel-server_OBJC_FILES = ../mock-filepanel-server.m

t_JavaChooser_OBJC_FILES = t_JavaChooser.m
t_JavaChooser_C_FILES = ../../java/chooserrules.c

t_GtkChooser_OBJC_FILES = t_GtkChooser.m
t_GtkChooser_C_FILES = ../../gtk/chooserrules.c

t_QtStub_OBJC_FILES = t_QtStub.m
t_QtStub_TOOL_LIBS += -ldl

include $(GNUSTEP_MAKEFILES)/test-tool.make
