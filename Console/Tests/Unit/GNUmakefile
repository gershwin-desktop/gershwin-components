# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause

#
# Headless unit tests for the Console syslog line parser and log queries. Build with
# "gmake", then run ./obj/t_SyslogParse, ./obj/t_LogQuery and ./obj/t_ASLParse.
#
include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_SyslogParse t_LogQuery t_ASLParse

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework
ADDITIONAL_INCLUDE_DIRS += -I../..
ADDITIONAL_OBJCFLAGS += -Wall -Wno-import

t_SyslogParse_OBJC_FILES = t_SyslogParse.m ../../LogEntry.m ../../LogSource.m
t_LogQuery_OBJC_FILES = t_LogQuery.m ../../LogQuery.m ../../LogEntry.m
t_ASLParse_OBJC_FILES = t_ASLParse.m ../../LogEntry.m ../../LogSource.m

include $(GNUSTEP_MAKEFILES)/test-tool.make
