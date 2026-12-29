/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A stand-in for a media player on the session bus (MPRIS): it owns
 * org.mpris.MediaPlayer2.NAME, answers Get and GetAll for the root and
 * Player interfaces, takes the six transport methods and tells of every
 * change with PropertiesChanged, as VLC, mpv or a browser do.  It makes no
 * sound.
 *
 *   mpris-client [--name NAME] [--identity TEXT] [--status Playing|Paused|Stopped]
 *                [--title TEXT] [--artist TEXT]... [--odd] [--invalidate]
 *
 * --odd answers with the wrong types (a number as Identity, a struct as
 * PlaybackStatus, numbers as artists, a property nobody knows);
 * --invalidate names changed properties without their values.
 *
 * stdout, one line each, flushed at once:
 *   service NAME      the bus name it owns
 *   ready             it answers
 *   command METHOD    a transport method arrived
 * stdin, one line each: "status S", "title T", "quit"; without input
 * it runs until it is ended.
 */

#define _POSIX_C_SOURCE 200809L

#include <dbus/dbus.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define PATH "/org/mpris/MediaPlayer2"
#define ROOT "org.mpris.MediaPlayer2"
#define PLAYER "org.mpris.MediaPlayer2.Player"
#define PROPERTIES "org.freedesktop.DBus.Properties"

static char identity[128] = "Mpris Client";
static char status[16] = "Stopped";
static char title[128] = "";
static const char *artists[8];
static int artist_count;
static int odd;
static int invalidate;

static void say(const char *format, const char *text)
{
    printf(format, text);
    putchar('\n');
    fflush(stdout);
}

static void append_string_variant(DBusMessageIter *dict, const char *key, const char *value)
{
    DBusMessageIter entry, variant;
    dbus_message_iter_open_container(dict, DBUS_TYPE_DICT_ENTRY, NULL, &entry);
    dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &key);
    dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT, "s", &variant);
    dbus_message_iter_append_basic(&variant, DBUS_TYPE_STRING, &value);
    dbus_message_iter_close_container(&entry, &variant);
    dbus_message_iter_close_container(dict, &entry);
}

static void append_int_variant(DBusMessageIter *dict, const char *key, dbus_int32_t value)
{
    DBusMessageIter entry, variant;
    dbus_message_iter_open_container(dict, DBUS_TYPE_DICT_ENTRY, NULL, &entry);
    dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &key);
    dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT, "i", &variant);
    dbus_message_iter_append_basic(&variant, DBUS_TYPE_INT32, &value);
    dbus_message_iter_close_container(&entry, &variant);
    dbus_message_iter_close_container(dict, &entry);
}

static void append_status(DBusMessageIter *dict)
{
    if (!odd) {
        append_string_variant(dict, "PlaybackStatus", status);
        return;
    }
    DBusMessageIter entry, variant, fields;
    const char *key = "PlaybackStatus";
    dbus_int32_t number = 7;
    const char *text = status;
    dbus_message_iter_open_container(dict, DBUS_TYPE_DICT_ENTRY, NULL, &entry);
    dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &key);
    dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT, "(is)", &variant);
    dbus_message_iter_open_container(&variant, DBUS_TYPE_STRUCT, NULL, &fields);
    dbus_message_iter_append_basic(&fields, DBUS_TYPE_INT32, &number);
    dbus_message_iter_append_basic(&fields, DBUS_TYPE_STRING, &text);
    dbus_message_iter_close_container(&variant, &fields);
    dbus_message_iter_close_container(&entry, &variant);
    dbus_message_iter_close_container(dict, &entry);
}

static void append_metadata(DBusMessageIter *dict)
{
    DBusMessageIter entry, variant, metadata, item, inner, list;
    const char *key = "Metadata";
    const char *artist_key = "xesam:artist";
    dbus_message_iter_open_container(dict, DBUS_TYPE_DICT_ENTRY, NULL, &entry);
    dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &key);
    dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT, "a{sv}", &variant);
    dbus_message_iter_open_container(&variant, DBUS_TYPE_ARRAY, "{sv}", &metadata);
    if (title[0] != '\0') {
        append_string_variant(&metadata, "xesam:title", title);
    }
    dbus_message_iter_open_container(&metadata, DBUS_TYPE_DICT_ENTRY, NULL, &item);
    dbus_message_iter_append_basic(&item, DBUS_TYPE_STRING, &artist_key);
    dbus_message_iter_open_container(&item, DBUS_TYPE_VARIANT, odd ? "ai" : "as", &inner);
    dbus_message_iter_open_container(&inner, DBUS_TYPE_ARRAY, odd ? "i" : "s", &list);
    for (int i = 0; i < artist_count; i++) {
        if (odd) {
            dbus_int32_t number = i;
            dbus_message_iter_append_basic(&list, DBUS_TYPE_INT32, &number);
        } else {
            dbus_message_iter_append_basic(&list, DBUS_TYPE_STRING, &artists[i]);
        }
    }
    dbus_message_iter_close_container(&inner, &list);
    dbus_message_iter_close_container(&item, &inner);
    dbus_message_iter_close_container(&metadata, &item);
    dbus_message_iter_close_container(&variant, &metadata);
    dbus_message_iter_close_container(&entry, &variant);
    dbus_message_iter_close_container(dict, &entry);
}

static void append_properties(DBusMessageIter *iter, const char *interface)
{
    DBusMessageIter dict;
    dbus_message_iter_open_container(iter, DBUS_TYPE_ARRAY, "{sv}", &dict);
    if (strcmp(interface, ROOT) == 0) {
        if (odd) {
            append_int_variant(&dict, "Identity", 42);
        } else if (identity[0] != '\0') {
            append_string_variant(&dict, "Identity", identity);
        }
        append_string_variant(&dict, "DesktopEntry", "mpris-client");
    } else if (strcmp(interface, PLAYER) == 0) {
        append_status(&dict);
        append_metadata(&dict);
        append_int_variant(&dict, "Rate", 1);
        if (odd) {
            append_string_variant(&dict, "NobodyKnowsThis", "odd");
        }
    }
    dbus_message_iter_close_container(iter, &dict);
}

static void changed(DBusConnection *connection)
{
    DBusMessage *signal = dbus_message_new_signal(PATH, PROPERTIES, "PropertiesChanged");
    DBusMessageIter iter, dict, names;
    const char *interface = PLAYER;
    dbus_message_iter_init_append(signal, &iter);
    dbus_message_iter_append_basic(&iter, DBUS_TYPE_STRING, &interface);
    dbus_message_iter_open_container(&iter, DBUS_TYPE_ARRAY, "{sv}", &dict);
    if (!invalidate) {
        append_status(&dict);
        append_metadata(&dict);
    }
    dbus_message_iter_close_container(&iter, &dict);
    dbus_message_iter_open_container(&iter, DBUS_TYPE_ARRAY, "s", &names);
    if (invalidate) {
        const char *a = "PlaybackStatus";
        const char *b = "Metadata";
        dbus_message_iter_append_basic(&names, DBUS_TYPE_STRING, &a);
        dbus_message_iter_append_basic(&names, DBUS_TYPE_STRING, &b);
    }
    dbus_message_iter_close_container(&iter, &names);
    dbus_connection_send(connection, signal, NULL);
    dbus_connection_flush(connection);
    dbus_message_unref(signal);
}

static void set_status(DBusConnection *connection, const char *value)
{
    snprintf(status, sizeof status, "%s", value);
    changed(connection);
}

static DBusHandlerResult message(DBusConnection *connection, DBusMessage *call, void *data)
{
    (void)data;
    const char *interface = dbus_message_get_interface(call);
    const char *member = dbus_message_get_member(call);
    if (interface == NULL || member == NULL) {
        return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    }
    DBusMessage *reply = NULL;
    if (strcmp(interface, PROPERTIES) == 0 && strcmp(member, "GetAll") == 0) {
        const char *which = "";
        dbus_message_get_args(call, NULL, DBUS_TYPE_STRING, &which, DBUS_TYPE_INVALID);
        reply = dbus_message_new_method_return(call);
        DBusMessageIter iter;
        dbus_message_iter_init_append(reply, &iter);
        append_properties(&iter, which);
    } else if (strcmp(interface, PLAYER) == 0) {
        say("command %s", member);
        if (strcmp(member, "Play") == 0) {
            set_status(connection, "Playing");
        } else if (strcmp(member, "Pause") == 0) {
            set_status(connection, "Paused");
        } else if (strcmp(member, "PlayPause") == 0) {
            set_status(connection, strcmp(status, "Playing") == 0 ? "Paused" : "Playing");
        } else if (strcmp(member, "Stop") == 0) {
            set_status(connection, "Stopped");
        }
        reply = dbus_message_new_method_return(call);
    } else {
        return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    }
    if (!dbus_message_get_no_reply(call)) {
        dbus_connection_send(connection, reply, NULL);
    }
    dbus_message_unref(reply);
    return DBUS_HANDLER_RESULT_HANDLED;
}

int main(int argc, char **argv)
{
    char name[160] = "org.mpris.MediaPlayer2.mprisclient";
    for (int i = 1; i < argc; i++) {
        const char *next = i + 1 < argc ? argv[i + 1] : "";
        if (strcmp(argv[i], "--name") == 0) {
            snprintf(name, sizeof name, "org.mpris.MediaPlayer2.%s", next);
            i++;
        } else if (strcmp(argv[i], "--identity") == 0) {
            snprintf(identity, sizeof identity, "%s", next);
            i++;
        } else if (strcmp(argv[i], "--status") == 0) {
            snprintf(status, sizeof status, "%s", next);
            i++;
        } else if (strcmp(argv[i], "--title") == 0) {
            snprintf(title, sizeof title, "%s", next);
            i++;
        } else if (strcmp(argv[i], "--artist") == 0 && artist_count < 8) {
            artists[artist_count++] = next;
            i++;
        } else if (strcmp(argv[i], "--odd") == 0) {
            odd = 1;
        } else if (strcmp(argv[i], "--invalidate") == 0) {
            invalidate = 1;
        } else {
            fprintf(stderr, "mpris-client: unknown option %s\n", argv[i]);
            return 64;
        }
    }
    DBusError error;
    dbus_error_init(&error);
    DBusConnection *connection = dbus_bus_get(DBUS_BUS_SESSION, &error);
    if (connection == NULL) {
        fprintf(stderr, "mpris-client: no session bus: %s\n", error.message);
        return 1;
    }
    static const DBusObjectPathVTable table = { NULL, message, NULL, NULL, NULL, NULL };
    dbus_connection_register_object_path(connection, PATH, &table, NULL);
    if (dbus_bus_request_name(connection, name, DBUS_NAME_FLAG_DO_NOT_QUEUE, &error) != 1) {
        fprintf(stderr, "mpris-client: cannot own %s\n", name);
        return 1;
    }
    say("service %s", name);
    say("%s", "ready");
    char line[256];
    int input_open = 1;
    for (;;) {
        if (!dbus_connection_read_write_dispatch(connection, 50)) {
            return 0;
        }
        struct pollfd input = { STDIN_FILENO, POLLIN, 0 };
        if (!input_open || poll(&input, 1, 0) <= 0) {
            continue;
        }
        /* Without input (started in the background) it runs until killed. */
        if (fgets(line, sizeof line, stdin) == NULL) {
            input_open = 0;
            continue;
        }
        if (strncmp(line, "quit", 4) == 0) {
            return 0;
        }
        line[strcspn(line, "\n")] = '\0';
        if (strncmp(line, "status ", 7) == 0) {
            set_status(connection, line + 7);
        } else if (strncmp(line, "title ", 6) == 0) {
            snprintf(title, sizeof title, "%s", line + 6);
            changed(connection);
        }
    }
}
