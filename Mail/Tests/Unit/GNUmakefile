#
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# Mail's own code without a window: gmake, then run each ./obj/t_*.
# Headless; MAILAPP_SUPPORT_DIR keeps them out of the user's mail.

include $(GNUSTEP_MAKEFILES)/common.make

TEST_TOOL_NAME = t_MailMessage t_MailDates t_MailAccount t_MailAutoconfig t_MailSort t_MailNotify t_MailSearch t_MailMbox t_MailAddresses t_MailRichText t_MailRules t_MailContacts t_MailActivity t_MailAlert

ADDITIONAL_CPPFLAGS += -I$(GNUSTEP_MAKEFILES)/TestFramework -I../../Sources -I../../../Libraries/CatalogTaskUI

LIBETPAN_DIR = ../../ThirdParty/libetpan
include ../../libetpan.make
include ../../system.make

t_MailMessage_OBJC_FILES = t_MailMessage.m ../../Sources/MailMessage.m ../../Sources/MailUtil.m
t_MailMessage_C_FILES = $(LIBETPAN_FILES)
t_MailMessage_TOOL_LIBS += -lgnustep-gui $(MAIL_SYSTEM_LIBS)

t_MailDates_OBJC_FILES = t_MailDates.m ../../Sources/MailUtil.m
t_MailDates_C_FILES = $(LIBETPAN_FILES)
t_MailDates_TOOL_LIBS += -lgnustep-gui $(MAIL_SYSTEM_LIBS)

t_MailAccount_OBJC_FILES = t_MailAccount.m ../../Sources/MailAccount.m ../../Sources/MailUtil.m
t_MailAccount_C_FILES = $(LIBETPAN_FILES)
t_MailAccount_TOOL_LIBS += -lgnustep-gui $(MAIL_SYSTEM_LIBS)

t_MailAutoconfig_OBJC_FILES = t_MailAutoconfig.m ../../Sources/MailAutoconfig.m ../../Sources/MailAccount.m \
	../../Sources/MailOAuth.m ../../Sources/MailUtil.m
t_MailAutoconfig_C_FILES = ../../Sources/MailDNS.c ../../Sources/MailTLS.c $(LIBETPAN_FILES)
t_MailAutoconfig_TOOL_LIBS += -lgnustep-gui $(MAIL_SYSTEM_LIBS)

t_MailSort_OBJC_FILES = t_MailSort.m ../../Sources/MailSort.m ../../Sources/MailStore.m ../../Sources/MailUtil.m
t_MailSort_C_FILES = $(LIBETPAN_FILES)
t_MailSort_TOOL_LIBS += -lgnustep-gui $(MAIL_SYSTEM_LIBS)

t_MailSearch_OBJC_FILES = t_MailSearch.m ../../Sources/MailUtil.m
t_MailSearch_C_FILES = $(LIBETPAN_FILES)
t_MailSearch_TOOL_LIBS += -lgnustep-gui $(MAIL_SYSTEM_LIBS)

t_MailMbox_OBJC_FILES = t_MailMbox.m ../../Sources/MailUtil.m
t_MailMbox_C_FILES = $(LIBETPAN_FILES)
t_MailMbox_TOOL_LIBS += -lgnustep-gui $(MAIL_SYSTEM_LIBS)

t_MailAddresses_OBJC_FILES = t_MailAddresses.m ../../Sources/MailUtil.m
t_MailAddresses_C_FILES = $(LIBETPAN_FILES)
t_MailAddresses_TOOL_LIBS += -lgnustep-gui $(MAIL_SYSTEM_LIBS)

t_MailRichText_OBJC_FILES = t_MailRichText.m ../../Sources/MailRichText.m ../../Sources/MailMessage.m ../../Sources/MailUtil.m
t_MailRichText_C_FILES = $(LIBETPAN_FILES)
t_MailRichText_TOOL_LIBS += -lgnustep-gui $(MAIL_SYSTEM_LIBS)

t_MailRules_OBJC_FILES = t_MailRules.m ../../Sources/MailRules.m ../../Sources/MailStore.m ../../Sources/MailUtil.m \
	../../Sources/MailSieve.m ../../Sources/MailOAuth.m ../../Sources/MailAccount.m
t_MailRules_C_FILES = ../../Sources/MailTLS.c $(LIBETPAN_FILES)
t_MailRules_TOOL_LIBS += -lgnustep-gui $(MAIL_SYSTEM_LIBS)

t_MailContacts_OBJC_FILES = t_MailContacts.m ../../Sources/MailContacts.m ../../Sources/MailUtil.m
t_MailContacts_C_FILES = $(LIBETPAN_FILES)
t_MailContacts_TOOL_LIBS += -lgnustep-gui $(MAIL_AB_TEST_LIBS) $(MAIL_SYSTEM_LIBS)

# The rows and the window it shows are those of the shared library
t_MailActivity_OBJC_FILES = t_MailActivity.m ../../Sources/MailActivityWindow.m ../../Sources/MailUtil.m \
	../../../Libraries/CatalogTaskUI/BWProgressPanel.m ../../../Libraries/CatalogTaskUI/BWProgressRow.m
t_MailActivity_C_FILES = $(LIBETPAN_FILES)
t_MailActivity_TOOL_LIBS += -lgnustep-gui $(MAIL_SYSTEM_LIBS)

t_MailAlert_OBJC_FILES = t_MailAlert.m ../../Sources/MailAlert.m
t_MailAlert_TOOL_LIBS += -lgnustep-gui

t_MailNotify_OBJC_FILES = t_MailNotify.m
t_MailNotify_C_FILES = ../../Sources/MailNotify.c

include $(GNUSTEP_MAKEFILES)/test-tool.make
