#
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# The part of libetpan Mail uses, for the application and its tests: set
# LIBETPAN_DIR first, then add $(LIBETPAN_FILES) to the C files.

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

# Vendored code stays as upstream wrote it: its warnings are not ours to fix.
$(foreach f,$(LIBETPAN_FILES),$(eval $(f)_FILE_FLAGS += -w -DHAVE_CONFIG_H -I$(LIBETPAN_DIR)/config -I$(LIBETPAN_DIR)/include/libetpan))


ADDITIONAL_INCLUDE_DIRS += -I$(LIBETPAN_DIR)/include
