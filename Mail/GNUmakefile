#
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# Mail, an IMAP mail application adopted from Mail2 (MIT, see LICENSE).
# The IMAP, SMTP and MIME code is a subset of libetpan, vendored in
# ThirdParty/libetpan and built into the application, so no system needs
# libetpan installed. TLS is OpenSSL (LibreSSL on OpenBSD), the index is
# SQLite, HTML mail is read with libxml2: all already installed with the
# desktop on every system we support.
#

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

APP_NAME = Mail

Mail_PRINCIPAL_CLASS = MailApplication
Mail_APPLICATION_ICON = Mail.png

MAIL_SOURCES = \
	main.m \
	MailAccount.m \
	MailAutoconfig.m \
	MailAccountPanel.m \
	MailActivityWindow.m \
	MailAlert.m \
	MailConnectionDoctor.m \
	MailContacts.m \
	MailAddressPanel.m \
	MailPreviousRecipients.m \
	MailSubscriptions.m \
	MailCompose.m \
	MailDisplayText.m \
	MailIMAP.m \
	MailMessage.m \
	MailMessageWindow.m \
	MailOAuth.m \
	MailOutbox.m \
	MailPreferences.m \
	MailRichText.m \
	MailRules.m \
	MailRulesWindow.m \
	MailSmartMailboxPanel.m \
	MailSMTP.m \
	MailSession.m \
	MailSieve.m \
	MailSnooze.m \
	MailSpell.m \
	MailStore.m \
	MailSort.m \
	MailUtil.m \
	MailViews.m \
	MailWindow.m

Mail_OBJC_FILES = $(addprefix Sources/,$(MAIL_SOURCES))

LIBETPAN_DIR = ThirdParty/libetpan
include libetpan.make

Mail_C_FILES = Sources/MailNotify.c Sources/MailTLS.c Sources/MailDNS.c $(LIBETPAN_FILES)

Mail_RESOURCE_FILES = \
	$(wildcard Resources/Icons/*.tiff) \
	Resources/Icons/Mail.png

ADDITIONAL_INCLUDE_DIRS += -ISources

include system.make
ADDITIONAL_GUI_LIBS += $(MAIL_AB_LIBS) $(MAIL_SYSTEM_LIBS)

# The progress window all applications share (Libraries/CatalogTaskUI). The
# build tree comes first so an uninstalled build links the library it was
# built with.
ADDITIONAL_INCLUDE_DIRS += -I../Libraries/CatalogTaskUI
ADDITIONAL_LDFLAGS += -L../Libraries/CatalogTaskUI/obj
ADDITIONAL_GUI_LIBS += -lCatalogTaskUI

Mail_LANGUAGES = English Japanese
Mail_LOCALIZED_RESOURCE_FILES = Localizable.strings

include $(GNUSTEP_MAKEFILES)/application.make
