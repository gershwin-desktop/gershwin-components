/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A stand-in for a program with a freedesktop tray item (GTK, Qt and
 * Electron programs): the StatusNotifierItem interface at
 * /StatusNotifierItem under a bus name of its own, a DBusMenu menu at
 * /MenuBar, registered with the watcher (org.kde.StatusNotifierWatcher)
 * as soon as one is on the bus, and again when a new one comes.  Written
 * from the published specification.
 *
 * Switches:
 *   --id ID               the item's Id (default tray-client)
 *   --title TEXT          its Title (default Tray Client)
 *   --icon-name NAME      an icon name instead of the pixmaps
 *   --no-menu             no menu (Menu is "/NO_DBUSMENU")
 *   --item-is-menu        ItemIsMenu true
 *   --status STATUS       Passive, Active or NeedsAttention (default Active)
 *   --register-path       registers its object path, not its bus name
 *   --change-after MS     then: status NeedsAttention, Title "Changed",
 *                         the signals NewStatus, NewTitle, NewIcon
 *   --exit-after MS       ends by itself
 *
 * stdout, one line each, flushed at once:
 *   service NAME          the bus name it serves
 *   registered            the watcher took the registration
 *   activate X Y / context-menu X Y / secondary-activate X Y
 *   scroll DELTA ORIENTATION
 *   about-to-show ID      DBusMenu AboutToShow
 *   clicked ID            DBusMenu Event "clicked"
 *   changed               --change-after happened
 */

#define _POSIX_C_SOURCE 200809L

#include <dbus/dbus.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static const char *opt_id = "tray-client";
static const char *opt_title = "Tray Client";
static const char *opt_icon_name = "";
static const char *opt_status = "Active";
static int opt_menu = 1;
static int opt_item_is_menu;
static int opt_register_path;
static long opt_change_after = -1;
static long opt_exit_after = -1;

static const char *item_path = "/StatusNotifierItem";
static const char *menu_path = "/MenuBar";
static const char *watcher = "org.kde.StatusNotifierWatcher";
static DBusConnection *bus;
static char service_name[96];
static volatile sig_atomic_t quit_requested;

static void say(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void say(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    vprintf(fmt, ap);
    va_end(ap);
    putchar('\n');
    fflush(stdout);
}

static long now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000L + ts.tv_nsec / 1000000L;
}

static void send_and_free(DBusMessage *msg)
{
    if (msg != NULL) {
        dbus_connection_send(bus, msg, NULL);
        dbus_connection_flush(bus);
        dbus_message_unref(msg);
    }
}

/* ---- values ------------------------------------------------------------ */

static void open_entry(DBusMessageIter *dict, const char *key, const char *signature,
                       DBusMessageIter *entry, DBusMessageIter *var)
{
    dbus_message_iter_open_container(dict, DBUS_TYPE_DICT_ENTRY, NULL, entry);
    dbus_message_iter_append_basic(entry, DBUS_TYPE_STRING, &key);
    dbus_message_iter_open_container(entry, DBUS_TYPE_VARIANT, signature, var);
}

static void close_entry(DBusMessageIter *dict, DBusMessageIter *entry, DBusMessageIter *var)
{
    dbus_message_iter_close_container(entry, var);
    dbus_message_iter_close_container(dict, entry);
}

static void append_string(DBusMessageIter *it, const char *signature, const char *value)
{
    int type = signature[0] == 'o' ? DBUS_TYPE_OBJECT_PATH : DBUS_TYPE_STRING;
    dbus_message_iter_append_basic(it, type, &value);
}

static void prop_string(DBusMessageIter *dict, const char *key, const char *signature,
                        const char *value)
{
    DBusMessageIter entry, var;
    open_entry(dict, key, signature, &entry, &var);
    append_string(&var, signature, value);
    close_entry(dict, &entry, &var);
}

static void prop_bool(DBusMessageIter *dict, const char *key, int value)
{
    DBusMessageIter entry, var;
    dbus_bool_t b = value ? TRUE : FALSE;
    open_entry(dict, key, "b", &entry, &var);
    dbus_message_iter_append_basic(&var, DBUS_TYPE_BOOLEAN, &b);
    close_entry(dict, &entry, &var);
}

/* a(iiay): square pixmaps of each size, ARGB32 in network byte order, an
   opaque color (red before the change, green after) with a transparent
   border. */
static void append_pixmaps(DBusMessageIter *it, int changed)
{
    static const int sizes[] = { 16, 22, 32 };
    DBusMessageIter array;
    dbus_message_iter_open_container(it, DBUS_TYPE_ARRAY, "(iiay)", &array);
    if (opt_icon_name[0] == '\0') {
        for (size_t s = 0; s < sizeof(sizes) / sizeof(sizes[0]); s++) {
            dbus_int32_t size = sizes[s];
            unsigned char data[32 * 32 * 4];
            for (int y = 0; y < size; y++) {
                for (int x = 0; x < size; x++) {
                    unsigned char *p = data + 4 * (y * size + x);
                    int border = x == 0 || y == 0 || x == size - 1 || y == size - 1;
                    p[0] = border ? 0 : 255;
                    p[1] = border || changed ? 0 : 255;
                    p[2] = border || !changed ? 0 : 255;
                    p[3] = 0;
                }
            }
            const unsigned char *bytes = data;
            DBusMessageIter st, ay;
            dbus_message_iter_open_container(&array, DBUS_TYPE_STRUCT, NULL, &st);
            dbus_message_iter_append_basic(&st, DBUS_TYPE_INT32, &size);
            dbus_message_iter_append_basic(&st, DBUS_TYPE_INT32, &size);
            dbus_message_iter_open_container(&st, DBUS_TYPE_ARRAY, "y", &ay);
            dbus_message_iter_append_fixed_array(&ay, DBUS_TYPE_BYTE, &bytes, size * size * 4);
            dbus_message_iter_close_container(&st, &ay);
            dbus_message_iter_close_container(&array, &st);
        }
    }
    dbus_message_iter_close_container(it, &array);
}

static int changed_state;

static void append_item_properties(DBusMessageIter *it)
{
    DBusMessageIter dict, entry, var, tip;
    dbus_message_iter_open_container(it, DBUS_TYPE_ARRAY, "{sv}", &dict);
    prop_string(&dict, "Category", "s", "ApplicationStatus");
    prop_string(&dict, "Id", "s", opt_id);
    prop_string(&dict, "Title", "s", changed_state ? "Changed" : opt_title);
    prop_string(&dict, "Status", "s", changed_state ? "NeedsAttention" : opt_status);
    prop_string(&dict, "IconName", "s", opt_icon_name);
    prop_string(&dict, "AttentionIconName", "s", "");
    open_entry(&dict, "IconPixmap", "a(iiay)", &entry, &var);
    append_pixmaps(&var, changed_state);
    close_entry(&dict, &entry, &var);
    open_entry(&dict, "ToolTip", "(sa(iiay)ss)", &entry, &var);
    dbus_message_iter_open_container(&var, DBUS_TYPE_STRUCT, NULL, &tip);
    append_string(&tip, "s", "");
    DBusMessageIter none;
    dbus_message_iter_open_container(&tip, DBUS_TYPE_ARRAY, "(iiay)", &none);
    dbus_message_iter_close_container(&tip, &none);
    append_string(&tip, "s", "Tray Client Tip");
    append_string(&tip, "s", "Stand-in item");
    dbus_message_iter_close_container(&var, &tip);
    close_entry(&dict, &entry, &var);
    prop_bool(&dict, "ItemIsMenu", opt_item_is_menu);
    prop_string(&dict, "Menu", "o", opt_menu ? menu_path : "/NO_DBUSMENU");
    dbus_message_iter_close_container(it, &dict);
}

/* ---- the menu: Open (1), a separator (2), More (3) with Inner (4) ------ */

static void menu_properties(DBusMessageIter *it, int id)
{
    DBusMessageIter dict;
    dbus_message_iter_open_container(it, DBUS_TYPE_ARRAY, "{sv}", &dict);
    if (id == 1) {
        prop_string(&dict, "label", "s", "_Open Tray Client");
    } else if (id == 2) {
        prop_string(&dict, "type", "s", "separator");
    } else if (id == 3) {
        prop_string(&dict, "label", "s", "More");
        prop_string(&dict, "children-display", "s", "submenu");
    } else if (id == 4) {
        prop_string(&dict, "label", "s", "Inner");
    }
    dbus_message_iter_close_container(it, &dict);
}

static void append_menu_node(DBusMessageIter *it, int id)
{
    static const int top[] = { 1, 2, 3 };
    DBusMessageIter node, kids;
    dbus_int32_t wire = id;
    dbus_message_iter_open_container(it, DBUS_TYPE_STRUCT, NULL, &node);
    dbus_message_iter_append_basic(&node, DBUS_TYPE_INT32, &wire);
    menu_properties(&node, id);
    dbus_message_iter_open_container(&node, DBUS_TYPE_ARRAY, "v", &kids);
    const int *children = id == 0 ? top : id == 3 ? (const int[]){ 4 } : NULL;
    int count = id == 0 ? 3 : id == 3 ? 1 : 0;
    for (int i = 0; i < count; i++) {
        DBusMessageIter var;
        dbus_message_iter_open_container(&kids, DBUS_TYPE_VARIANT, "(ia{sv}av)", &var);
        append_menu_node(&var, children[i]);
        dbus_message_iter_close_container(&kids, &var);
    }
    dbus_message_iter_close_container(&node, &kids);
    dbus_message_iter_close_container(it, &node);
}

static void handle_menu(DBusMessage *call, const char *member)
{
    DBusMessageIter args, out;
    dbus_int32_t id = 0;
    if (dbus_message_iter_init(call, &args) && dbus_message_iter_get_arg_type(&args) == DBUS_TYPE_INT32) {
        dbus_message_iter_get_basic(&args, &id);
    }
    DBusMessage *reply = dbus_message_new_method_return(call);
    dbus_message_iter_init_append(reply, &out);
    if (strcmp(member, "GetLayout") == 0) {
        dbus_uint32_t revision = 1;
        dbus_message_iter_append_basic(&out, DBUS_TYPE_UINT32, &revision);
        append_menu_node(&out, id >= 0 && id <= 4 ? id : 0);
    } else if (strcmp(member, "AboutToShow") == 0) {
        dbus_bool_t no = FALSE;
        say("about-to-show %d", (int)id);
        dbus_message_iter_append_basic(&out, DBUS_TYPE_BOOLEAN, &no);
    } else if (strcmp(member, "Event") == 0) {
        const char *type = "";
        dbus_message_iter_next(&args);
        if (dbus_message_iter_get_arg_type(&args) == DBUS_TYPE_STRING) {
            dbus_message_iter_get_basic(&args, &type);
        }
        if (strcmp(type, "clicked") == 0) {
            say("clicked %d", (int)id);
        }
    } else if (strcmp(member, "GetGroupProperties") == 0) {
        DBusMessageIter array;
        dbus_message_iter_open_container(&out, DBUS_TYPE_ARRAY, "(ia{sv})", &array);
        dbus_message_iter_close_container(&out, &array);
    } else {
        dbus_message_unref(reply);
        reply = dbus_message_new_error(call, DBUS_ERROR_UNKNOWN_METHOD, "no such method");
    }
    send_and_free(reply);
}

/* ---- the item ------------------------------------------------------------ */

static void handle_item(DBusMessage *call, const char *member)
{
    dbus_int32_t a = 0, b = 0;
    const char *orientation = "";
    DBusMessageIter args;
    if (dbus_message_iter_init(call, &args)) {
        if (dbus_message_iter_get_arg_type(&args) == DBUS_TYPE_INT32) {
            dbus_message_iter_get_basic(&args, &a);
        }
        dbus_message_iter_next(&args);
        if (dbus_message_iter_get_arg_type(&args) == DBUS_TYPE_INT32) {
            dbus_message_iter_get_basic(&args, &b);
        } else if (dbus_message_iter_get_arg_type(&args) == DBUS_TYPE_STRING) {
            dbus_message_iter_get_basic(&args, &orientation);
        }
    }
    if (strcmp(member, "Activate") == 0) {
        say("activate %d %d", (int)a, (int)b);
    } else if (strcmp(member, "ContextMenu") == 0) {
        say("context-menu %d %d", (int)a, (int)b);
    } else if (strcmp(member, "SecondaryActivate") == 0) {
        say("secondary-activate %d %d", (int)a, (int)b);
    } else if (strcmp(member, "Scroll") == 0) {
        say("scroll %d %s", (int)a, orientation);
    } else {
        send_and_free(dbus_message_new_error(call, DBUS_ERROR_UNKNOWN_METHOD, "no such method"));
        return;
    }
    send_and_free(dbus_message_new_method_return(call));
}

static void handle_properties(DBusMessage *call, const char *member)
{
    DBusMessage *reply = dbus_message_new_method_return(call);
    DBusMessageIter out;
    dbus_message_iter_init_append(reply, &out);
    if (strcmp(member, "GetAll") == 0) {
        append_item_properties(&out);
    } else {
        dbus_message_unref(reply);
        reply = dbus_message_new_error(call, DBUS_ERROR_NOT_SUPPORTED, "GetAll only");
    }
    send_and_free(reply);
}

static DBusHandlerResult on_message(DBusConnection *c, DBusMessage *msg, void *data)
{
    (void)c;
    (void)data;
    if (dbus_message_get_type(msg) == DBUS_MESSAGE_TYPE_SIGNAL) {
        const char *name = NULL, *old = NULL, *now = NULL;
        if (dbus_message_is_signal(msg, DBUS_INTERFACE_DBUS, "NameOwnerChanged")
            && dbus_message_get_args(msg, NULL, DBUS_TYPE_STRING, &name, DBUS_TYPE_STRING, &old,
                                     DBUS_TYPE_STRING, &now, DBUS_TYPE_INVALID)
            && strcmp(name, watcher) == 0 && now[0] != '\0') {
            /* A new watcher: register again, as the specification asks. */
            DBusMessage *call = dbus_message_new_method_call(watcher, "/StatusNotifierWatcher",
                                                             watcher, "RegisterStatusNotifierItem");
            const char *what = opt_register_path ? item_path : service_name;
            dbus_message_append_args(call, DBUS_TYPE_STRING, &what, DBUS_TYPE_INVALID);
            DBusMessage *answer = dbus_connection_send_with_reply_and_block(bus, call, 2000, NULL);
            dbus_message_unref(call);
            if (answer != NULL) {
                if (dbus_message_get_type(answer) == DBUS_MESSAGE_TYPE_METHOD_RETURN) {
                    say("registered");
                }
                dbus_message_unref(answer);
            }
        }
        return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    }
    if (dbus_message_get_type(msg) != DBUS_MESSAGE_TYPE_METHOD_CALL) {
        return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    }
    const char *path = dbus_message_get_path(msg);
    const char *iface = dbus_message_get_interface(msg);
    const char *member = dbus_message_get_member(msg);
    if (path != NULL && strcmp(path, item_path) == 0) {
        if (iface != NULL && strcmp(iface, DBUS_INTERFACE_PROPERTIES) == 0) {
            handle_properties(msg, member);
        } else {
            handle_item(msg, member);
        }
        return DBUS_HANDLER_RESULT_HANDLED;
    }
    if (path != NULL && opt_menu && strcmp(path, menu_path) == 0) {
        handle_menu(msg, member);
        return DBUS_HANDLER_RESULT_HANDLED;
    }
    send_and_free(dbus_message_new_error(msg, DBUS_ERROR_UNKNOWN_OBJECT, "no such object"));
    return DBUS_HANDLER_RESULT_HANDLED;
}

static void emit(const char *member, const char *argument)
{
    DBusMessage *sig = dbus_message_new_signal(item_path, "org.kde.StatusNotifierItem", member);
    if (argument != NULL) {
        dbus_message_append_args(sig, DBUS_TYPE_STRING, &argument, DBUS_TYPE_INVALID);
    }
    send_and_free(sig);
}

static void on_signal(int sig)
{
    (void)sig;
    quit_requested = 1;
}

int main(int argc, char **argv)
{
    for (int i = 1; i < argc; i++) {
        const char *next = i + 1 < argc ? argv[i + 1] : NULL;
        if (strcmp(argv[i], "--id") == 0 && next) {
            opt_id = argv[++i];
        } else if (strcmp(argv[i], "--title") == 0 && next) {
            opt_title = argv[++i];
        } else if (strcmp(argv[i], "--icon-name") == 0 && next) {
            opt_icon_name = argv[++i];
        } else if (strcmp(argv[i], "--status") == 0 && next) {
            opt_status = argv[++i];
        } else if (strcmp(argv[i], "--no-menu") == 0) {
            opt_menu = 0;
        } else if (strcmp(argv[i], "--item-is-menu") == 0) {
            opt_item_is_menu = 1;
        } else if (strcmp(argv[i], "--register-path") == 0) {
            opt_register_path = 1;
        } else if (strcmp(argv[i], "--change-after") == 0 && next) {
            opt_change_after = atol(argv[++i]);
        } else if (strcmp(argv[i], "--exit-after") == 0 && next) {
            opt_exit_after = atol(argv[++i]);
        } else {
            fprintf(stderr, "tray-client: unknown switch %s\n", argv[i]);
            return 64;
        }
    }
    signal(SIGTERM, on_signal);
    signal(SIGINT, on_signal);
    DBusError err;
    dbus_error_init(&err);
    bus = dbus_bus_get(DBUS_BUS_SESSION, &err);
    if (bus == NULL) {
        fprintf(stderr, "tray-client: no session bus: %s\n", err.message);
        return 1;
    }
    snprintf(service_name, sizeof service_name, "org.kde.StatusNotifierItem-%d-1", (int)getpid());
    if (!opt_register_path) {
        dbus_bus_request_name(bus, service_name, DBUS_NAME_FLAG_DO_NOT_QUEUE, &err);
        if (dbus_error_is_set(&err)) {
            fprintf(stderr, "tray-client: no bus name: %s\n", err.message);
            return 1;
        }
        say("service %s", service_name);
    } else {
        say("service %s", dbus_bus_get_unique_name(bus));
    }
    dbus_connection_add_filter(bus, on_message, NULL, NULL);
    dbus_bus_add_match(bus, "type='signal',sender='org.freedesktop.DBus',"
                            "member='NameOwnerChanged',arg0='org.kde.StatusNotifierWatcher'", NULL);
    /* The watcher may be there already: registering is the same as for a
       new one. */
    if (dbus_bus_name_has_owner(bus, watcher, NULL)) {
        DBusMessage *fake = dbus_message_new_signal(DBUS_PATH_DBUS, DBUS_INTERFACE_DBUS,
                                                    "NameOwnerChanged");
        const char *empty = "";
        const char *owner = "present";
        dbus_message_append_args(fake, DBUS_TYPE_STRING, &watcher, DBUS_TYPE_STRING, &empty,
                                 DBUS_TYPE_STRING, &owner, DBUS_TYPE_INVALID);
        on_message(bus, fake, NULL);
        dbus_message_unref(fake);
    }
    long start = now_ms();
    while (!quit_requested) {
        if (!dbus_connection_read_write_dispatch(bus, 50)) {
            break;
        }
        long elapsed = now_ms() - start;
        if (opt_change_after >= 0 && elapsed >= opt_change_after && !changed_state) {
            changed_state = 1;
            emit("NewStatus", "NeedsAttention");
            emit("NewTitle", NULL);
            emit("NewIcon", NULL);
            say("changed");
        }
        if (opt_exit_after >= 0 && elapsed >= opt_exit_after) {
            break;
        }
    }
    return 0;
}
