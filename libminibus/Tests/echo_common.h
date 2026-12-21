/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Written against the plain libdbus API only, so the same source builds
 * against libminibus and against the real libdbus. That lets the tests pair
 * either library with the other over the minibus daemon. */

#ifndef ECHO_COMMON_H
#define ECHO_COMMON_H

#include <dbus/dbus.h>
#include <stdio.h>
#include <string.h>

/* Append the printable form of every remaining value of a level to out. */
static void dump_level(DBusMessageIter *it, char *out, size_t cap)
{
    int t;
    while ((t = dbus_message_iter_get_arg_type(it)) != DBUS_TYPE_INVALID) {
        size_t n = strlen(out);
        DBusBasicValue v;
        DBusMessageIter sub;
        char *sig;
        switch (t) {
        case DBUS_TYPE_BYTE: case DBUS_TYPE_BOOLEAN: case DBUS_TYPE_INT16: case DBUS_TYPE_UINT16:
        case DBUS_TYPE_INT32: case DBUS_TYPE_UINT32: case DBUS_TYPE_INT64: case DBUS_TYPE_UINT64:
        case DBUS_TYPE_DOUBLE:
            memset(&v, 0, sizeof v);
            dbus_message_iter_get_basic(it, &v);
            {
                long long ll = 0;
                switch (t) {
                case DBUS_TYPE_BYTE: ll = v.byt; break;
                case DBUS_TYPE_INT16: ll = v.i16; break;
                case DBUS_TYPE_UINT16: ll = v.u16; break;
                case DBUS_TYPE_INT32: ll = v.i32; break;
                case DBUS_TYPE_BOOLEAN: case DBUS_TYPE_UINT32: ll = v.u32; break;
                case DBUS_TYPE_INT64: ll = v.i64; break;
                case DBUS_TYPE_UINT64: ll = (long long)v.u64; break;
                default: ll = (long long)(v.dbl * 1000); break;
                }
                snprintf(out + n, cap - n, "%c:%lld;", t, ll);
            }
            break;
        case DBUS_TYPE_STRING: case DBUS_TYPE_OBJECT_PATH: case DBUS_TYPE_SIGNATURE:
            dbus_message_iter_get_basic(it, &v);
            snprintf(out + n, cap - n, "%c:%s;", t, v.str);
            break;
        case DBUS_TYPE_ARRAY:
            strncat(out, "[", cap - n - 1);
            dbus_message_iter_recurse(it, &sub);
            dump_level(&sub, out, cap);
            strncat(out, "]", cap - strlen(out) - 1);
            break;
        case DBUS_TYPE_VARIANT:
            dbus_message_iter_recurse(it, &sub);
            sig = dbus_message_iter_get_signature(&sub);
            snprintf(out + n, cap - n, "<%s:", sig);
            dbus_free(sig);
            dump_level(&sub, out, cap);
            strncat(out, ">", cap - strlen(out) - 1);
            break;
        case DBUS_TYPE_STRUCT:
            strncat(out, "(", cap - n - 1);
            dbus_message_iter_recurse(it, &sub);
            dump_level(&sub, out, cap);
            strncat(out, ")", cap - strlen(out) - 1);
            break;
        case DBUS_TYPE_DICT_ENTRY:
            strncat(out, "{", cap - n - 1);
            dbus_message_iter_recurse(it, &sub);
            dump_level(&sub, out, cap);
            strncat(out, "}", cap - strlen(out) - 1);
            break;
        default:
            snprintf(out + n, cap - n, "?%d;", t);
            return;
        }
        dbus_message_iter_next(it);
    }
}

__attribute__((unused)) static void dump_message(DBusMessage *m, char *out, size_t cap)
{
    DBusMessageIter it;
    out[0] = 0;
    snprintf(out, cap, "%s|", dbus_message_get_signature(m));
    if (dbus_message_iter_init(m, &it)) {
        dump_level(&it, out, cap);
    }
}

/* Copy every remaining value of a level, walking its signature in step. */
__attribute__((unused)) static int copy_level(DBusMessageIter *in, DBusMessageIter *out, DBusSignatureIter *si, int arr)
{
    int t;
    while ((t = dbus_message_iter_get_arg_type(in)) != DBUS_TYPE_INVALID) {
        if (dbus_type_is_basic(t)) {
            DBusBasicValue v;
            memset(&v, 0, sizeof v);
            dbus_message_iter_get_basic(in, &v);
            if (!dbus_message_iter_append_basic(out, t, &v)) {
                return 0;
            }
        } else {
            DBusMessageIter ri, wo;
            DBusSignatureIter inner;
            char *s = NULL;
            dbus_message_iter_recurse(in, &ri);
            if (t == DBUS_TYPE_VARIANT) {
                s = dbus_message_iter_get_signature(&ri);
                dbus_signature_iter_init(&inner, s);
                if (!dbus_message_iter_open_container(out, t, s, &wo)
                    || !copy_level(&ri, &wo, &inner, 0)) {
                    return 0;
                }
            } else {
                dbus_signature_iter_recurse(si, &inner);
                if (t == DBUS_TYPE_ARRAY) {
                    s = dbus_signature_iter_get_signature(&inner);
                }
                if (!dbus_message_iter_open_container(out, t, s, &wo)
                    || !copy_level(&ri, &wo, &inner, t == DBUS_TYPE_ARRAY)) {
                    return 0;
                }
            }
            dbus_free(s);
            if (!dbus_message_iter_close_container(out, &wo)) {
                return 0;
            }
        }
        dbus_message_iter_next(in);
        if (!arr) {
            dbus_signature_iter_next(si);
        }
    }
    return 1;
}

#endif
