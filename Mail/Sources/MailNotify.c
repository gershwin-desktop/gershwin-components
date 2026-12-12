/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */
#include "MailNotify.h"

#include <errno.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/types.h>
#include <sys/un.h>
#include <unistd.h>

#ifndef MSG_NOSIGNAL
#define MSG_NOSIGNAL 0	/* (where there is none, a closed bus can raise SIGPIPE, which GNUstep programs ignore) */
#endif

/* ---- encoding ---- */

void
mail_notify_buffer_free(MailNotifyBuffer *b)
{
	free(b->data);
	b->data = NULL;
	b->len = b->cap = 0;
}

static void
put(MailNotifyBuffer *b, const void *p, size_t n)
{
	if (b->failed) {
		return;
	}
	if (b->len + n > b->cap) {
		size_t cap = b->cap ? b->cap * 2 : 256;
		while (cap < b->len + n) {
			cap *= 2;
		}
		unsigned char *d = realloc(b->data, cap);
		if (d == NULL) {
			b->failed = 1;
			return;
		}
		b->data = d;
		b->cap = cap;
	}
	memcpy(b->data + b->len, p, n);
	b->len += n;
}

/* every value starts at a multiple of its size, counted from the start of the message (or of the body) */
static void
pad(MailNotifyBuffer *b, size_t align)
{
	static const unsigned char zeros[8];
	if (b->len % align) {
		put(b, zeros, align - b->len % align);
	}
}

static void
put_u8(MailNotifyBuffer *b, unsigned v)
{
	unsigned char c = (unsigned char)v;
	put(b, &c, 1);
}

static void
put_u32(MailNotifyBuffer *b, uint32_t v)
{
	unsigned char c[4] = { v & 0xff, (v >> 8) & 0xff, (v >> 16) & 0xff, (v >> 24) & 0xff };
	pad(b, 4);
	put(b, c, 4);
}

static void
set_u32(MailNotifyBuffer *b, size_t at, uint32_t v)
{
	if (!b->failed && at + 4 <= b->len) {
		b->data[at] = v & 0xff;
		b->data[at + 1] = (v >> 8) & 0xff;
		b->data[at + 2] = (v >> 16) & 0xff;
		b->data[at + 3] = (v >> 24) & 0xff;
	}
}

static void
put_string(MailNotifyBuffer *b, const char *s)
{
	size_t n = s ? strlen(s) : 0;
	put_u32(b, (uint32_t)n);
	put(b, s ? s : "", n);
	put_u8(b, 0);
}

static void
put_signature(MailNotifyBuffer *b, const char *s)
{
	size_t n = strlen(s);
	put_u8(b, (unsigned)n);
	put(b, s, n);
	put_u8(b, 0);
}

/* one header field: a struct of the field's code and a variant */
static void
put_field(MailNotifyBuffer *b, unsigned code, const char *type, const char *value)
{
	pad(b, 8);
	put_u8(b, code);
	put_signature(b, type);
	if (strcmp(type, "g") == 0) {
		put_signature(b, value);
	} else {
		put_string(b, value);
	}
}

void
mail_notify_encode_call(MailNotifyBuffer *out, uint32_t serial, const char *dest, const char *path,
    const char *iface, const char *member, const char *sig, const MailNotifyBuffer *body)
{
	MailNotifyBuffer m = { NULL, 0, 0, 0 };
	size_t bodyLen = body ? body->len : 0;
	put_u8(&m, 'l');	/* little endian */
	put_u8(&m, 1);	/* a method call */
	put_u8(&m, 0);	/* no flags: the answer is awaited */
	put_u8(&m, 1);	/* protocol version */
	put_u32(&m, (uint32_t)bodyLen);
	put_u32(&m, serial);
	put_u32(&m, 0);	/* the fields' length, filled in below */
	put_field(&m, 1, "o", path);
	if (iface) {
		put_field(&m, 2, "s", iface);
	}
	put_field(&m, 3, "s", member);
	if (dest) {
		put_field(&m, 6, "s", dest);
	}
	if (sig && bodyLen) {
		put_field(&m, 8, "g", sig);
	}
	set_u32(&m, 12, (uint32_t)(m.len - 16));
	pad(&m, 8);	/* the body starts at the next 8-byte boundary */
	if (bodyLen) {
		put(&m, body->data, bodyLen);
	}
	if (m.failed || (body && body->failed)) {
		out->failed = 1;
	} else {
		put(out, m.data, m.len);
	}
	mail_notify_buffer_free(&m);
}

void
mail_notify_encode_notify_body(MailNotifyBuffer *out, const char *app, const char *icon, const char *summary,
    const char *body)
{
	put_string(out, app);
	put_u32(out, 0);	/* replaces no earlier notification */
	put_string(out, icon);
	put_string(out, summary);
	put_string(out, body);
	put_u32(out, 0);	/* actions: none besides the click */
	/* hints, a{sv}: the standard category of a notification about arrived mail */
	put_u32(out, 0);
	size_t lengthAt = out->len - 4;
	pad(out, 8);
	size_t start = out->len;
	pad(out, 8);
	put_string(out, "category");
	put_signature(out, "s");
	put_string(out, "email.arrived");
	set_u32(out, lengthAt, (uint32_t)(out->len - start));
	put_u32(out, 0xffffffffu);	/* expire_timeout -1: as long as the server shows notifications */
}

/* ---- decoding the answer ---- */

static uint32_t
get_u32(const unsigned char *p, int big)
{
	return big ? ((uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3])
	           : ((uint32_t)p[3] << 24 | (uint32_t)p[2] << 16 | (uint32_t)p[1] << 8 | p[0]);
}

uint32_t
mail_notify_reply_serial(const unsigned char *data, size_t len, size_t *size)
{
	*size = 0;
	if (len < 16) {
		return 0;
	}
	int big = data[0] == 'B';
	uint32_t bodyLen = get_u32(data + 4, big), fieldsLen = get_u32(data + 12, big);
	if (fieldsLen > (1u << 26) || bodyLen > (1u << 27)) {
		*size = len;	/* nonsense: take all of it as one message */
		return 0;
	}
	size_t fieldsEnd = 16 + fieldsLen, total = ((fieldsEnd + 7) & ~(size_t)7) + bodyLen;
	if (len < total) {
		return 0;
	}
	*size = total;
	size_t at = 16;
	while (at < fieldsEnd) {
		at = (at + 7) & ~(size_t)7;
		if (at + 3 > fieldsEnd) {
			break;
		}
		unsigned code = data[at], sigLen = data[at + 1];
		if (sigLen != 1 || at + 4 > fieldsEnd) {
			break;
		}
		char type = (char)data[at + 2];
		at += 4;	/* code, the signature's length, its one letter and its nul */
		if (type == 'u') {
			at = (at + 3) & ~(size_t)3;
			if (at + 4 > fieldsEnd) {
				break;
			}
			if (code == 5) {
				return get_u32(data + at, big);
			}
			at += 4;
		} else if (type == 's' || type == 'o') {
			at = (at + 3) & ~(size_t)3;
			if (at + 4 > fieldsEnd) {
				break;
			}
			at += 4 + get_u32(data + at, big) + 1;
		} else if (type == 'g') {
			at += data[at] + 2;
		} else {
			break;
		}
	}
	return 0;
}

/* ---- the address ---- */

static int
hex_value(char c)
{
	if (c >= '0' && c <= '9') {
		return c - '0';
	}
	if (c >= 'a' && c <= 'f') {
		return c - 'a' + 10;
	}
	if (c >= 'A' && c <= 'F') {
		return c - 'A' + 10;
	}
	return -1;
}

int
mail_notify_socket_path(const char *address, char *path, size_t cap, int *abstract)
{
	const char *a = address;
	while (a && *a) {
		const char *end = strchr(a, ';');
		size_t n = end ? (size_t)(end - a) : strlen(a);
		if (n > 5 && strncmp(a, "unix:", 5) == 0) {
			const char *k = a + 5, *stop = a + n;
			while (k < stop) {
				const char *comma = memchr(k, ',', (size_t)(stop - k));
				const char *kend = comma ? comma : stop;
				int isPath = kend - k > 5 && strncmp(k, "path=", 5) == 0;
				int isAbstract = kend - k > 9 && strncmp(k, "abstract=", 9) == 0;
				if (isPath || isAbstract) {
					const char *v = k + (isPath ? 5 : 9);
					size_t o = 0;
					while (v < kend && o + 1 < cap) {
						int hi, lo;
						/* a value escapes bytes as %xx */
						if (*v == '%' && kend - v >= 3 && (hi = hex_value(v[1])) >= 0 && (lo = hex_value(v[2])) >= 0) {
							path[o++] = (char)(hi * 16 + lo);
							v += 3;
						} else {
							path[o++] = *v++;
						}
					}
					if (v < kend) {
						return 0;	/* too long for a socket's name */
					}
					path[o] = 0;
					*abstract = isAbstract;
					return o > 0;
				}
				k = comma ? comma + 1 : stop;
			}
		}
		a = end ? end + 1 : NULL;
	}
	return 0;
}

/* ---- sending ---- */

static int
write_all(int fd, const void *p, size_t n)
{
	const unsigned char *c = p;
	while (n > 0) {
		ssize_t w = send(fd, c, n, MSG_NOSIGNAL);
		if (w < 0 && errno == EINTR) {
			continue;
		}
		if (w <= 0) {
			return -1;
		}
		c += w;
		n -= (size_t)w;
	}
	return 0;
}

/* the server's answer to AUTH: one line */
static int
read_line(int fd, char *line, size_t cap)
{
	size_t n = 0;
	while (n + 1 < cap) {
		ssize_t r = recv(fd, line + n, 1, 0);
		if (r < 0 && errno == EINTR) {
			continue;
		}
		if (r <= 0) {
			return -1;
		}
		n++;
		if (n >= 2 && line[n - 2] == '\r' && line[n - 1] == '\n') {
			line[n - 2] = 0;
			return 0;
		}
	}
	return -1;
}

static int
connect_bus(void)
{
	char path[sizeof(((struct sockaddr_un *)0)->sun_path)];
	int abstract = 0;
	const char *address = getenv("DBUS_SESSION_BUS_ADDRESS");
	if (address == NULL || !mail_notify_socket_path(address, path, sizeof(path), &abstract)) {
		/* the bus a session without the variable has (as dbus-daemon and minibus place it) */
		const char *run = getenv("XDG_RUNTIME_DIR");
		if (run == NULL || snprintf(path, sizeof(path), "%s/bus", run) >= (int)sizeof(path)) {
			return -1;
		}
		abstract = 0;
	}
	struct sockaddr_un sa;
	memset(&sa, 0, sizeof(sa));
	sa.sun_family = AF_UNIX;
	size_t n = strlen(path);
	socklen_t salen;
	if (abstract) {
		if (n + 1 > sizeof(sa.sun_path)) {
			return -1;
		}
		memcpy(sa.sun_path + 1, path, n);
		salen = (socklen_t)(offsetof(struct sockaddr_un, sun_path) + 1 + n);
	} else {
		memcpy(sa.sun_path, path, n);
		salen = (socklen_t)sizeof(sa);
	}
	int fd = socket(AF_UNIX, SOCK_STREAM, 0);
	if (fd < 0) {
		return -1;
	}
	struct timeval tv = { 2, 0 };
	setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
	setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
	if (connect(fd, (struct sockaddr *)&sa, salen) < 0) {
		close(fd);
		return -1;
	}
	return fd;
}

int
mail_notify_send(const char *app, const char *icon, const char *summary, const char *body)
{
	int fd = connect_bus();
	if (fd < 0) {
		return -1;
	}
	/* EXTERNAL: the bus knows who is at the other end of the socket; we name that user, in hex */
	char uid[32], auth[96], line[512];
	snprintf(uid, sizeof(uid), "%u", (unsigned)getuid());
	size_t o = (size_t)snprintf(auth, sizeof(auth), "AUTH EXTERNAL ");
	size_t i;
	for (i = 0; uid[i] && o + 3 < sizeof(auth); i++) {
		o += (size_t)snprintf(auth + o, sizeof(auth) - o, "%02x", (unsigned char)uid[i]);
	}
	snprintf(auth + o, sizeof(auth) - o, "\r\n");
	if (write_all(fd, "", 1) < 0 || write_all(fd, auth, strlen(auth)) < 0 || read_line(fd, line, sizeof(line)) < 0 ||
	    strncmp(line, "OK ", 3) != 0) {
		close(fd);
		return -1;
	}

	MailNotifyBuffer out = { NULL, 0, 0, 0 }, args = { NULL, 0, 0, 0 };
	put(&out, "BEGIN\r\n", 7);
	size_t start = out.len;
	MailNotifyBuffer messages = { NULL, 0, 0, 0 };
	mail_notify_encode_call(&messages, 1, "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
	    "Hello", NULL, NULL);
	mail_notify_encode_notify_body(&args, app, icon, summary, body);
	mail_notify_encode_call(&messages, 2, "org.freedesktop.Notifications", "/org/freedesktop/Notifications",
	    "org.freedesktop.Notifications", "Notify", "susssasa{sv}i", &args);
	put(&out, messages.data, messages.len);
	int rc = -1;
	if (!out.failed && !messages.failed && out.len > start && write_all(fd, out.data, out.len) == 0) {
		/* stay until Notify is answered: the server asks the bus which program sent it (for its icon and to bring
		 * it forward on a click), which it can only while we are connected */
		MailNotifyBuffer in = { NULL, 0, 0, 0 };
		unsigned char chunk[4096];
		while (rc < 0) {
			size_t size;
			uint32_t serial = mail_notify_reply_serial(in.data, in.len, &size);
			if (size > 0) {
				if (serial == 2) {
					rc = in.data[1] == 2 ? 0 : -1;	/* a method return, else an error */
					break;
				}
				memmove(in.data, in.data + size, in.len - size);
				in.len -= size;
				continue;
			}
			ssize_t r = recv(fd, chunk, sizeof(chunk), 0);
			if (r < 0 && errno == EINTR) {
				continue;
			}
			if (r <= 0) {
				break;
			}
			put(&in, chunk, (size_t)r);
			if (in.failed) {
				break;
			}
		}
		mail_notify_buffer_free(&in);
	}
	mail_notify_buffer_free(&out);
	mail_notify_buffer_free(&messages);
	mail_notify_buffer_free(&args);
	close(fd);
	return rc;
}
