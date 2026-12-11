/* MailTLS: TLS under libetpan, on OpenSSL (LibreSSL on OpenBSD), the TLS library every Gershwin system has.
 * libetpan takes any transport as a mailstream_low driver, so this is one, verifying the server against the
 * system's trusted certificates and its host name.
 *
 * mail_tls_connect() opens a TCP connection and returns a mailstream: TLS from the start (IMAPS 993, SMTPS 465) or
 * plain, to be upgraded with mail_tls_starttls() after the protocol's STARTTLS command (IMAP 143, submission 587). */
#ifndef MAILAPP_TLS_H
#define MAILAPP_TLS_H
#include <libetpan/mailstream.h>

/* NULL on failure, with a message in err (NUL-terminated, at most errlen bytes) */
mailstream *mail_tls_connect(const char *host, int port, int tls, int timeout_s, char *err, size_t errlen);
/* replaces the stream's plain transport with TLS over the same socket; 0 on success */
int mail_tls_starttls(mailstream *s, const char *host, char *err, size_t errlen);
/* a TLS stream's cipher suite, and whether its handshake resumed an earlier session; -1 for a plain stream */
int mail_tls_info(mailstream *s, const char **suite, int *resumed);

#endif
