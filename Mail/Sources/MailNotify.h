/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * MailNotify: a notification on the desktop ("New mail from ..."), sent to
 * org.freedesktop.Notifications on the session bus.  It is a few hundred
 * bytes over the bus's socket, written out here, so that Mail links no D-Bus
 * library: connect, authenticate as the user, say Hello, call Notify, wait
 * for its answer.  Plain C, no Foundation.
 */
#ifndef MAIL_NOTIFY_H
#define MAIL_NOTIFY_H

#include <stddef.h>
#include <stdint.h>

/* a growing byte buffer; len is what is in it, failed is set once memory ran out */
typedef struct {
	unsigned char *data;
	size_t len, cap;
	int failed;
} MailNotifyBuffer;

void mail_notify_buffer_free(MailNotifyBuffer *b);

/* appends one method call to out (little endian, protocol version 1); body is already encoded to the signature
 * sig, as it would sit at an 8-byte boundary; dest, iface and sig may be NULL */
void mail_notify_encode_call(MailNotifyBuffer *out, uint32_t serial, const char *dest, const char *path,
    const char *iface, const char *member, const char *sig, const MailNotifyBuffer *body);

/* the body of org.freedesktop.Notifications.Notify (susssasa{sv}i): no actions, the hint category
 * "email.arrived", the server's own timeout */
void mail_notify_encode_notify_body(MailNotifyBuffer *out, const char *app, const char *icon, const char *summary,
    const char *body);

/* the reply serial of the complete message at the start of data, 0 if it has none; *size is set to the message's
 * length, or 0 while data does not hold all of it yet */
uint32_t mail_notify_reply_serial(const unsigned char *data, size_t len, size_t *size);

/* the socket path a bus address names ("unix:path=..." or, on Linux, "unix:abstract=...", the first of several
 * separated by ';'); *abstract is set for an abstract one; 0 when no address is usable */
int mail_notify_socket_path(const char *address, char *path, size_t cap, int *abstract);

/* shows the notification; blocks for up to about two seconds, so call it off the main thread; 0 when the
 * notification server took it */
int mail_notify_send(const char *app, const char *icon, const char *summary, const char *body);

#endif
