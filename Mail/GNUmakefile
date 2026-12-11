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

include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

APP_NAME = Mail

Mail_PRINCIPAL_CLASS = MailApplication
Mail_APPLICATION_ICON = Mail.png

MAIL_SOURCES = \
	main.m \
	MailAccount.m \
	MailAccountPanel.m \
	MailCompose.m \
	MailDisplayText.m \
	MailIMAP.m \
	MailMessage.m \
	MailOAuth.m \
	MailOutbox.m \
	MailRichText.m \
	MailRules.m \
	MailRulesWindow.m \
	MailSMTP.m \
	MailSession.m \
	MailSieve.m \
	MailSnooze.m \
	MailSpell.m \
	MailStore.m \
	MailUtil.m \
	MailViews.m \
	MailWindow.m

Mail_OBJC_FILES = $(addprefix Sources/,$(MAIL_SOURCES))

LIBETPAN_DIR = ThirdParty/libetpan
LIBETPAN_DATA_TYPES = \
	base64 carray charconv chash clist connect maillock mailsasl mailsem mailstream \
	mailstream_cancel mailstream_cfstream mailstream_compress mailstream_helper mailstream_low \
	mailstream_socket mailstream_ssl mailstream_ssl_internal md5 mmapstring \
	timeutils
LIBETPAN_IMAP = \
	acl acl_parser acl_sender acl_types annotatemore annotatemore_parser \
	annotatemore_sender annotatemore_types clientid clientid_sender condstore \
	condstore_types enable idle mailimap mailimap_compress mailimap_extension \
	mailimap_helper mailimap_id mailimap_id_parser mailimap_id_sender \
	mailimap_id_types mailimap_keywords mailimap_oauth2 mailimap_parser \
	mailimap_print mailimap_sender mailimap_socket mailimap_sort \
	mailimap_sort_types mailimap_ssl mailimap_types mailimap_types_helper \
	namespace namespace_parser namespace_sender namespace_types qresync \
	qresync_types quota quota_parser quota_sender quota_types uidplus \
	uidplus_parser uidplus_sender uidplus_types xgmlabels xgmmsgid xgmthrid \
	xlist
LIBETPAN_IMF = \
	mailimf mailimf_types mailimf_types_helper mailimf_write_file \
	mailimf_write_generic mailimf_write_mem
LIBETPAN_MIME = \
	mailmime mailmime_content mailmime_decode mailmime_disposition \
	mailmime_rfc2231 mailmime_types mailmime_types_helper mailmime_write_file \
	mailmime_write_generic mailmime_write_mem
LIBETPAN_SMTP = \
	mailsmtp mailsmtp_helper mailsmtp_oauth2 mailsmtp_socket mailsmtp_ssl

LIBETPAN_FILES = \
	$(patsubst %,$(LIBETPAN_DIR)/src/data-types/%.c,$(LIBETPAN_DATA_TYPES)) \
	$(patsubst %,$(LIBETPAN_DIR)/src/low-level/imap/%.c,$(LIBETPAN_IMAP)) \
	$(patsubst %,$(LIBETPAN_DIR)/src/low-level/imf/%.c,$(LIBETPAN_IMF)) \
	$(patsubst %,$(LIBETPAN_DIR)/src/low-level/mime/%.c,$(LIBETPAN_MIME)) \
	$(patsubst %,$(LIBETPAN_DIR)/src/low-level/smtp/%.c,$(LIBETPAN_SMTP))

Mail_C_FILES = Sources/MailTLS.c $(LIBETPAN_FILES)

# Vendored code stays as upstream wrote it: its warnings are not ours to fix.
$(foreach f,$(LIBETPAN_FILES),$(eval $(f)_FILE_FLAGS += -w -DHAVE_CONFIG_H -I$(LIBETPAN_DIR)/config -I$(LIBETPAN_DIR)/include/libetpan))

Mail_RESOURCE_FILES = \
	$(wildcard Resources/Icons/*.tiff) \
	Resources/Icons/Mail.png

ADDITIONAL_INCLUDE_DIRS += -I$(LIBETPAN_DIR)/include -ISources

# libxml2 keeps its headers in a directory of their own
MAIL_XML_CFLAGS := $(shell pkg-config --cflags libxml-2.0 2>/dev/null)
ifeq ($(MAIL_XML_CFLAGS),)
MAIL_XML_CFLAGS := -I/usr/include/libxml2 -I/usr/local/include/libxml2
endif
ADDITIONAL_INCLUDE_DIRS += $(MAIL_XML_CFLAGS)

# The adopted sources manage memory by hand (retain/release), so no ARC here.
ADDITIONAL_OBJCFLAGS += -fobjc-runtime=gnustep-2.0 -fblocks -Wno-protocol
ADDITIONAL_CFLAGS += -fblocks

MAIL_UNAME_S := $(shell uname -s)
ifneq ($(filter FreeBSD NextBSD OpenBSD,$(MAIL_UNAME_S)),)
ADDITIONAL_INCLUDE_DIRS += -I/usr/local/include
ADDITIONAL_LIB_DIRS += -L/usr/local/lib
endif

ADDITIONAL_GUI_LIBS += -lsqlite3 -lxml2 -lssl -lcrypto -lz -ldispatch -lpthread
# iconv is part of the C library on Linux and FreeBSD; OpenBSD has it in a package
ifeq ($(MAIL_UNAME_S),OpenBSD)
ADDITIONAL_GUI_LIBS += -liconv
endif

include $(GNUSTEP_MAKEFILES)/application.make
