/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Sends one message full of every kind of value to io.test.Echo and checks
 * that the answer is the same. Exits 0 when it is. */

#include "echo_common.h"
#include <stdlib.h>

#define OK(x) do { if (!(x)) { fprintf(stderr, "client: failed at line %d: %s\n", __LINE__, #x); exit(2); } } while (0)

static DBusMessage *build(void)
{
    DBusMessage *m = dbus_message_new_method_call("io.test.Echo", "/echo", "io.test.Echo", "Echo");
    DBusMessageIter it, a, d, v, s, vv;
    unsigned char y = 200;
    dbus_bool_t b = TRUE;
    dbus_int16_t n = -1234;
    dbus_uint16_t q = 54321;
    dbus_int32_t i = -123456;
    dbus_uint32_t u = 4000000000u;
    dbus_int64_t x = -(1LL << 40);
    dbus_uint64_t t = 1ULL << 63;
    double dd = 3.5;
    const char *str = "h\xc3\xa9llo";
    const char *path = "/a/b";
    const char *sig = "a{sv}";
    dbus_int32_t ints[] = { 1, -2, 3 };
    const dbus_int32_t *pints = ints;
    unsigned char bytes[] = { 9, 8, 7, 6, 5 };
    const unsigned char *pbytes = bytes;
    const char *key1 = "name", *key2 = "list", *val1 = "value";
    dbus_int32_t k = 42;
    dbus_uint32_t tail = 7;

    dbus_message_iter_init_append(m, &it);
#define APPEND(type, p) if (!dbus_message_iter_append_basic(&it, type, p)) { fputs("append " #type " failed\n", stderr); exit(2); }
    APPEND('y', &y) APPEND('b', &b) APPEND('n', &n) APPEND('q', &q) APPEND('i', &i)
    APPEND('u', &u) APPEND('x', &x) APPEND('t', &t) APPEND('d', &dd) APPEND('s', &str)
    APPEND('o', &path) APPEND('g', &sig)
    /* ai and ay through the fixed array calls */
    OK(dbus_message_iter_open_container(&it, 'a', "i", &a));
    OK(dbus_message_iter_append_fixed_array(&a, 'i', &pints, 3));
    OK(dbus_message_iter_close_container(&it, &a));
    OK(dbus_message_iter_open_container(&it, 'a', "y", &a));
    OK(dbus_message_iter_append_fixed_array(&a, 'y', &pbytes, 5));
    OK(dbus_message_iter_close_container(&it, &a));
    /* a{sv}: a string and a list of variants */
    OK(dbus_message_iter_open_container(&it, 'a', "{sv}", &a));
    OK(dbus_message_iter_open_container(&a, 'e', NULL, &d));
    OK(dbus_message_iter_append_basic(&d, 's', &key1));
    OK(dbus_message_iter_open_container(&d, 'v', "s", &v));
    OK(dbus_message_iter_append_basic(&v, 's', &val1));
    OK(dbus_message_iter_close_container(&d, &v));
    OK(dbus_message_iter_close_container(&a, &d));
    OK(dbus_message_iter_open_container(&a, 'e', NULL, &d));
    OK(dbus_message_iter_append_basic(&d, 's', &key2));
    OK(dbus_message_iter_open_container(&d, 'v', "av", &v));
    OK(dbus_message_iter_open_container(&v, 'a', "v", &s));
    OK(dbus_message_iter_open_container(&s, 'v', "i", &vv));
    OK(dbus_message_iter_append_basic(&vv, 'i', &k));
    OK(dbus_message_iter_close_container(&s, &vv));
    OK(dbus_message_iter_open_container(&s, 'v', "(is)", &vv));
    {
        DBusMessageIter st;
        OK(dbus_message_iter_open_container(&vv, 'r', NULL, &st));
        OK(dbus_message_iter_append_basic(&st, 'i', &k));
        OK(dbus_message_iter_append_basic(&st, 's', &str));
        OK(dbus_message_iter_close_container(&vv, &st));
    }
    OK(dbus_message_iter_close_container(&s, &vv));
    OK(dbus_message_iter_close_container(&v, &s));
    OK(dbus_message_iter_close_container(&d, &v));
    OK(dbus_message_iter_close_container(&a, &d));
    OK(dbus_message_iter_close_container(&it, &a));
    /* an empty array of structs aligns its (absent) elements to 8 */
    OK(dbus_message_iter_open_container(&it, 'a', "(yx)", &a));
    OK(dbus_message_iter_close_container(&it, &a));
    /* an array of structs with odd sizes */
    OK(dbus_message_iter_open_container(&it, 'a', "(yy)", &a));
    for (int j = 0; j < 3; j++) {
        DBusMessageIter st;
        unsigned char c1 = (unsigned char)j, c2 = (unsigned char)(j * 2);
        OK(dbus_message_iter_open_container(&a, 'r', NULL, &st));
        OK(dbus_message_iter_append_basic(&st, 'y', &c1));
        OK(dbus_message_iter_append_basic(&st, 'y', &c2));
        OK(dbus_message_iter_close_container(&a, &st));
    }
    OK(dbus_message_iter_close_container(&it, &a));
    /* an array of arrays of strings */
    OK(dbus_message_iter_open_container(&it, 'a', "as", &a));
    for (int j = 0; j < 2; j++) {
        DBusMessageIter in2;
        OK(dbus_message_iter_open_container(&a, 'a', "s", &in2));
        for (int l = 0; l <= j; l++) {
            OK(dbus_message_iter_append_basic(&in2, 's', &str));
        }
        OK(dbus_message_iter_close_container(&a, &in2));
    }
    OK(dbus_message_iter_close_container(&it, &a));
    APPEND('u', &tail)
    return m;
}

int main(void)
{
    DBusError err;
    dbus_error_init(&err);
    DBusConnection *c = dbus_bus_get_private(DBUS_BUS_SESSION, &err);
    if (!c) {
        fprintf(stderr, "client: %s\n", err.message);
        return 1;
    }
    DBusMessage *m = build();
    DBusMessage *r = dbus_connection_send_with_reply_and_block(c, m, 5000, &err);
    if (!r) {
        fprintf(stderr, "client: no reply: %s: %s\n", err.name, err.message);
        return 1;
    }
    char sent[8192], got[8192];
    dump_message(m, sent, sizeof sent);
    dump_message(r, got, sizeof got);
    if (strcmp(sent, got) != 0) {
        fprintf(stderr, "client: mismatch\n  sent %s\n  got  %s\n", sent, got);
        return 1;
    }
    /* A call that nobody handles must come back as UnknownMethod. */
    DBusMessage *bad = dbus_message_new_method_call("io.test.Echo", "/echo", "io.test.Echo", "Nope");
    DBusError e2;
    dbus_error_init(&e2);
    DBusMessage *r2 = dbus_connection_send_with_reply_and_block(c, bad, 5000, &e2);
    if (r2 || !dbus_error_is_set(&e2) || strcmp(e2.name, DBUS_ERROR_UNKNOWN_METHOD) != 0) {
        fprintf(stderr, "client: expected UnknownMethod, got %s\n", e2.name ? e2.name : "a reply");
        return 1;
    }
    puts("ok");
    dbus_connection_close(c);
    dbus_connection_unref(c);
    return 0;
}
