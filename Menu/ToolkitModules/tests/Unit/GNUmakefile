include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_Gad t_QtStub

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework -I../../core

t_Gad_OBJC_FILES = t_Gad.m
t_Gad_TOOL_LIBS += -ldispatch

t_QtStub_OBJC_FILES = t_QtStub.m
t_QtStub_TOOL_LIBS += -ldl

include $(GNUSTEP_MAKEFILES)/test-tool.make
