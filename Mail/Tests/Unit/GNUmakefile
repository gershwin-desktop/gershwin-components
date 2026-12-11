#
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# Mail's own code without a window: gmake, then run each ./obj/t_*.
# Headless; MAILAPP_SUPPORT_DIR keeps them out of the user's mail.

include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_MailMessage t_MailDates

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework -I../../Sources

LIBETPAN_DIR = ../../ThirdParty/libetpan
include ../../libetpan.make
include ../../system.make

t_MailMessage_OBJC_FILES = t_MailMessage.m ../../Sources/MailMessage.m ../../Sources/MailUtil.m
t_MailMessage_C_FILES = $(LIBETPAN_FILES)
t_MailMessage_TOOL_LIBS += -lgnustep-gui $(MAIL_SYSTEM_LIBS)

t_MailDates_OBJC_FILES = t_MailDates.m ../../Sources/MailUtil.m
t_MailDates_C_FILES = $(LIBETPAN_FILES)
t_MailDates_TOOL_LIBS += -lgnustep-gui $(MAIL_SYSTEM_LIBS)

include $(GNUSTEP_MAKEFILES)/test-tool.make
