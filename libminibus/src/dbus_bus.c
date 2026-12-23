/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Talking to the message bus itself (org.freedesktop.DBus). */

#include "internal.h"

#include <string.h>
#include <sys/stat.h>

/* Same default as the minibus daemon, so both ends agree without configuration. */
static const char *system_bus_default(void)
{
    struct stat st;
    return (stat("/run", &st) == 0 && S_ISDIR(st.st_mode)) ? "unix:path=/run/dbus/system_bus_socket"
                                                             : "unix:path=/var/run/dbus/system_bus_socket";
}

static const char *bus_address(DBusBusType type, DBusError *error)
{
    const char *a;
    switch (type) {
    case DBUS_BUS_SESSION:
        a = getenv("DBUS_SESSION_BUS_ADDRESS");
        if (!a || !*a) {
            lmb_set_error(error, DBUS_ERROR_NO_SERVER, "DBUS_SESSION_BUS_ADDRESS is not set");
            return NULL;
        }
        return a;
    case DBUS_BUS_SYSTEM:
        a = getenv("DBUS_SYSTEM_BUS_ADDRESS");
        return (a && *a) ? a : system_bus_default();
    default:
        lmb_set_error(error, DBUS_ERROR_NOT_SUPPORTED, "The starter bus is not supported");
        return NULL;
    }
}

static DBusMessage *bus_call(const char *member)
{
    return dbus_message_new_method_call(DBUS_SERVICE_DBUS, DBUS_PATH_DBUS, DBUS_INTERFACE_DBUS, member);
}

dbus_bool_t dbus_bus_register(DBusConnection *c, DBusError *error)
{
    if (dbus_bus_get_unique_name(c)) {
        return TRUE;
    }
    DBusMessage *hello = bus_call("Hello");
    DBusMessage *reply = hello ? dbus_connection_send_with_reply_and_block(c, hello, -1, error) : NULL;
    dbus_message_unref(hello);
    const char *name = NULL;
    if (!reply || !dbus_message_get_args(reply, error, DBUS_TYPE_STRING, &name, DBUS_TYPE_INVALID)) {
        if (reply) {
            dbus_message_unref(reply);
        } else if (!dbus_error_is_set(error)) {
            lmb_set_error(error, DBUS_ERROR_FAILED, "Could not say Hello to the bus");
        }
        return FALSE;
    }
    lmb_connection_set_unique_name(c, name);
    dbus_message_unref(reply);
    return TRUE;
}

static DBusConnection *open_bus(DBusBusType type, DBusError *error)
{
    const char *addr = bus_address(type, error);
    if (!addr) {
        return NULL;
    }
    DBusConnection *c = lmb_connection_open(addr, error);
    if (c && !dbus_bus_register(c, error)) {
        dbus_connection_close(c);
        dbus_connection_unref(c);
        return NULL;
    }
    return c;
}

int dbus_bus_release_name(DBusConnection *c, const char *name, DBusError *error)
{
    if (!name || !mb_valid_well_known_name(name)) {
        lmb_set_error(error, DBUS_ERROR_INVALID_ARGS, "Invalid bus name");
        return -1;
    }
    DBusMessage *m = bus_call("ReleaseName");
    if (!m || !dbus_message_append_args(m, DBUS_TYPE_STRING, &name, DBUS_TYPE_INVALID)) {
        dbus_message_unref(m);
        lmb_set_error(error, DBUS_ERROR_NO_MEMORY, "Out of memory");
        return -1;
    }
    DBusMessage *r = dbus_connection_send_with_reply_and_block(c, m, -1, error);
    dbus_message_unref(m);
    if (!r) {
        return -1;
    }
    dbus_uint32_t code = 0;
    int ret = dbus_message_get_args(r, error, DBUS_TYPE_UINT32, &code, DBUS_TYPE_INVALID) ? (int)code : -1;
    dbus_message_unref(r);
    return ret;
}

DBusConnection *dbus_bus_get_private(DBusBusType type, DBusError *error)
{
    return open_bus(type, error);
}

DBusConnection *dbus_bus_get(DBusBusType type, DBusError *error)
{
    if (type != DBUS_BUS_SESSION && type != DBUS_BUS_SYSTEM) {
        lmb_set_error(error, DBUS_ERROR_NOT_SUPPORTED, "The starter bus is not supported");
        return NULL;
    }
    DBusConnection *c = lmb_shared_ref((int)type);
    if (c) {
        return c;
    }
    c = open_bus(type, error);
    if (!c) {
        return NULL;
    }
    /* A bus that goes away takes its clients with it, as with libdbus. */
    dbus_connection_set_exit_on_disconnect(c, TRUE);
    if (!lmb_shared_store((int)type, c)) {
        dbus_connection_close(c);
        dbus_connection_unref(c);
        c = lmb_shared_ref((int)type);
        if (!c) {
            lmb_set_error(error, DBUS_ERROR_FAILED, "The shared connection went away");
        }
    }
    return c;
}

int dbus_bus_request_name(DBusConnection *c, const char *name, unsigned int flags, DBusError *error)
{
    if (!name || !mb_valid_well_known_name(name)) {
        lmb_set_error(error, DBUS_ERROR_INVALID_ARGS, "Invalid bus name");
        return -1;
    }
    DBusMessage *m = bus_call("RequestName");
    if (!m || !dbus_message_append_args(m, DBUS_TYPE_STRING, &name, DBUS_TYPE_UINT32, &flags,
                                        DBUS_TYPE_INVALID)) {
        dbus_message_unref(m);
        lmb_set_error(error, DBUS_ERROR_NO_MEMORY, "Out of memory");
        return -1;
    }
    DBusMessage *r = dbus_connection_send_with_reply_and_block(c, m, -1, error);
    dbus_message_unref(m);
    if (!r) {
        return -1;
    }
    dbus_uint32_t code = 0;
    int ret = dbus_message_get_args(r, error, DBUS_TYPE_UINT32, &code, DBUS_TYPE_INVALID) ? (int)code : -1;
    dbus_message_unref(r);
    return ret;
}

dbus_bool_t dbus_bus_name_has_owner(DBusConnection *c, const char *name, DBusError *error)
{
    if (!name || !mb_valid_bus_name(name)) {
        lmb_set_error(error, DBUS_ERROR_INVALID_ARGS, "Invalid bus name");
        return FALSE;
    }
    DBusMessage *m = bus_call("NameHasOwner");
    if (!m || !dbus_message_append_args(m, DBUS_TYPE_STRING, &name, DBUS_TYPE_INVALID)) {
        dbus_message_unref(m);
        lmb_set_error(error, DBUS_ERROR_NO_MEMORY, "Out of memory");
        return FALSE;
    }
    DBusMessage *r = dbus_connection_send_with_reply_and_block(c, m, -1, error);
    dbus_message_unref(m);
    if (!r) {
        return FALSE;
    }
    dbus_bool_t has = FALSE;
    if (!dbus_message_get_args(r, error, DBUS_TYPE_BOOLEAN, &has, DBUS_TYPE_INVALID)) {
        has = FALSE;
    }
    dbus_message_unref(r);
    return has;
}

/* With no error to fill in the caller is not interested in the answer, so the
 * call is sent without waiting for one. */
static void match_call(DBusConnection *c, const char *member, const char *rule, DBusError *error)
{
    DBusMessage *m = bus_call(member);
    if (!m || !dbus_message_append_args(m, DBUS_TYPE_STRING, &rule, DBUS_TYPE_INVALID)) {
        dbus_message_unref(m);
        lmb_set_error(error, DBUS_ERROR_NO_MEMORY, "Out of memory");
        return;
    }
    if (error) {
        DBusMessage *r = dbus_connection_send_with_reply_and_block(c, m, -1, error);
        if (r) {
            dbus_message_unref(r);
        }
    } else {
        dbus_message_set_no_reply(m, TRUE);
        dbus_connection_send(c, m, NULL);
    }
    dbus_message_unref(m);
}

void dbus_bus_add_match(DBusConnection *c, const char *rule, DBusError *error)
{
    match_call(c, "AddMatch", rule, error);
}

void dbus_bus_remove_match(DBusConnection *c, const char *rule, DBusError *error)
{
    match_call(c, "RemoveMatch", rule, error);
}
