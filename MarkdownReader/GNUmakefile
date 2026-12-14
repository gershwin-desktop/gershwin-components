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

APP_NAME = MarkdownReader
MarkdownReader_OBJC_FILES = main.m AppController.m \
    ../MarkdownTextConverter/MarkdownConsumer.m \
    ../MarkdownTextConverter/MarkdownProducer.m \
    ../MarkdownTextConverter/CodeTextBlock.m \
    ../MarkdownTextConverter/TextBlockLayoutManager.m

MarkdownReader_HEADER_FILES = AppController.h

MarkdownReader_APPLICATION_ICON = MarkdownReader.png
MarkdownReader_RESOURCE_FILES = MarkdownReader.png

ADDITIONAL_INCLUDE_DIRS += -I../MarkdownTextConverter

include $(GNUSTEP_MAKEFILES)/application.make

