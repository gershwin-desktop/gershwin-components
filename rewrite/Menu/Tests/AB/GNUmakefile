#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The tools of the A/B suite (rewrite/Menu/PLAN.md, R0.5).

include $(GNUSTEP_MAKEFILES)/common.make

TOOL_NAME = menu-inspect
menu-inspect_OBJC_FILES = menu-inspect.m
ADDITIONAL_OBJCFLAGS += -fobjc-arc -fobjc-runtime=gnustep-2.0
ADDITIONAL_TOOL_LIBS += -lX11

include $(GNUSTEP_MAKEFILES)/tool.make
