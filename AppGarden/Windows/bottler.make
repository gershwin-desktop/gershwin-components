#
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# The sources that read Bottler's list, shared with Bottler rather than
# copied, for the application and its tests. They manage memory by hand.

AG_TREE := $(dir $(lastword $(MAKEFILE_LIST)))../..

# Named without their directory and found through vpath: with a "../" path
# each object would be written outside obj/, where "make clean" never
# removes it.
vpath BT%.m $(AG_TREE)/Bottler
vpath BW%.m $(AG_TREE)/Libraries/CatalogTaskUI
ADDITIONAL_INCLUDE_DIRS += -I$(AG_TREE)/Bottler -I$(AG_TREE)/Libraries/CatalogTaskUI

AG_BOTTLER_FILES = BTCatalog.m BTYAMLReader.m BTZipFile.m BTManifest.m \
  BTCatalogStore.m BTDownload.m BTLog.m BTFolderLock.m BWCachedDownload.m BWToolPath.m \
  BTListNames.m BTNativePrograms.m \
  BTProgramDescriptions.m BTTestedPrograms.m BTPartMatcher.m BTPartScript.m BTProgramFile.m \
  BTIconFile.m BTSizeLookup.m BTDownloadSize.m

$(foreach file,$(AG_BOTTLER_FILES),\
  $(eval $(AG_TREE)/Bottler/$(file)_FILE_FLAGS += -fno-objc-arc)\
  $(eval $(AG_TREE)/Libraries/CatalogTaskUI/$(file)_FILE_FLAGS += -fno-objc-arc))

ifneq ($(filter FreeBSD NextBSD OpenBSD,$(shell uname -s)),)
ADDITIONAL_INCLUDE_DIRS += -I/usr/local/include
ADDITIONAL_LIB_DIRS += -L/usr/local/lib
endif
AG_BOTTLER_LIBS = -lsqlite3 -lcrypto -lz
