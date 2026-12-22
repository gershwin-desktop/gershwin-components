/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "internal.h"

#include <stdarg.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

/* ---------------------------------------------------------------- errors */

void dbus_error_init(DBusError *error)
{
    if (!error) {
        return;
    }
    memset(error, 0, sizeof *error);
}

void dbus_error_free(DBusError *error)
{
    if (!error) {
        return;
    }
    free((char *)error->name);
    free((char *)error->message);
    dbus_error_init(error);
}

dbus_bool_t dbus_error_is_set(const DBusError *error)
{
    return error && error->name != NULL;
}

static void set_error_v(DBusError *error, const char *name, const char *fmt, va_list ap)
{
    if (!error) {
        return;
    }
    dbus_error_free(error);
    char *msg = NULL;
    if (fmt == NULL || vasprintf(&msg, fmt, ap) < 0) {
        msg = NULL;
    }
    error->name = strdup(name);
    error->message = msg;
}

void dbus_set_error(DBusError *error, const char *name, const char *format, ...)
{
    va_list ap;
    va_start(ap, format);
    set_error_v(error, name, format, ap);
    va_end(ap);
}

bool lmb_set_error(DBusError *e, const char *name, const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    set_error_v(e, name, fmt, ap);
    va_end(ap);
    return false;
}

dbus_bool_t dbus_set_error_from_message(DBusError *error, DBusMessage *m)
{
    if (m->type != DBUS_MESSAGE_TYPE_ERROR) {
        return FALSE;
    }
    const char *text = NULL;
    if (m->sig[0] == 's') {
        DBusMessageIter it;
        dbus_message_iter_init(m, &it);
        dbus_message_iter_get_basic(&it, &text);
    }
    dbus_set_error(error, m->error_name ? m->error_name : DBUS_ERROR_FAILED, "%s", text ? text : "");
    return TRUE;
}

/* ---------------------------------------------------------------- memory */

void dbus_free(void *memory)
{
    free(memory);
}

void dbus_free_string_array(char **str_array)
{
    if (!str_array) {
        return;
    }
    for (char **p = str_array; *p; p++) {
        free(*p);
    }
    free(str_array);
}

/* Every connection has its own lock, so there is nothing to switch on. */
dbus_bool_t dbus_threads_init_default(void)
{
    return TRUE;
}

int64_t lmb_now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

bool lmb_host_big(void)
{
    const uint16_t one = 1;
    return *(const uint8_t *)&one == 0;
}

char *dbus_get_local_machine_id(void)
{
    static const char *paths[] = { "/etc/machine-id", "/var/lib/dbus/machine-id",
                                   "/var/db/dbus/machine-id", NULL };
    for (int i = 0; paths[i]; i++) {
        FILE *f = fopen(paths[i], "r");
        if (!f) {
            continue;
        }
        char buf[64] = { 0 };
        size_t n = fread(buf, 1, sizeof buf - 1, f);
        fclose(f);
        bool ok = n >= 32;
        for (int k = 0; ok && k < 32; k++) {
            ok = (buf[k] >= '0' && buf[k] <= '9') || (buf[k] >= 'a' && buf[k] <= 'f');
        }
        if (ok) {
            buf[32] = 0;
            return strdup(buf);
        }
    }
    return NULL;
}

/* ------------------------------------------------------------ validation */

dbus_bool_t dbus_validate_path(const char *path, DBusError *error)
{
    if (path && mb_valid_object_path(path)) {
        return TRUE;
    }
    lmb_set_error(error, DBUS_ERROR_INVALID_ARGS, "Invalid object path");
    return FALSE;
}

dbus_bool_t dbus_validate_bus_name(const char *name, DBusError *error)
{
    if (name && mb_valid_bus_name(name)) {
        return TRUE;
    }
    lmb_set_error(error, DBUS_ERROR_INVALID_ARGS, "Invalid bus name");
    return FALSE;
}

dbus_bool_t dbus_signature_validate(const char *signature, DBusError *error)
{
    if (signature && mb_valid_signature(signature, strlen(signature))) {
        return TRUE;
    }
    lmb_set_error(error, DBUS_ERROR_INVALID_SIGNATURE, "Invalid signature");
    return FALSE;
}

dbus_bool_t dbus_signature_validate_single(const char *signature, DBusError *error)
{
    if (signature && mb_valid_single_type(signature, strlen(signature))) {
        return TRUE;
    }
    lmb_set_error(error, DBUS_ERROR_INVALID_SIGNATURE, "Not a single complete type");
    return FALSE;
}

dbus_bool_t dbus_type_is_basic(int typecode)
{
    return typecode != 0 && strchr("ybnqiuxtdsogh", typecode) != NULL;
}

dbus_bool_t dbus_type_is_container(int typecode)
{
    return typecode != 0 && strchr("arev", typecode) != NULL;
}

dbus_bool_t dbus_type_is_fixed(int typecode)
{
    return typecode != 0 && strchr("ybnqiuxtdh", typecode) != NULL;
}

dbus_bool_t dbus_type_is_valid(int typecode)
{
    return dbus_type_is_basic(typecode) || dbus_type_is_container(typecode);
}

/* ------------------------------------------------------------ signatures */

int lmb_type_code(char c)
{
    return c == '(' ? DBUS_TYPE_STRUCT : c == '{' ? DBUS_TYPE_DICT_ENTRY : (int)(unsigned char)c;
}

const char *lmb_type_end(const char *s, const char *end)
{
    if (s >= end) {
        return end;
    }
    switch (*s) {
    case 'a':
        return lmb_type_end(s + 1, end);
    case '(':
    case '{': {
        char close = *s == '(' ? ')' : '}';
        const char *p = s + 1;
        while (p < end && *p != close) {
            p = lmb_type_end(p, end);
        }
        return p < end ? p + 1 : end;
    }
    default:
        return s + 1;
    }
}

size_t lmb_type_align(char c)
{
    switch (c) {
    case 'n': case 'q':
        return 2;
    case 'i': case 'u': case 'b': case 'h': case 's': case 'o': case 'a':
        return 4;
    case 'x': case 't': case 'd': case '(': case '{':
        return 8;
    default:
        return 1;
    }
}

typedef struct { const char *pos, *end; } sigit;

void dbus_signature_iter_init(DBusSignatureIter *iter, const char *signature)
{
    sigit *s = (sigit *)iter;
    s->pos = signature;
    s->end = signature + strlen(signature);
}

int dbus_signature_iter_get_current_type(const DBusSignatureIter *iter)
{
    const sigit *s = (const sigit *)iter;
    return s->pos >= s->end ? DBUS_TYPE_INVALID : lmb_type_code(*s->pos);
}

char *dbus_signature_iter_get_signature(const DBusSignatureIter *iter)
{
    const sigit *s = (const sigit *)iter;
    return strndup(s->pos, (size_t)(lmb_type_end(s->pos, s->end) - s->pos));
}

dbus_bool_t dbus_signature_iter_next(DBusSignatureIter *iter)
{
    sigit *s = (sigit *)iter;
    if (s->pos >= s->end) {
        return FALSE;
    }
    s->pos = lmb_type_end(s->pos, s->end);
    return s->pos < s->end;
}

void dbus_signature_iter_recurse(const DBusSignatureIter *iter, DBusSignatureIter *subiter)
{
    const sigit *s = (const sigit *)iter;
    sigit sub;
    const char *te = lmb_type_end(s->pos, s->end);
    if (*s->pos == 'a') {
        sub.pos = s->pos + 1;
        sub.end = te;
    } else {
        sub.pos = s->pos + 1;
        sub.end = te - 1;
    }
    *(sigit *)subiter = sub;
}
