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

PACKAGE_NAME = gershwin-components

BUNDLE_NAME = MarkdownConverter
BUNDLE_INSTALL_DIR = $(GNUSTEP_BUNDLES)/TextConverters

MarkdownConverter_OBJC_FILES = \
	MarkdownConsumer.m \
	MarkdownProducer.m \
	CodeTextBlock.m

MarkdownConverter_HEADER_FILES = \
	MarkdownConsumer.h \
	MarkdownProducer.h \
	CodeTextBlock.h

MarkdownConverter_PRINCIPAL_CLASS = MarkdownConsumer

-include GNUmakefile.preamble

include $(GNUSTEP_MAKEFILES)/bundle.make

-include GNUmakefile.postamble

