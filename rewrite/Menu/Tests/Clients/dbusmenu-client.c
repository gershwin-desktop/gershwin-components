/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A stand-in for the programs that export their menu over D-Bus the way
 * Chromium, Firefox and Electron programs do: one X window, the dbusmenu
 * interface on an object path, the X properties and RegisterWindow on the
 * registrar the desktop's Menu owns.  Each way these programs differ from
 * a well-behaved one is a switch (see README.md).
 *
 * stdout, one line each, flushed at once so a script can wait for them:
 *   window ID            the X window (decimal), printed once it is mapped
 *   service NAME         the bus name of this process
 *   ready                everything is set up (late export excepted)
 *   exported             the interface now answers (after --late-export)
 *   exported-at MS       when, in CLOCK_MONOTONIC milliseconds
 *   about-to-show ID     AboutToShow arrived for an item
 *   activated ID         Event "clicked" arrived for the item
 *   event ID TYPE        any other Event
 *   layout-updated       LayoutUpdated was sent (--layout-update-after)
 *   churned N            the menu was numbered anew N times (--churn, every 100th)
 *   active ID            _NET_ACTIVE_WINDOW changed (only with --focus-juggle)
 *   juggle begin / end   the focus went to the helper window and back
 */

#define _POSIX_C_SOURCE 200809L

#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <dbus/dbus.h>
#include <poll.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

/* ---- the menu ------------------------------------------------------- */

typedef struct {
    int id;
    int parent;
    char label[48];
    int separator;
    int submenu;     /* children-display=submenu */
    int enabled;
    const char *shortcut_mod;  /* "Control" or NULL */
    const char *shortcut_key;
    int present;
} Item;

#define MAX_ITEMS 32
static Item items[MAX_ITEMS];
static int item_count;
static int opened[MAX_ITEMS];      /* AboutToShow was answered for the item */
static unsigned revision = 1;

static void add_item(int id, int parent, const char *label, int separator,
                     int submenu, const char *mod, const char *key)
{
    Item *it = &items[item_count++];
    it->id = id;
    it->parent = parent;
    snprintf(it->label, sizeof it->label, "%s", label);
    it->separator = separator;
    it->submenu = submenu;
    it->enabled = 1;
    it->shortcut_mod = mod;
    it->shortcut_key = key;
    it->present = 1;
}

static Item *find_item(int id)
{
    for (int i = 0; i < item_count; i++) {
        if (items[i].id == id && items[i].present) {
            return &items[i];
        }
    }
    return NULL;
}

static void build_menu(int with_quit)
{
    add_item(1, 0, "File", 0, 1, NULL, NULL);
    add_item(10, 1, "New", 0, 0, "Control", "n");
    add_item(11, 1, "Open", 0, 0, "Control", "o");
    if (with_quit) {
        add_item(12, 1, "", 1, 0, NULL, NULL);
        add_item(13, 1, "Quit", 0, 0, "Control", "q");
    }
    add_item(2, 0, "Edit", 0, 1, NULL, NULL);
    add_item(20, 2, "Cut", 0, 0, "Control", "x");
    add_item(21, 2, "Copy", 0, 0, "Control", "c");
    add_item(22, 2, "Paste", 0, 0, "Control", "v");
    add_item(3, 0, "View", 0, 1, NULL, NULL);
    add_item(30, 3, "Zoom In", 0, 0, NULL, NULL);
    add_item(31, 3, "Zoom Out", 0, 0, NULL, NULL);
}

/* ---- options and state ----------------------------------------------- */

static int opt_late_export_ms = -1;
static int opt_children_on_about_to_show;
static int opt_layout_update_after = -1;
static int opt_churn_ms = -1;
static int opt_fill_on_opened;
static int opt_props_only;
static int opt_focus_juggle;
static int opt_juggle_delay_ms = 150;
static int opt_no_quit;
static const char *opt_title = "DBusMenu Client";
static const char *opt_class = "dbusmenu-client";

static DBusConnection *bus;
static char service_name[96];
static char object_path[64];
static int exported = 1;
/* --fill-on-opened: the submenu to fill and when; 0: none. */
static int fill_parent;
static long fill_at;
static int pages;
static volatile sig_atomic_t quit_requested;

static Display *dpy;
static Window win;
static Window helper;
static Atom a_active;

static long now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000L + ts.tv_nsec / 1000000L;
}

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

/* ---- message building ------------------------------------------------ */

static void append_prop_string(DBusMessageIter *dict, const char *key, const char *value)
{
    DBusMessageIter entry, var;
    dbus_message_iter_open_container(dict, DBUS_TYPE_DICT_ENTRY, NULL, &entry);
    dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &key);
    dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT, "s", &var);
    dbus_message_iter_append_basic(&var, DBUS_TYPE_STRING, &value);
    dbus_message_iter_close_container(&entry, &var);
    dbus_message_iter_close_container(dict, &entry);
}

static void append_prop_bool(DBusMessageIter *dict, const char *key, int value)
{
    DBusMessageIter entry, var;
    dbus_bool_t b = value ? TRUE : FALSE;
    dbus_message_iter_open_container(dict, DBUS_TYPE_DICT_ENTRY, NULL, &entry);
    dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &key);
    dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT, "b", &var);
    dbus_message_iter_append_basic(&var, DBUS_TYPE_BOOLEAN, &b);
    dbus_message_iter_close_container(&entry, &var);
    dbus_message_iter_close_container(dict, &entry);
}

/* shortcut is aas: [["Control", "n"]] */
static void append_prop_shortcut(DBusMessageIter *dict, const char *mod, const char *key)
{
    DBusMessageIter entry, var, outer, inner;
    const char *name = "shortcut";
    dbus_message_iter_open_container(dict, DBUS_TYPE_DICT_ENTRY, NULL, &entry);
    dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &name);
    dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT, "aas", &var);
    dbus_message_iter_open_container(&var, DBUS_TYPE_ARRAY, "as", &outer);
    dbus_message_iter_open_container(&outer, DBUS_TYPE_ARRAY, "s", &inner);
    dbus_message_iter_append_basic(&inner, DBUS_TYPE_STRING, &mod);
    dbus_message_iter_append_basic(&inner, DBUS_TYPE_STRING, &key);
    dbus_message_iter_close_container(&outer, &inner);
    dbus_message_iter_close_container(&var, &outer);
    dbus_message_iter_close_container(&entry, &var);
    dbus_message_iter_close_container(dict, &entry);
}

static void append_properties(DBusMessageIter *parent, const Item *it)
{
    DBusMessageIter dict;
    dbus_message_iter_open_container(parent, DBUS_TYPE_ARRAY, "{sv}", &dict);
    if (it != NULL) {
        if (it->separator) {
            append_prop_string(&dict, "type", "separator");
        } else {
            append_prop_string(&dict, "label", it->label);
            append_prop_bool(&dict, "enabled", it->enabled);
            append_prop_bool(&dict, "visible", 1);
            if (it->shortcut_mod != NULL) {
                append_prop_shortcut(&dict, it->shortcut_mod, it->shortcut_key);
            }
        }
        if (it->submenu) {
            append_prop_string(&dict, "children-display", "submenu");
        }
    }
    dbus_message_iter_close_container(parent, &dict);
}

/* One layout node (i a{sv} av).  depth < 0 is the whole subtree. */
static void append_node(DBusMessageIter *parent, int id, int depth)
{
    DBusMessageIter node, kids;
    const Item *it = find_item(id);
    dbus_int32_t wire_id = id;

    dbus_message_iter_open_container(parent, DBUS_TYPE_STRUCT, NULL, &node);
    dbus_message_iter_append_basic(&node, DBUS_TYPE_INT32, &wire_id);
    append_properties(&node, it);
    dbus_message_iter_open_container(&node, DBUS_TYPE_ARRAY, "v", &kids);
    /* Electron: a submenu has no children until AboutToShow asked for them. */
    int hidden = opt_children_on_about_to_show && it != NULL && it->submenu
                 && !opened[it - items];
    if (depth != 0 && !hidden) {
        for (int i = 0; i < item_count; i++) {
            if (items[i].present && items[i].parent == id) {
                DBusMessageIter var;
                dbus_message_iter_open_container(&kids, DBUS_TYPE_VARIANT, "(ia{sv}av)", &var);
                append_node(&var, items[i].id, depth < 0 ? -1 : depth - 1);
                dbus_message_iter_close_container(&kids, &var);
            }
        }
    }
    dbus_message_iter_close_container(&node, &kids);
    dbus_message_iter_close_container(parent, &node);
}

/* ---- method calls ---------------------------------------------------- */

static void send_and_free(DBusMessage *msg)
{
    if (msg != NULL) {
        dbus_connection_send(bus, msg, NULL);
        dbus_connection_flush(bus);
        dbus_message_unref(msg);
    }
}

static void reply_error(DBusMessage *call, const char *name, const char *text)
{
    send_and_free(dbus_message_new_error(call, name, text));
}

static void handle_get_layout(DBusMessage *call)
{
    dbus_int32_t parent = 0, depth = -1;
    DBusMessageIter args;
    if (dbus_message_iter_init(call, &args)) {
        dbus_message_iter_get_basic(&args, &parent);
        dbus_message_iter_next(&args);
        dbus_message_iter_get_basic(&args, &depth);
    }
    if (parent != 0 && find_item(parent) == NULL) {
        reply_error(call, "org.freedesktop.DBus.Error.InvalidArgs", "no such item");
        return;
    }
    DBusMessage *reply = dbus_message_new_method_return(call);
    DBusMessageIter out;
    dbus_uint32_t rev = revision;
    dbus_message_iter_init_append(reply, &out);
    dbus_message_iter_append_basic(&out, DBUS_TYPE_UINT32, &rev);
    append_node(&out, parent, depth);
    send_and_free(reply);
}

static void handle_get_group_properties(DBusMessage *call)
{
    DBusMessageIter args, ids;
    int wanted[MAX_ITEMS];
    int count = 0;
    if (dbus_message_iter_init(call, &args)
        && dbus_message_iter_get_arg_type(&args) == DBUS_TYPE_ARRAY) {
        dbus_message_iter_recurse(&args, &ids);
        while (dbus_message_iter_get_arg_type(&ids) == DBUS_TYPE_INT32 && count < MAX_ITEMS) {
            dbus_int32_t id;
            dbus_message_iter_get_basic(&ids, &id);
            wanted[count++] = id;
            dbus_message_iter_next(&ids);
        }
    }
    if (count == 0) {
        for (int i = 0; i < item_count; i++) {
            if (items[i].present) {
                wanted[count++] = items[i].id;
            }
        }
    }
    DBusMessage *reply = dbus_message_new_method_return(call);
    DBusMessageIter out, arr;
    dbus_message_iter_init_append(reply, &out);
    dbus_message_iter_open_container(&out, DBUS_TYPE_ARRAY, "(ia{sv})", &arr);
    for (int i = 0; i < count; i++) {
        const Item *it = find_item(wanted[i]);
        if (it == NULL) {
            continue;
        }
        DBusMessageIter st;
        dbus_int32_t id = it->id;
        dbus_message_iter_open_container(&arr, DBUS_TYPE_STRUCT, NULL, &st);
        dbus_message_iter_append_basic(&st, DBUS_TYPE_INT32, &id);
        append_properties(&st, it);
        dbus_message_iter_close_container(&arr, &st);
    }
    dbus_message_iter_close_container(&out, &arr);
    send_and_free(reply);
}

static void handle_event(DBusMessage *call)
{
    DBusMessageIter args;
    dbus_int32_t id = 0;
    const char *type = "";
    if (dbus_message_iter_init(call, &args)) {
        dbus_message_iter_get_basic(&args, &id);
        dbus_message_iter_next(&args);
        dbus_message_iter_get_basic(&args, &type);
    }
    if (strcmp(type, "clicked") == 0) {
        say("activated %d", (int)id);
    } else {
        say("event %d %s", (int)id, type);
        if (opt_fill_on_opened && strcmp(type, "opened") == 0) {
            fill_parent = id;
            fill_at = now_ms() + 30;
        }
    }
    send_and_free(dbus_message_new_method_return(call));
}

static void handle_about_to_show(DBusMessage *call)
{
    dbus_int32_t id = 0;
    DBusMessageIter args;
    if (dbus_message_iter_init(call, &args)) {
        dbus_message_iter_get_basic(&args, &id);
    }
    say("about-to-show %d", (int)id);
    Item *it = find_item(id);
    if (it != NULL) {
        opened[it - items] = 1;
    }
    /* Electron answers NO although it has just made the children; Menu
       must not depend on the answer.  Firefox answers NO as well, and
       makes them later. */
    dbus_bool_t needs_update = opt_children_on_about_to_show || opt_fill_on_opened ? FALSE : TRUE;
    DBusMessage *reply = dbus_message_new_method_return(call);
    dbus_message_append_args(reply, DBUS_TYPE_BOOLEAN, &needs_update, DBUS_TYPE_INVALID);
    send_and_free(reply);
}

static void handle_properties(DBusMessage *call)
{
    /* Get(interface, name) and GetAll(interface) for the dbusmenu root
       properties; enough for a client that checks Version. */
    DBusMessage *reply = dbus_message_new_method_return(call);
    DBusMessageIter out, var, arr;
    dbus_message_iter_init_append(reply, &out);
    if (strcmp(dbus_message_get_member(call), "Get") == 0) {
        dbus_uint32_t version = 3;
        dbus_message_iter_open_container(&out, DBUS_TYPE_VARIANT, "u", &var);
        dbus_message_iter_append_basic(&var, DBUS_TYPE_UINT32, &version);
        dbus_message_iter_close_container(&out, &var);
    } else {
        dbus_message_iter_open_container(&out, DBUS_TYPE_ARRAY, "{sv}", &arr);
        append_prop_string(&arr, "Status", "normal");
        append_prop_string(&arr, "TextDirection", "ltr");
        dbus_message_iter_close_container(&out, &arr);
    }
    send_and_free(reply);
}

static void handle_introspect(DBusMessage *call)
{
    static const char xml[] =
        "<node><interface name=\"com.canonical.dbusmenu\">"
        "<method name=\"GetLayout\"><arg type=\"i\" direction=\"in\"/>"
        "<arg type=\"i\" direction=\"in\"/><arg type=\"as\" direction=\"in\"/>"
        "<arg type=\"u\" direction=\"out\"/><arg type=\"(ia{sv}av)\" direction=\"out\"/></method>"
        "<method name=\"GetGroupProperties\"/><method name=\"Event\"/>"
        "<method name=\"AboutToShow\"/>"
        "<signal name=\"LayoutUpdated\"/></interface></node>";
    const char *text = xml;
    DBusMessage *reply = dbus_message_new_method_return(call);
    dbus_message_append_args(reply, DBUS_TYPE_STRING, &text, DBUS_TYPE_INVALID);
    send_and_free(reply);
}

static DBusHandlerResult on_message(DBusConnection *c, DBusMessage *msg, void *data)
{
    (void)c;
    (void)data;
    if (dbus_message_get_type(msg) != DBUS_MESSAGE_TYPE_METHOD_CALL) {
        return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    }
    const char *path = dbus_message_get_path(msg);
    const char *iface = dbus_message_get_interface(msg);
    const char *member = dbus_message_get_member(msg);
    if (path == NULL || strcmp(path, object_path) != 0) {
        reply_error(msg, "org.freedesktop.DBus.Error.UnknownObject", "no such object");
        return DBUS_HANDLER_RESULT_HANDLED;
    }
    /* --late-export: the program has not made its interface yet, as when
       the X properties are set early.  Same error a real program gives. */
    if (!exported) {
        reply_error(msg, "org.freedesktop.DBus.Error.UnknownObject", "not exported yet");
        return DBUS_HANDLER_RESULT_HANDLED;
    }
    if (iface != NULL && strcmp(iface, "org.freedesktop.DBus.Introspectable") == 0) {
        handle_introspect(msg);
    } else if (iface != NULL && strcmp(iface, "org.freedesktop.DBus.Properties") == 0) {
        handle_properties(msg);
    } else if (iface == NULL || strcmp(iface, "com.canonical.dbusmenu") != 0) {
        reply_error(msg, "org.freedesktop.DBus.Error.UnknownInterface", "unknown interface");
    } else if (strcmp(member, "GetLayout") == 0) {
        handle_get_layout(msg);
    } else if (strcmp(member, "GetGroupProperties") == 0) {
        handle_get_group_properties(msg);
    } else if (strcmp(member, "Event") == 0) {
        handle_event(msg);
    } else if (strcmp(member, "AboutToShow") == 0) {
        handle_about_to_show(msg);
    } else {
        reply_error(msg, "org.freedesktop.DBus.Error.UnknownMethod", "unknown method");
    }
    return DBUS_HANDLER_RESULT_HANDLED;
}

/* ---- signals and registration ---------------------------------------- */

static void send_layout_updated(void)
{
    DBusMessage *sig = dbus_message_new_signal(object_path, "com.canonical.dbusmenu",
                                               "LayoutUpdated");
    dbus_uint32_t rev = revision;
    dbus_int32_t parent = 0;
    dbus_message_append_args(sig, DBUS_TYPE_UINT32, &rev, DBUS_TYPE_INT32, &parent,
                             DBUS_TYPE_INVALID);
    send_and_free(sig);
}

/* The same menu under new ids. */
static void renumber(void)
{
    for (int i = 0; i < item_count; i++) {
        items[i].id += 1000;
        if (items[i].parent != 0) {
            items[i].parent += 1000;
        }
    }
    revision++;
}

/* One more page in the submenu that was opened, every page of the same
   title. */
static void fill_opened(void)
{
    if (item_count < MAX_ITEMS) {
        add_item(500 + pages++, fill_parent, "Page", 0, 0, NULL, NULL);
    }
    fill_parent = 0;
    renumber();
    send_layout_updated();
}

static void register_window(void)
{
    DBusMessage *call = dbus_message_new_method_call(
        "com.canonical.AppMenu.Registrar", "/com/canonical/AppMenu/Registrar",
        "com.canonical.AppMenu.Registrar", "RegisterWindow");
    dbus_uint32_t id = (dbus_uint32_t)win;
    const char *path = object_path;
    dbus_message_append_args(call, DBUS_TYPE_UINT32, &id, DBUS_TYPE_OBJECT_PATH, &path,
                             DBUS_TYPE_INVALID);
    dbus_message_set_no_reply(call, TRUE);
    send_and_free(call);
}

static void unregister_window(void)
{
    DBusMessage *call = dbus_message_new_method_call(
        "com.canonical.AppMenu.Registrar", "/com/canonical/AppMenu/Registrar",
        "com.canonical.AppMenu.Registrar", "UnregisterWindow");
    dbus_uint32_t id = (dbus_uint32_t)win;
    dbus_message_append_args(call, DBUS_TYPE_UINT32, &id, DBUS_TYPE_INVALID);
    dbus_message_set_no_reply(call, TRUE);
    send_and_free(call);
}

static void set_menu_properties(void)
{
    Atom svc = XInternAtom(dpy, "_KDE_NET_WM_APPMENU_SERVICE_NAME", False);
    Atom path = XInternAtom(dpy, "_KDE_NET_WM_APPMENU_OBJECT_PATH", False);
    XChangeProperty(dpy, win, svc, XA_STRING, 8, PropModeReplace,
                    (unsigned char *)service_name, (int)strlen(service_name));
    XChangeProperty(dpy, win, path, XA_STRING, 8, PropModeReplace,
                    (unsigned char *)object_path, (int)strlen(object_path));
    XFlush(dpy);
}

/* ---- the window ------------------------------------------------------ */

static void make_windows(void)
{
    int screen = DefaultScreen(dpy);
    XSetWindowAttributes attrs;
    attrs.background_pixel = WhitePixel(dpy, screen);
    attrs.event_mask = ExposureMask | StructureNotifyMask | FocusChangeMask;

    win = XCreateWindow(dpy, RootWindow(dpy, screen), 100, 100, 480, 320, 0,
                        CopyFromParent, InputOutput, CopyFromParent,
                        CWBackPixel | CWEventMask, &attrs);
    XStoreName(dpy, win, opt_title);
    XClassHint hint = { (char *)opt_class, (char *)opt_class };
    XSetClassHint(dpy, win, &hint);
    XWMHints wmh;
    wmh.flags = InputHint;
    wmh.input = True;
    XSetWMHints(dpy, win, &wmh);
    Atom del = XInternAtom(dpy, "WM_DELETE_WINDOW", False);
    XSetWMProtocols(dpy, win, &del, 1);
    long pid = (long)getpid();
    XChangeProperty(dpy, win, XInternAtom(dpy, "_NET_WM_PID", False), XA_CARDINAL, 32,
                    PropModeReplace, (unsigned char *)&pid, 1);

    if (opt_focus_juggle) {
        /* A second normal window the focus can pass to; mapped only while
           juggling, so it does not take the focus when the program starts. */
        helper = XCreateWindow(dpy, RootWindow(dpy, screen), 700, 100, 200, 100, 0,
                               CopyFromParent, InputOutput, CopyFromParent,
                               CWBackPixel | CWEventMask, &attrs);
        XStoreName(dpy, helper, "DBusMenu Client Helper");
        XClassHint hh = { (char *)"dbusmenu-client-helper", (char *)"dbusmenu-client-helper" };
        XSetClassHint(dpy, helper, &hh);
        XSetWMHints(dpy, helper, &wmh);
        /* Toolkits name the program on every window they make. */
        XChangeProperty(dpy, helper, XInternAtom(dpy, "_NET_WM_PID", False), XA_CARDINAL, 32,
                        PropModeReplace, (unsigned char *)&pid, 1);
    }
    a_active = XInternAtom(dpy, "_NET_ACTIVE_WINDOW", False);
}

static Window active_window(void)
{
    Atom type;
    int format;
    unsigned long n, after;
    unsigned char *data = NULL;
    Window result = 0;
    if (XGetWindowProperty(dpy, DefaultRootWindow(dpy), a_active, 0, 1, False, XA_WINDOW,
                           &type, &format, &n, &after, &data) == Success && data != NULL) {
        if (n == 1 && format == 32) {
            result = *(Window *)data;
        }
        XFree(data);
    }
    return result;
}

static void request_active(Window w)
{
    XEvent ev;
    memset(&ev, 0, sizeof ev);
    ev.xclient.type = ClientMessage;
    ev.xclient.window = w;
    ev.xclient.message_type = a_active;
    ev.xclient.format = 32;
    /* source 2, a pager: this window manager ignores source 1 */
    ev.xclient.data.l[0] = 2;
    ev.xclient.data.l[1] = CurrentTime;
    ev.xclient.data.l[2] = (long)active_window();
    XSendEvent(dpy, DefaultRootWindow(dpy), False,
               SubstructureRedirectMask | SubstructureNotifyMask, &ev);
    XFlush(dpy);
}

/* ---- main loop ------------------------------------------------------- */

typedef enum { JUGGLE_IDLE, JUGGLE_WAIT_START, JUGGLE_MAPPED, JUGGLE_AWAY } JuggleState;

static void on_signal(int sig)
{
    (void)sig;
    quit_requested = 1;
}

static void usage(void)
{
    fprintf(stderr,
            "usage: dbusmenu-client [--late-export MS] [--children-on-about-to-show]\n"
            "       [--layout-update-after S] [--fill-on-opened] [--props-only]\n"
            "       [--focus-juggle]\n"
            "       [--juggle-delay MS] [--no-quit]\n"
            "       [--title TEXT] [--class NAME]\n");
    exit(64);
}

int main(int argc, char **argv)
{
    for (int i = 1; i < argc; i++) {
        const char *a = argv[i];
        if (strcmp(a, "--late-export") == 0 && i + 1 < argc) {
            opt_late_export_ms = atoi(argv[++i]);
        } else if (strcmp(a, "--children-on-about-to-show") == 0) {
            opt_children_on_about_to_show = 1;
        } else if (strcmp(a, "--layout-update-after") == 0 && i + 1 < argc) {
            opt_layout_update_after = atoi(argv[++i]);
        } else if (strcmp(a, "--churn") == 0 && i + 1 < argc) {
            opt_churn_ms = atoi(argv[++i]);
        } else if (strcmp(a, "--fill-on-opened") == 0) {
            opt_fill_on_opened = 1;
        } else if (strcmp(a, "--props-only") == 0) {
            opt_props_only = 1;
        } else if (strcmp(a, "--focus-juggle") == 0) {
            opt_focus_juggle = 1;
        } else if (strcmp(a, "--juggle-delay") == 0 && i + 1 < argc) {
            opt_juggle_delay_ms = atoi(argv[++i]);
        } else if (strcmp(a, "--no-quit") == 0) {
            opt_no_quit = 1;
        } else if (strcmp(a, "--title") == 0 && i + 1 < argc) {
            opt_title = argv[++i];
        } else if (strcmp(a, "--class") == 0 && i + 1 < argc) {
            opt_class = argv[++i];
        } else {
            usage();
        }
    }
    build_menu(!opt_no_quit);

    signal(SIGTERM, on_signal);
    signal(SIGINT, on_signal);

    dpy = XOpenDisplay(NULL);
    if (dpy == NULL) {
        fprintf(stderr, "dbusmenu-client: cannot open the display\n");
        return 1;
    }
    DBusError err;
    dbus_error_init(&err);
    bus = dbus_bus_get_private(DBUS_BUS_SESSION, &err);
    if (bus == NULL) {
        fprintf(stderr, "dbusmenu-client: no session bus: %s\n", err.message);
        return 1;
    }
    dbus_connection_set_exit_on_disconnect(bus, FALSE);

    /* A bus name and path of its own per process, so two instances never
       meet and a relaunch is a new service on a reused window id. */
    snprintf(service_name, sizeof service_name, "org.gershwin.test.DBusMenuClient.p%ld",
             (long)getpid());
    snprintf(object_path, sizeof object_path, "/com/canonical/menu/%ld", (long)getpid());
    if (dbus_bus_request_name(bus, service_name, 0, &err) < 0) {
        fprintf(stderr, "dbusmenu-client: cannot own %s: %s\n", service_name, err.message);
        return 1;
    }
    dbus_connection_add_filter(bus, on_message, NULL, NULL);

    make_windows();
    XMapWindow(dpy, win);
    Window root = DefaultRootWindow(dpy);
    if (opt_focus_juggle) {
        XSelectInput(dpy, root, PropertyChangeMask);
    }
    XFlush(dpy);

    long start = now_ms();
    if (opt_late_export_ms >= 0) {
        exported = 0;
    }
    /* The properties first, as Chromium does; the registrar call after. */
    set_menu_properties();
    if (!opt_props_only) {
        register_window();
    }
    say("window %lu", (unsigned long)win);
    say("service %s", service_name);
    say("ready");

    int late_done = (opt_late_export_ms < 0);
    int update_done = (opt_layout_update_after < 0);
    long churn_at = start + opt_churn_ms;
    unsigned churns = 0;
    JuggleState juggle = JUGGLE_IDLE;
    long juggle_at = 0;
    long juggle_quiet_until = 0;
    Window previous_active = 0;
    int dbus_fd = -1;
    dbus_connection_get_unix_fd(bus, &dbus_fd);
    int x_fd = ConnectionNumber(dpy);

    while (!quit_requested) {
        struct pollfd fds[2] = { { x_fd, POLLIN, 0 }, { dbus_fd, POLLIN, 0 } };
        /* The export happens on time and before the calls that woke the
           program are answered: a call that comes after the export time
           is answered, whoever asks and however often.  Exported only
           after dispatching, a call arriving in the poll gap was refused
           and set the export moment itself, which favored a Menu that asks
           twice in a row (R1). */
        int timeout = 20;
        if (!late_done) {
            long left = opt_late_export_ms - (now_ms() - start);
            if (left < timeout) {
                timeout = left > 0 ? (int)left : 0;
            }
        }
        poll(fds, 2, timeout);
        if (!late_done && now_ms() - start >= opt_late_export_ms) {
            late_done = 1;
            exported = 1;
            say("exported");
            /* When, on the inspector's clock (CLOCK_MONOTONIC), so a
               scenario can tell how long the menus took after it. */
            say("exported-at %ld", now_ms());
        }

        dbus_connection_read_write(bus, 0);
        while (dbus_connection_dispatch(bus) == DBUS_DISPATCH_DATA_REMAINS) {
        }

        while (XPending(dpy) > 0) {
            XEvent ev;
            XNextEvent(dpy, &ev);
            if (ev.type == ClientMessage && (Atom)ev.xclient.data.l[0]
                == XInternAtom(dpy, "WM_DELETE_WINDOW", False)) {
                quit_requested = 1;
            } else if (ev.type == PropertyNotify && ev.xproperty.window == root
                       && ev.xproperty.atom == a_active) {
                Window active = active_window();
                say("active %lu", (unsigned long)active);
                /* The trigger is the window becoming active, once per
                   activation: the end of the juggling activates it again. */
                if (active == win && previous_active != win && juggle == JUGGLE_IDLE
                    && now_ms() >= juggle_quiet_until) {
                    juggle = JUGGLE_WAIT_START;
                    juggle_at = now_ms() + opt_juggle_delay_ms;
                }
                previous_active = active;
            }
        }

        long t = now_ms() - start;
        if (!update_done && t >= opt_layout_update_after * 1000L) {
            update_done = 1;
            /* A changed label and a disabled item: both must reach the bar. */
            snprintf(find_item(11)->label, sizeof items[0].label, "Open Changed");
            find_item(21)->enabled = 0;
            revision++;
            send_layout_updated();
            say("layout-updated");
        }
        if (fill_parent != 0 && now_ms() >= fill_at) {
            fill_opened();
        }
        /* Chromium numbers the items of a rebuilt menu anew, and rebuilds
           on every tab change: the same menu under new ids. */
        if (opt_churn_ms > 0 && now_ms() >= churn_at) {
            churn_at = now_ms() + opt_churn_ms;
            renumber();
            send_layout_updated();
            if (++churns % 100 == 0) {
                say("churned %u", churns);
            }
        }
        if (juggle == JUGGLE_WAIT_START && now_ms() >= juggle_at) {
            say("juggle begin");
            XMapWindow(dpy, helper);
            XFlush(dpy);
            juggle = JUGGLE_MAPPED;
            juggle_at = now_ms() + 100;   /* the window manager manages it first */
        } else if (juggle == JUGGLE_MAPPED && now_ms() >= juggle_at) {
            /* Away: the helper window, so the active window is another one
               while the focus is gone. */
            request_active(helper);
            juggle = JUGGLE_AWAY;
            juggle_at = now_ms() + 40;
        } else if (juggle == JUGGLE_AWAY && now_ms() >= juggle_at) {
            request_active(win);
            XUnmapWindow(dpy, helper);
            XFlush(dpy);
            juggle = JUGGLE_IDLE;
            juggle_quiet_until = now_ms() + 1000;
            say("juggle end");
        }
    }

    if (!opt_props_only) {
        unregister_window();
    }
    dbus_connection_close(bus);
    dbus_connection_unref(bus);
    XCloseDisplay(dpy);
    return 0;
}
