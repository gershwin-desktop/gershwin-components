/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_MailNotify.m - the new mail notification's D-Bus messages as Mail
 * writes them, the answer it waits for, and the bus addresses it
 * understands.  Headless; no bus is needed. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "MailNotify.h"

static uint32_t
u32(const unsigned char *p)
{
	return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
}

/* whether the bytes hold the text, as a D-Bus string or signature would carry it */
static BOOL
contains(const MailNotifyBuffer *b, const char *s)
{
	size_t n = strlen(s), i;
	for (i = 0; i + n <= b->len; i++) {
		if (memcmp(b->data + i, s, n) == 0) {
			return YES;
		}
	}
	return NO;
}

int
main(void)
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	MailNotifyBuffer m = { NULL, 0, 0, 0 }, body = { NULL, 0, 0, 0 };
	size_t size;

	/* Hello: no body, so no signature field */
	mail_notify_encode_call(&m, 1, "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "Hello",
	    NULL, NULL);
	PASS(m.len % 8 == 0 && m.data[0] == 'l' && m.data[1] == 1 && m.data[3] == 1, "a little endian method call");
	PASS(u32(m.data + 4) == 0 && u32(m.data + 8) == 1, "no body, serial 1");
	PASS(16 + u32(m.data + 12) <= m.len && m.len - (16 + u32(m.data + 12)) < 8, "the fields end where the padding starts");
	PASS(mail_notify_reply_serial(m.data, m.len, &size) == 0 && size == m.len, "it reads back as one message");
	PASS(!contains(&m, "susssasa{sv}i"), "without a signature");
	mail_notify_buffer_free(&m);

	/* Notify */
	mail_notify_encode_notify_body(&body, "Mail", "/icons/Mail.png", "Bob Miller", "Lunch on Friday?");
	/* app 4+5, pad 3, replaces 4, icon 4+16, summary 4+11, pad 1, body 4+17, pad 3, actions 4, hints' length 4,
	 * pad 4, the entry (4+9, signature 3, 4+14), pad 2, timeout 4 */
	PASS(body.len == 128, "the Notify arguments are %u bytes", (unsigned)body.len);
	PASS(u32(body.data + 0) == 4 && memcmp(body.data + 4, "Mail", 5) == 0, "the program's name first");
	PASS(u32(body.data + body.len - 4) == 0xffffffffu, "the server's own timeout last");
	PASS(contains(&body, "category") && contains(&body, "email.arrived"), "the category of arrived mail");
	mail_notify_encode_call(&m, 2, "org.freedesktop.Notifications", "/org/freedesktop/Notifications",
	    "org.freedesktop.Notifications", "Notify", "susssasa{sv}i", &body);
	size_t bodyStart = (16 + u32(m.data + 12) + 7) & ~(size_t)7;
	PASS(u32(m.data + 4) == body.len && bodyStart + body.len == m.len, "the body after the fields, at 8 bytes");
	PASS(memcmp(m.data + bodyStart, body.data, body.len) == 0, "the body as encoded");
	PASS(contains(&m, "susssasa{sv}i") && contains(&m, "/org/freedesktop/Notifications"), "with path and signature");
	PASS(mail_notify_reply_serial(m.data, m.len - 1, &size) == 0 && size == 0, "a message cut short is not yet one");
	mail_notify_buffer_free(&m);
	mail_notify_buffer_free(&body);

	/* the answer: a method return to serial 7, from the bus as dbus-daemon sends it */
	static const unsigned char reply[] = {
		'l', 2, 1, 1, 4, 0, 0, 0, 3, 0, 0, 0, 21, 0, 0, 0,
		5, 1, 'u', 0, 7, 0, 0, 0,
		6, 1, 's', 0, 4, 0, 0, 0, ':', '1', '.', '5', 0, 0, 0, 0,
		42, 0, 0, 0,
	};
	PASS(mail_notify_reply_serial(reply, sizeof(reply), &size) == 7 && size == sizeof(reply), "the reply serial");
	PASS(mail_notify_reply_serial(reply, 30, &size) == 0 && size == 0, "only once all of it is there");

	char path[108];
	int abstract = -1;
	PASS(mail_notify_socket_path("unix:path=/tmp/minibus-1000.socket", path, sizeof(path), &abstract) && abstract == 0,
	    "a socket path");
	PASS_EQUAL([NSString stringWithUTF8String: path], @"/tmp/minibus-1000.socket", "as it was given");
	PASS(mail_notify_socket_path("unix:abstract=/tmp/dbus-XyZ,guid=0123abcd", path, sizeof(path), &abstract) &&
	    strcmp(path, "/tmp/dbus-XyZ") == 0 && abstract == 1, "an abstract socket, the guid left out");
	PASS(mail_notify_socket_path("tcp:host=localhost,port=1;unix:guid=1,path=/run/user/1%2c0/bus", path, sizeof(path),
	    &abstract) && strcmp(path, "/run/user/1,0/bus") == 0, "the first unix address, escapes undone");
	PASS(!mail_notify_socket_path("tcp:host=localhost,port=1", path, sizeof(path), &abstract), "no unix address");
	PASS(!mail_notify_socket_path("unix:path=/a/very/long/path/that/does/not/fit/in/a/socket/name/at/all/because/it/"
	    "goes/on/and/on/past/one/hundred/bytes", path, sizeof(path), &abstract), "too long for a socket");

	[pool release];
	return 0;
}
