/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The small libdbus calls that programs other than Gershwin's own make: message
 * construction and header access, marshalling, validation, memory and error
 * helpers. None of them needs a connection. */

#include "internal.h"

#include <fcntl.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

/* ------------------------------------------------------- private helpers
 *
 * The tools of the D-Bus package (dbus-send, dbus-monitor, dbus-run-session)
 * link these private functions of the real libdbus, with this ABI. */

#include <errno.h>

DBUS_EXPORT const char *_dbus_strerror(int error_number)
{
    return strerror(error_number);
}

DBUS_EXPORT void _dbus_fd_clear_close_on_exec(int fd)
{
    int flags = fcntl(fd, F_GETFD);

    if (flags >= 0) {
        fcntl(fd, F_SETFD, flags & ~FD_CLOEXEC);
    }
}

DBUS_EXPORT void _dbus_fd_set_all_close_on_exec(void)
{
    long max = sysconf(_SC_OPEN_MAX);

    if (max < 0 || max > 65536) {
        max = 65536;
    }
    for (int fd = 3; fd < max; fd++) {
        int flags = fcntl(fd, F_GETFD);

        if (flags >= 0) {
            fcntl(fd, F_SETFD, flags | FD_CLOEXEC);
        }
    }
}

/* flags: bit 0 forces stdin, bit 1 stdout, bit 2 stderr onto /dev/null. */
DBUS_EXPORT dbus_bool_t _dbus_ensure_standard_fds(int flags, const char **error_str_p)
{
    for (int fd = 0; fd < 3; fd++) {
        int open_flags = fd == 0 ? O_RDONLY : O_WRONLY;
        int forced = flags & (1 << fd);
        int null;

        if (!forced && fcntl(fd, F_GETFD) >= 0) {
            continue;
        }
        null = open("/dev/null", open_flags);
        if (null < 0) {
            if (error_str_p) {
                *error_str_p = "Failed to open /dev/null";
            }
            return FALSE;
        }
        if (null != fd) {
            if (dup2(null, fd) < 0) {
                close(null);
                if (error_str_p) {
                    *error_str_p = "Failed to dup2 /dev/null";
                }
                return FALSE;
            }
            close(null);
        }
    }
    return TRUE;
}

/* A NULL value removes the variable. */
dbus_bool_t dbus_setenv(const char *variable, const char *value)
{
    if (!variable || !*variable) {
        return FALSE;
    }
    return (value ? setenv(variable, value, 1) : unsetenv(variable)) == 0;
}

/* ---------------------------------------------------------------- memory */

void *dbus_malloc(size_t bytes) { return malloc(bytes ? bytes : 1); }
void *dbus_malloc0(size_t bytes) { return calloc(1, bytes ? bytes : 1); }
void *dbus_realloc(void *memory, size_t bytes) { return realloc(memory, bytes ? bytes : 1); }

void dbus_get_version(int *major, int *minor, int *micro)
{
    if (major) { *major = 1; }
    if (minor) { *minor = 16; }
    if (micro) { *micro = 2; }
}

/* ---------------------------------------------------------------- errors */

dbus_bool_t dbus_error_has_name(const DBusError *error, const char *name)
{
    return error && error->name && strcmp(error->name, name) == 0;
}

/* Our errors own their strings, so the constants are copied. */
void dbus_set_error_const(DBusError *error, const char *name, const char *message)
{
    dbus_set_error(error, name, "%s", message ? message : "");
    if (error && !message) {
        free((char *)error->message);
        ((DBusError *)error)->message = NULL;
    }
}

void dbus_move_error(DBusError *src, DBusError *dest)
{
    if (dest) {
        dbus_error_free(dest);
        *dest = *src;
        dbus_error_init(src);
    }
}

/* ------------------------------------------------------------ validation */

dbus_bool_t dbus_validate_interface(const char *name, DBusError *error)
{
    if (name && mb_valid_interface(name)) {
        return TRUE;
    }
    lmb_set_error(error, DBUS_ERROR_INVALID_ARGS, "Invalid interface name");
    return FALSE;
}

dbus_bool_t dbus_validate_error_name(const char *name, DBusError *error)
{
    if (name && mb_valid_interface(name)) {
        return TRUE;
    }
    lmb_set_error(error, DBUS_ERROR_INVALID_ARGS, "Invalid error name");
    return FALSE;
}

dbus_bool_t dbus_validate_member(const char *name, DBusError *error)
{
    if (name && mb_valid_member(name)) {
        return TRUE;
    }
    lmb_set_error(error, DBUS_ERROR_INVALID_ARGS, "Invalid member name");
    return FALSE;
}

/* Everything except these gets a %XX escape (the address syntax of the spec). */
char *dbus_address_escape_value(const char *value)
{
    size_t n = strlen(value);
    char *out = malloc(n * 3 + 1), *o = out;
    for (size_t i = 0; out && i < n; i++) {
        unsigned char c = (unsigned char)value[i];
        if ((c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
            || c == '-' || c == '_' || c == '/' || c == '.' || c == '\\' || c == '*') {
            *o++ = (char)c;
        } else {
            o += sprintf(o, "%%%02x", c);
        }
    }
    if (out) {
        *o = 0;
    }
    return out;
}

/* -------------------------------------------------------------- messages */

DBusMessage *dbus_message_new(int message_type)
{
    if (message_type < DBUS_MESSAGE_TYPE_METHOD_CALL || message_type > DBUS_MESSAGE_TYPE_SIGNAL) {
        return NULL;
    }
    return lmb_message_new(message_type);
}

DBusMessage *dbus_message_copy(const DBusMessage *m)
{
    DBusMessage *c = lmb_message_new(m->type);
    if (!c) {
        return NULL;
    }
    c->flags = m->flags;
    c->serial = m->serial;
    c->reply_serial = m->reply_serial;
    c->has_reply_serial = m->has_reply_serial;
    c->big = m->big;
    bool ok = lmb_message_set_str(&c->path, m->path) && lmb_message_set_str(&c->interface, m->interface)
              && lmb_message_set_str(&c->member, m->member) && lmb_message_set_str(&c->error_name, m->error_name)
              && lmb_message_set_str(&c->destination, m->destination)
              && lmb_message_set_str(&c->sender, m->sender) && lmb_message_set_str(&c->sig, m->sig);
    c->siglen = m->siglen;
    c->sigcap = m->siglen + 1;
    if (ok && m->blen) {
        c->body = malloc(m->blen);
        ok = c->body != NULL;
        if (ok) {
            memcpy(c->body, m->body, m->blen);
            c->blen = c->bcap = m->blen;
        }
    }
    if (ok && m->nfds) {
        c->fds = malloc(sizeof(int) * (size_t)m->nfds);
        ok = c->fds != NULL;
        for (int i = 0; ok && i < m->nfds; i++) {
            c->fds[i] = fcntl(m->fds[i], F_DUPFD_CLOEXEC, 3);
            if (c->fds[i] < 0) {
                ok = false;
            } else {
                c->nfds = i + 1;
            }
        }
    }
    if (!ok) {
        dbus_message_unref(c);
        return NULL;
    }
    return c;
}

DBusMessage *dbus_message_new_error_printf(DBusMessage *reply_to, const char *error_name,
                                           const char *format, ...)
{
    char *text = NULL;
    va_list ap;
    va_start(ap, format);
    int n = vasprintf(&text, format, ap);
    va_end(ap);
    if (n < 0) {
        return NULL;
    }
    DBusMessage *m = dbus_message_new_error(reply_to, error_name, text);
    free(text);
    return m;
}

const char *dbus_message_type_to_string(int type)
{
    switch (type) {
    case DBUS_MESSAGE_TYPE_METHOD_CALL: return "method_call";
    case DBUS_MESSAGE_TYPE_METHOD_RETURN: return "method_return";
    case DBUS_MESSAGE_TYPE_ERROR: return "error";
    case DBUS_MESSAGE_TYPE_SIGNAL: return "signal";
    default: return "invalid";
    }
}

int dbus_message_type_from_string(const char *s)
{
    for (int t = DBUS_MESSAGE_TYPE_METHOD_CALL; t <= DBUS_MESSAGE_TYPE_SIGNAL; t++) {
        if (strcmp(s, dbus_message_type_to_string(t)) == 0) {
            return t;
        }
    }
    return DBUS_MESSAGE_TYPE_INVALID;
}

const char *dbus_message_get_destination(DBusMessage *m) { return m->destination; }
dbus_uint32_t dbus_message_get_serial(DBusMessage *m) { return m->serial; }
dbus_uint32_t dbus_message_get_reply_serial(DBusMessage *m) { return m->has_reply_serial ? m->reply_serial : 0; }
dbus_bool_t dbus_message_get_auto_start(DBusMessage *m) { return (m->flags & MB_FLAG_NO_AUTOSTART) == 0; }
dbus_bool_t dbus_message_contains_unix_fds(DBusMessage *m) { return m->nfds > 0; }

static bool str_is(const char *have, const char *want)
{
    return have ? want && strcmp(have, want) == 0 : want == NULL;
}

dbus_bool_t dbus_message_has_destination(DBusMessage *m, const char *name) { return str_is(m->destination, name); }
dbus_bool_t dbus_message_has_path(DBusMessage *m, const char *path) { return str_is(m->path, path); }
dbus_bool_t dbus_message_has_sender(DBusMessage *m, const char *name) { return str_is(m->sender, name); }

dbus_bool_t dbus_message_is_method_call(DBusMessage *m, const char *iface, const char *method)
{
    return m->type == DBUS_MESSAGE_TYPE_METHOD_CALL && m->interface && m->member
           && strcmp(m->interface, iface) == 0 && strcmp(m->member, method) == 0;
}

/* Each setter checks the syntax the bus would check, so a bad value fails here. */
#define SETTER(fn, field, valid) \
    dbus_bool_t fn(DBusMessage *m, const char *value) \
    { \
        if (value && !valid(value)) { \
            return FALSE; \
        } \
        return lmb_message_set_str(&m->field, value); \
    }

SETTER(dbus_message_set_path, path, mb_valid_object_path)
SETTER(dbus_message_set_interface, interface, mb_valid_interface)
SETTER(dbus_message_set_member, member, mb_valid_member)
SETTER(dbus_message_set_error_name, error_name, mb_valid_interface)
SETTER(dbus_message_set_destination, destination, mb_valid_bus_name)
SETTER(dbus_message_set_sender, sender, mb_valid_bus_name)

dbus_bool_t dbus_message_set_reply_serial(DBusMessage *m, dbus_uint32_t serial)
{
    if (serial == 0) {
        return FALSE;
    }
    m->reply_serial = serial;
    m->has_reply_serial = true;
    return TRUE;
}

void dbus_message_set_serial(DBusMessage *m, dbus_uint32_t serial)
{
    m->serial = serial;
}

dbus_bool_t dbus_message_marshal(DBusMessage *m, char **marshalled_data_p, int *len_p)
{
    mb_msg *w = lmb_message_to_wire(m, m->serial ? m->serial : 1);
    if (!w) {
        return FALSE;
    }
    char *copy = malloc(w->len);
    if (copy) {
        memcpy(copy, w->data, w->len);
        *marshalled_data_p = copy;
        *len_p = (int)w->len;
    }
    mb_msg_unref(w);
    return copy != NULL;
}

DBusMessage *dbus_message_demarshal(const char *str, int len, DBusError *error)
{
    mb_msg view;
    const char *why = "invalid message";
    size_t total;
    if (len < 0 || mb_msg_peek((const uint8_t *)str, (size_t)len, &total) != MB_PARSE_OK
        || total != (size_t)len || mb_msg_view((const uint8_t *)str, total, &view, &why) != MB_PARSE_OK
        || view.unix_fds) {
        lmb_set_error(error, DBUS_ERROR_INVALID_ARGS, "Could not demarshal the message: %s", why);
        return NULL;
    }
    DBusMessage *m = lmb_message_from_wire(&view, (const uint8_t *)str, NULL, 0);
    if (!m) {
        lmb_set_error(error, DBUS_ERROR_NO_MEMORY, "Out of memory");
    }
    return m;
}

void dbus_message_set_auto_start(DBusMessage *m, dbus_bool_t auto_start)
{
    if (auto_start) {
        m->flags &= (uint8_t)~MB_FLAG_NO_AUTOSTART;
    } else {
        m->flags |= MB_FLAG_NO_AUTOSTART;
    }
}

/* Private libdbus helper that dbus-send prints as the reply time. */
DBUS_EXPORT void _dbus_get_real_time(long *tv_sec, long *tv_usec)
{
    struct timespec ts;
    clock_gettime(CLOCK_REALTIME, &ts);
    *tv_sec = ts.tv_sec;
    *tv_usec = ts.tv_nsec / 1000;
}
