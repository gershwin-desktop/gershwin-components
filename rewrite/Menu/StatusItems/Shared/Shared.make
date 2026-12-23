# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# Included by a status item's GNUmakefile before bundle.make, with
# BUNDLE_NAME, ICONS (names of the old Menu's Resources/Icons/<name>.svg)
# and, when the bundle uses StatusItemRefresh.h, SHARED_CODE = yes set;
# STRINGS = yes (with SHARED_CODE) gives it the old extras' strings in
# English, German and Japanese and makes NSLocalizedString read them.
# The shared code is compiled into the bundle under names of its own (see
# StatusItemRefresh.h).  The icons are rendered as the old Menu renders
# them: a two-page TIFF (18 px at 72 dpi, 36 px at 144 dpi) with
# svgconvert and the old Menu's tiffpages, never an image converter.

SHARED = ../Shared
OLD_MENU = ../../../../Menu
ifeq ($(SHARED_CODE),yes)
$(BUNDLE_NAME)_OBJC_FILES += $(SHARED)/StatusItemRefresh.m
endif
ADDITIONAL_INCLUDE_DIRS += -I$(SHARED) -I../../../../Libraries/StatusBar
ADDITIONAL_CPPFLAGS += $(foreach n,StatusItemRefresh StatusItemPaneOpener StatusItemImage \
	StatusItemPreferencesItem StatusItemMenuFiller StatusItemMake StatusItemShow \
	StatusItemAddLine StatusItemLocalizedString StatusItemOpenURL,-D$(n)=$(BUNDLE_NAME)$(n))
ifeq ($(STRINGS),yes)
ADDITIONAL_CPPFLAGS += -include $(SHARED)/StatusItemStrings.h
$(BUNDLE_NAME)_RESOURCE_FILES += $(SHARED)/English.lproj $(SHARED)/German.lproj \
	$(SHARED)/Japanese.lproj
endif
ADDITIONAL_OBJCFLAGS += -fobjc-arc -fobjc-arc-exceptions -fobjc-runtime=gnustep-2.0 \
	-Wall -Wextra -Wno-unused-parameter

ICON_TIFFS = $(foreach i,$(ICONS),obj/Icons/$(i).tiff)
$(BUNDLE_NAME)_RESOURCE_FILES += $(ICON_TIFFS)
SVGCONVERT := $(shell command -v svgconvert 2>/dev/null || { test -x /System/Library/Tools/svgconvert && echo /System/Library/Tools/svgconvert; })
TIFFPAGES = $(OLD_MENU)/Tools/tiffpages/obj/tiffpages

# The rules below come before bundle.make's own.
.DEFAULT_GOAL := all

$(TIFFPAGES): $(OLD_MENU)/Tools/tiffpages/main.m
	@$(MAKE) --no-print-directory -C $(OLD_MENU)/Tools/tiffpages MAKEFLAGS= all

obj/Icons/%.tiff: $(OLD_MENU)/Resources/Icons/%.svg $(TIFFPAGES)
	@test -n "$(SVGCONVERT)" || { echo "error: svgconvert not found; build and install svgconvert/ first" >&2; exit 1; }
	@mkdir -p obj/Icons
	@$(SVGCONVERT) -background none $< -resize 18x18! $@.1x.png
	@$(SVGCONVERT) -background none $< -resize 36x36! $@.2x.png
	@$(TIFFPAGES) $@ $@.1x.png 72 $@.2x.png 144
	@rm -f $@.1x.png $@.2x.png

before-all:: $(ICON_TIFFS)
