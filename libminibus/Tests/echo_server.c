/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Owns io.test.Echo and answers Echo with a copy of its arguments. */

#include "echo_common.h"
#include <stdlib.h>
#include <time.h>

static int quit;

static DBusHandlerResult handler(DBusConnection *c, DBusMessage *m, void *data)
{
    (void)data;
    if (dbus_message_get_type(m) != DBUS_MESSAGE_TYPE_METHOD_CALL) {
        return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    }
    const char *member = dbus_message_get_member(m);
    if (strcmp(member, "Quit") == 0) {
        quit = 1;
        DBusMessage *r = dbus_message_new_method_return(m);
        dbus_connection_send(c, r, NULL);
        dbus_message_unref(r);
        dbus_connection_flush(c);
        return DBUS_HANDLER_RESULT_HANDLED;
    }
    if (strcmp(member, "Echo") != 0) {
        return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    }
    DBusMessage *r = dbus_message_new_method_return(m);
    DBusMessageIter in, out;
    DBusSignatureIter si;
    dbus_message_iter_init_append(r, &out);
    if (dbus_message_iter_init(m, &in)) {
        dbus_signature_iter_init(&si, dbus_message_get_signature(m));
        if (!copy_level(&in, &out, &si, 0)) {
            dbus_message_unref(r);
            r = dbus_message_new_error(m, DBUS_ERROR_FAILED, "copy failed");
        }
    }
    dbus_connection_send(c, r, NULL);
    dbus_message_unref(r);
    return DBUS_HANDLER_RESULT_HANDLED;
}

int main(void)
{
    DBusError err;
    dbus_error_init(&err);
    DBusConnection *c = dbus_bus_get_private(DBUS_BUS_SESSION, &err);
    if (!c) {
        fprintf(stderr, "server: %s\n", err.message);
        return 1;
    }
    static const DBusObjectPathVTable vt = { NULL, handler, NULL, NULL, NULL, NULL };
    if (!dbus_connection_register_object_path(c, "/echo", &vt, NULL)
        || dbus_bus_request_name(c, "io.test.Echo", DBUS_NAME_FLAG_DO_NOT_QUEUE, &err)
               != DBUS_REQUEST_NAME_REPLY_PRIMARY_OWNER) {
        fprintf(stderr, "server: could not take the name\n");
        return 1;
    }
    puts("ready");
    fflush(stdout);
    time_t start = time(NULL);
    while (!quit && time(NULL) - start < 60 && dbus_connection_read_write_dispatch(c, 100)) {
    }
    dbus_connection_close(c);
    dbus_connection_unref(c);
    return 0;
}
