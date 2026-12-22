/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* libminibus against a running minibus: names, calls, signals, pending calls,
 * timeouts, descriptor passing, the event loop hooks, threads, disconnects.
 * DBUS_SESSION_BUS_ADDRESS names the bus. Plain C on purpose: this is what a
 * program without Foundation sees. */

#include "echo_common.h"
#include <errno.h>
#include <poll.h>
#include <pthread.h>
#include <stdlib.h>
#include <time.h>
#include <unistd.h>

static int failures, checks;
#define CHECK(cond, what) do { checks++; if (!(cond)) { failures++; printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, what); } } while (0)

static int64_t now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

static DBusConnection *connect_bus(void)
{
    DBusError e;
    dbus_error_init(&e);
    DBusConnection *c = dbus_bus_get_private(DBUS_BUS_SESSION, &e);
    if (!c) {
        printf("cannot connect: %s\n", e.message);
        exit(1);
    }
    dbus_connection_set_exit_on_disconnect(c, FALSE);
    return c;
}

/* ---- a service thread: owns a name and answers Echo, Add, Fd, Hold ---- */

typedef struct {
    DBusConnection *c;
    volatile int stop; /* set from another thread */
    pthread_t th;
} service;

static DBusHandlerResult svc_handler(DBusConnection *c, DBusMessage *m, void *data)
{
    (void)data;
    if (dbus_message_get_type(m) != DBUS_MESSAGE_TYPE_METHOD_CALL) {
        return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    }
    const char *mem = dbus_message_get_member(m);
    DBusMessage *r = NULL;
    if (strcmp(mem, "Add") == 0) {
        dbus_int32_t a, b;
        if (dbus_message_get_args(m, NULL, DBUS_TYPE_INT32, &a, DBUS_TYPE_INT32, &b, DBUS_TYPE_INVALID)) {
            dbus_int32_t sum = a + b;
            r = dbus_message_new_method_return(m);
            dbus_message_append_args(r, DBUS_TYPE_INT32, &sum, DBUS_TYPE_INVALID);
        } else {
            r = dbus_message_new_error(m, DBUS_ERROR_INVALID_ARGS, "need two ints");
        }
    } else if (strcmp(mem, "Strings") == 0) {
        const char *in[] = { "alpha", "beta", "gamma" };
        const char **pin = in;
        r = dbus_message_new_method_return(m);
        dbus_message_append_args(r, DBUS_TYPE_ARRAY, DBUS_TYPE_STRING, &pin, 3, DBUS_TYPE_INVALID);
    } else if (strcmp(mem, "Fd") == 0) {
        int fd = -1;
        if (dbus_message_get_args(m, NULL, DBUS_TYPE_UNIX_FD, &fd, DBUS_TYPE_INVALID)) {
            ssize_t w = write(fd, "x", 1);
            close(fd);
            r = dbus_message_new_method_return(m);
            (void)w;
        }
    } else if (strcmp(mem, "Slow") == 0) {
        usleep(50000);
        r = dbus_message_new_method_return(m);
    }
    if (!r) {
        return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    }
    dbus_connection_send(c, r, NULL);
    dbus_message_unref(r);
    return DBUS_HANDLER_RESULT_HANDLED;
}

static void *svc_run(void *arg)
{
    service *s = arg;
    while (!__atomic_load_n(&s->stop, __ATOMIC_ACQUIRE)) {
        dbus_connection_read_write_dispatch(s->c, 50);
    }
    return NULL;
}

static void svc_start(service *s, const char *name)
{
    static const DBusObjectPathVTable vt = { NULL, svc_handler, NULL, NULL, NULL, NULL };
    s->c = connect_bus();
    s->stop = 0;
    CHECK(dbus_connection_register_fallback(s->c, "/svc", &vt, NULL), "register fallback");
    CHECK(dbus_bus_request_name(s->c, name, DBUS_NAME_FLAG_DO_NOT_QUEUE, NULL)
              == DBUS_REQUEST_NAME_REPLY_PRIMARY_OWNER, "service name");
    pthread_create(&s->th, NULL, svc_run, s);
}

static void svc_stop(service *s)
{
    __atomic_store_n(&s->stop, 1, __ATOMIC_RELEASE);
    pthread_join(s->th, NULL);
    dbus_connection_close(s->c);
    dbus_connection_unref(s->c);
}

static DBusMessage *call(DBusConnection *c, const char *member, DBusError *e)
{
    DBusMessage *m = dbus_message_new_method_call("io.test.Svc", "/svc/x", "io.test.Svc", member);
    DBusMessage *r = dbus_connection_send_with_reply_and_block(c, m, 5000, e);
    dbus_message_unref(m);
    return r;
}

/* ---- tests ---- */

static void test_names(DBusConnection *a, DBusConnection *b)
{
    DBusError e;
    dbus_error_init(&e);
    CHECK(dbus_bus_get_unique_name(a) && dbus_bus_get_unique_name(a)[0] == ':', "unique name");
    CHECK(dbus_bus_request_name(a, "io.test.A", 0, &e) == DBUS_REQUEST_NAME_REPLY_PRIMARY_OWNER, "primary owner");
    CHECK(dbus_bus_request_name(a, "io.test.A", 0, &e) == DBUS_REQUEST_NAME_REPLY_ALREADY_OWNER, "already owner");
    CHECK(dbus_bus_request_name(b, "io.test.A", DBUS_NAME_FLAG_DO_NOT_QUEUE, &e) == DBUS_REQUEST_NAME_REPLY_EXISTS, "exists");
    CHECK(dbus_bus_name_has_owner(b, "io.test.A", &e), "has owner");
    CHECK(!dbus_bus_name_has_owner(b, "io.test.Nobody", &e) && !dbus_error_is_set(&e), "no owner");
    CHECK(dbus_bus_request_name(a, "not a name", 0, &e) == -1 && dbus_error_is_set(&e), "bad name refused");
    dbus_error_free(&e);
}

static void test_calls(DBusConnection *a)
{
    DBusError e;
    dbus_error_init(&e);
    DBusMessage *m = dbus_message_new_method_call("io.test.Svc", "/svc/x", "io.test.Svc", "Add");
    dbus_int32_t x = 40, y = 2, sum = 0;
    dbus_message_append_args(m, DBUS_TYPE_INT32, &x, DBUS_TYPE_INT32, &y, DBUS_TYPE_INVALID);
    DBusMessage *r = dbus_connection_send_with_reply_and_block(a, m, 5000, &e);
    CHECK(r != NULL, "Add replied");
    CHECK(r && dbus_message_get_args(r, &e, DBUS_TYPE_INT32, &sum, DBUS_TYPE_INVALID) && sum == 42, "Add sum");
    CHECK(r && strcmp(dbus_message_get_signature(r), "i") == 0, "reply signature");
    CHECK(r && dbus_message_get_sender(r) && dbus_message_get_sender(r)[0] == ':', "sender is stamped by the bus");
    if (r) dbus_message_unref(r);
    dbus_message_unref(m);

    /* a wrong argument list becomes an error from the service */
    m = dbus_message_new_method_call("io.test.Svc", "/svc/x", "io.test.Svc", "Add");
    r = dbus_connection_send_with_reply_and_block(a, m, 5000, &e);
    CHECK(!r && dbus_error_is_set(&e) && strcmp(e.name, DBUS_ERROR_INVALID_ARGS) == 0, "error reply becomes DBusError");
    CHECK(e.message && strcmp(e.message, "need two ints") == 0, "error text");
    dbus_error_free(&e);
    dbus_message_unref(m);

    /* string arrays are copied out of the message */
    r = call(a, "Strings", &e);
    char **strs = NULL;
    int n = 0;
    CHECK(r && dbus_message_get_args(r, &e, DBUS_TYPE_ARRAY, DBUS_TYPE_STRING, &strs, &n, DBUS_TYPE_INVALID), "get string array");
    CHECK(n == 3 && strs && strcmp(strs[2], "gamma") == 0, "string array content");
    dbus_free_string_array(strs);
    if (r) dbus_message_unref(r);

    /* a mismatch is reported, not crashed on */
    r = call(a, "Strings", &e);
    const char *s = NULL;
    CHECK(r && !dbus_message_get_args(r, &e, DBUS_TYPE_STRING, &s, DBUS_TYPE_INVALID) && dbus_error_is_set(&e), "args mismatch");
    dbus_error_free(&e);
    if (r) dbus_message_unref(r);

    /* the library answers the standard peer interface itself */
    m = dbus_message_new_method_call("io.test.Svc", "/svc/x", "org.freedesktop.DBus.Peer", "Ping");
    r = dbus_connection_send_with_reply_and_block(a, m, 5000, &e);
    CHECK(r && dbus_message_get_type(r) == DBUS_MESSAGE_TYPE_METHOD_RETURN, "Ping");
    if (r) dbus_message_unref(r);
    dbus_message_unref(m);
    m = dbus_message_new_method_call("io.test.Svc", "/svc/x", "org.freedesktop.DBus.Peer", "GetMachineId");
    r = dbus_connection_send_with_reply_and_block(a, m, 5000, &e);
    char *mine = dbus_get_local_machine_id();
    const char *id = NULL;
    CHECK(r && dbus_message_get_args(r, &e, DBUS_TYPE_STRING, &id, DBUS_TYPE_INVALID) && (!mine || strcmp(id, mine) == 0), "GetMachineId");
    dbus_free(mine);
    if (r) dbus_message_unref(r);
    dbus_message_unref(m);

    /* no handler at all: UnknownMethod, from the library */
    m = dbus_message_new_method_call("io.test.Svc", "/other", "io.test.Svc", "Add");
    r = dbus_connection_send_with_reply_and_block(a, m, 5000, &e);
    CHECK(!r && dbus_error_is_set(&e) && strcmp(e.name, DBUS_ERROR_UNKNOWN_METHOD) == 0, "unknown path");
    dbus_error_free(&e);
    dbus_message_unref(m);
}

static int got_signal;
static DBusHandlerResult sig_filter(DBusConnection *c, DBusMessage *m, void *data)
{
    (void)c;
    if (dbus_message_is_signal(m, "io.test.Sig", "Ping")) {
        const char *s = NULL;
        if (dbus_message_get_args(m, NULL, DBUS_TYPE_STRING, &s, DBUS_TYPE_INVALID) && strcmp(s, "hello") == 0) {
            (*(int *)data)++;
        }
        return DBUS_HANDLER_RESULT_HANDLED;
    }
    return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
}

static void test_signals(DBusConnection *a, DBusConnection *b)
{
    DBusError e;
    dbus_error_init(&e);
    got_signal = 0;
    CHECK(dbus_connection_add_filter(a, sig_filter, &got_signal, NULL), "add filter");
    dbus_bus_add_match(a, "type='signal',interface='io.test.Sig'", &e);
    CHECK(!dbus_error_is_set(&e), "add match");
    DBusMessage *s = dbus_message_new_signal("/sig", "io.test.Sig", "Ping");
    const char *hello = "hello";
    dbus_message_append_args(s, DBUS_TYPE_STRING, &hello, DBUS_TYPE_INVALID);
    CHECK(dbus_connection_send(b, s, NULL), "send signal");
    dbus_message_unref(s);
    dbus_connection_flush(b);
    int64_t end = now_ms() + 3000;
    while (!got_signal && now_ms() < end) {
        dbus_connection_read_write_dispatch(a, 100);
    }
    CHECK(got_signal == 1, "signal arrived at the filter");
    dbus_bus_remove_match(a, "type='signal',interface='io.test.Sig'", NULL);
    dbus_connection_remove_filter(a, sig_filter, &got_signal);
}

static int notified;
static void on_reply(DBusPendingCall *p, void *data)
{
    DBusMessage *r = dbus_pending_call_steal_reply(p);
    dbus_int32_t sum = 0;
    if (r && dbus_message_get_args(r, NULL, DBUS_TYPE_INT32, &sum, DBUS_TYPE_INVALID)) {
        *(int *)data = sum;
    }
    if (r) dbus_message_unref(r);
    notified = 1;
}

static void test_pending(DBusConnection *a)
{
    DBusMessage *m = dbus_message_new_method_call("io.test.Svc", "/svc/y", "io.test.Svc", "Add");
    dbus_int32_t x = 5, y = 6;
    dbus_message_append_args(m, DBUS_TYPE_INT32, &x, DBUS_TYPE_INT32, &y, DBUS_TYPE_INVALID);
    DBusPendingCall *p = NULL;
    int result = 0;
    notified = 0;
    CHECK(dbus_connection_send_with_reply(a, m, &p, 5000) && p, "send_with_reply");
    CHECK(dbus_pending_call_set_notify(p, on_reply, &result, NULL), "set_notify");
    dbus_pending_call_unref(p);
    dbus_message_unref(m);
    int64_t end = now_ms() + 3000;
    while (!notified && now_ms() < end) {
        dbus_connection_read_write_dispatch(a, 100);
    }
    CHECK(notified && result == 11, "pending call notified from dispatch");

    /* a cancelled call never calls back */
    m = dbus_message_new_method_call("io.test.Svc", "/svc/y", "io.test.Svc", "Slow");
    notified = 0;
    dbus_connection_send_with_reply(a, m, &p, 5000);
    dbus_pending_call_set_notify(p, on_reply, &result, NULL);
    dbus_pending_call_cancel(p);
    dbus_pending_call_unref(p);
    dbus_message_unref(m);
    end = now_ms() + 400;
    while (now_ms() < end) {
        dbus_connection_read_write_dispatch(a, 50);
    }
    CHECK(!notified, "cancelled call is silent");
}

static void test_timeout(DBusConnection *a, DBusConnection *silent)
{
    DBusError e;
    dbus_error_init(&e);
    CHECK(dbus_bus_request_name(silent, "io.test.Silent", 0, &e) == DBUS_REQUEST_NAME_REPLY_PRIMARY_OWNER, "silent name");
    DBusMessage *m = dbus_message_new_method_call("io.test.Silent", "/x", "io.test.Svc", "Hang");
    int64_t t0 = now_ms();
    DBusMessage *r = dbus_connection_send_with_reply_and_block(a, m, 300, &e);
    int64_t took = now_ms() - t0;
    CHECK(!r && dbus_error_is_set(&e) && strcmp(e.name, DBUS_ERROR_NO_REPLY) == 0, "timeout is NoReply");
    CHECK(took >= 290 && took < 1500, "timeout takes about the requested time");
    dbus_error_free(&e);
    dbus_message_unref(m);
}

static void test_fd(DBusConnection *a)
{
    int pfd[2];
    CHECK(pipe(pfd) == 0, "pipe");
    DBusError e;
    dbus_error_init(&e);
    DBusMessage *m = dbus_message_new_method_call("io.test.Svc", "/svc/x", "io.test.Svc", "Fd");
    CHECK(dbus_message_append_args(m, DBUS_TYPE_UNIX_FD, &pfd[1], DBUS_TYPE_INVALID), "append fd");
    DBusMessage *r = dbus_connection_send_with_reply_and_block(a, m, 5000, &e);
    CHECK(r != NULL, "Fd replied");
    char ch = 0;
    struct pollfd pf = { pfd[0], POLLIN, 0 };
    CHECK(poll(&pf, 1, 2000) == 1 && read(pfd[0], &ch, 1) == 1 && ch == 'x', "service wrote through the passed descriptor");
    if (r) dbus_message_unref(r);
    dbus_message_unref(m);
    close(pfd[0]);
    close(pfd[1]);
    dbus_error_free(&e);
}

/* ---- the event loop hooks ---- */

typedef struct { DBusWatch *watch; int adds, removes, toggles; DBusTimeout *timeout; int tadds, tremoves; int added_fd, removed_fd; } hooks;
static dbus_bool_t h_add_watch(DBusWatch *w, void *d) { hooks *h = d; h->watch = w; h->adds++; h->added_fd = dbus_watch_get_unix_fd(w); return TRUE; }
/* A main loop takes back what it registered by asking the watch for its
   socket, so the socket must still be there while the watch is removed. */
static void h_remove_watch(DBusWatch *w, void *d) { hooks *h = d; h->removes++; h->removed_fd = dbus_watch_get_unix_fd(w); }
static void h_toggle_watch(DBusWatch *w, void *d) { (void)w; ((hooks *)d)->toggles++; }
static dbus_bool_t h_add_timeout(DBusTimeout *t, void *d) { hooks *h = d; h->timeout = t; h->tadds++; return TRUE; }
static void h_remove_timeout(DBusTimeout *t, void *d) { (void)t; ((hooks *)d)->tremoves++; }
static void h_toggle_timeout(DBusTimeout *t, void *d) { (void)t; (void)d; }
static int status_calls;
static void h_status(DBusConnection *c, DBusDispatchStatus s, void *d) { (void)c; (void)s; (*(int *)d)++; }

static void test_hooks(void)
{
    DBusConnection *c = connect_bus();
    hooks h;
    memset(&h, 0, sizeof h);
    status_calls = 0;
    CHECK(dbus_connection_set_watch_functions(c, h_add_watch, h_remove_watch, h_toggle_watch, &h, NULL), "set watch functions");
    CHECK(dbus_connection_set_timeout_functions(c, h_add_timeout, h_remove_timeout, h_toggle_timeout, &h, NULL), "set timeout functions");
    dbus_connection_set_dispatch_status_function(c, h_status, &status_calls, NULL);
    CHECK(h.adds == 1 && h.watch, "watch added for the live socket");
    int fd = -1;
    CHECK(dbus_connection_get_unix_fd(c, &fd) && dbus_watch_get_unix_fd(h.watch) == fd, "watch fd");
    CHECK(dbus_watch_get_flags(h.watch) & DBUS_WATCH_READABLE, "watch readable");

    /* drive the connection only through the watch, like an external loop */
    DBusPendingCall *p = NULL;
    DBusMessage *m = dbus_message_new_method_call("io.test.Svc", "/svc/x", "io.test.Svc", "Add");
    dbus_int32_t x = 1, y = 2;
    dbus_message_append_args(m, DBUS_TYPE_INT32, &x, DBUS_TYPE_INT32, &y, DBUS_TYPE_INVALID);
    int result = 0;
    notified = 0;
    CHECK(dbus_connection_send_with_reply(c, m, &p, 5000) && p, "send_with_reply");
    CHECK(h.tadds == 1 && h.timeout && dbus_timeout_get_interval(h.timeout) == 5000, "timeout registered with the loop");
    dbus_pending_call_set_notify(p, on_reply, &result, NULL);
    dbus_pending_call_unref(p);
    dbus_message_unref(m);
    int64_t end = now_ms() + 3000;
    while (!notified && now_ms() < end) {
        struct pollfd pf = { fd, POLLIN, 0 };
        if (poll(&pf, 1, 100) > 0) {
            dbus_watch_handle(h.watch, DBUS_WATCH_READABLE);
        }
        while (dbus_connection_dispatch(c) == DBUS_DISPATCH_DATA_REMAINS) {
        }
    }
    CHECK(notified && result == 3, "reply through the watch");
    CHECK(h.tremoves == 1, "timeout removed when the call completed");
    CHECK(status_calls >= 1, "dispatch status function called");

    /* the loop's timer firing ends a call that got no answer */
    m = dbus_message_new_method_call("io.test.Silent", "/x", "io.test.Svc", "Hang");
    notified = 0;
    int got = -1;
    dbus_connection_send_with_reply(c, m, &p, 10000);
    CHECK(h.tadds == 2, "second timeout");
    struct { int done; int iserr; } st = { 0, 0 };
    (void)st;
    dbus_timeout_handle(h.timeout);
    CHECK(dbus_pending_call_get_completed(p), "timer expiry completes the call");
    DBusMessage *er = dbus_pending_call_steal_reply(p);
    CHECK(er && dbus_message_get_type(er) == DBUS_MESSAGE_TYPE_ERROR
              && strcmp(dbus_message_get_error_name(er), DBUS_ERROR_NO_REPLY) == 0, "expiry is NoReply");
    (void)got;
    if (er) dbus_message_unref(er);
    dbus_pending_call_unref(p);
    dbus_message_unref(m);

    dbus_connection_close(c);
    CHECK(h.removes == 1, "watch removed on close");
    CHECK(h.added_fd >= 0 && h.removed_fd == h.added_fd, "its socket is still there while it is removed");
    dbus_connection_unref(c);
}

static DBusHandlerResult disc_filter(DBusConnection *c, DBusMessage *m, void *d)
{
    (void)c;
    if (dbus_message_is_signal(m, DBUS_INTERFACE_LOCAL, "Disconnected")) {
        (*(int *)d)++;
    }
    return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
}

static void test_disconnect(void)
{
    DBusError e;
    dbus_error_init(&e);
    DBusConnection *c = connect_bus();
    DBusConnection *peer = connect_bus();
    int seen = 0;
    dbus_connection_add_filter(c, disc_filter, &seen, NULL);
    dbus_bus_request_name(peer, "io.test.Gone", 0, &e);
    /* a call in flight when the callee leaves fails instead of hanging */
    DBusMessage *m = dbus_message_new_method_call("io.test.Gone", "/x", "io.test.Svc", "Hang");
    DBusPendingCall *p = NULL;
    dbus_connection_send_with_reply(c, m, &p, DBUS_TIMEOUT_INFINITE);
    dbus_message_unref(m);
    usleep(100000);
    dbus_connection_close(peer);
    dbus_connection_unref(peer);
    int64_t end = now_ms() + 3000;
    while (!dbus_pending_call_get_completed(p) && now_ms() < end) {
        dbus_connection_read_write_dispatch(c, 100);
    }
    DBusMessage *r = dbus_pending_call_steal_reply(p);
    CHECK(r && dbus_message_get_type(r) == DBUS_MESSAGE_TYPE_ERROR, "call to a vanished peer fails");
    if (r) dbus_message_unref(r);
    dbus_pending_call_unref(p);

    /* closing our own end queues the Disconnected signal */
    dbus_connection_close(c);
    CHECK(!dbus_connection_get_is_connected(c), "closed");
    CHECK(dbus_connection_get_dispatch_status(c) == DBUS_DISPATCH_DATA_REMAINS, "Disconnected is waiting");
    dbus_connection_dispatch(c);
    CHECK(seen == 1, "filter saw Disconnected");
    DBusMessage *sg = dbus_message_new_signal("/", "a.b", "C");
    CHECK(!dbus_connection_send(c, sg, NULL), "send on a closed connection fails");
    dbus_message_unref(sg);
    dbus_connection_unref(c);
    dbus_error_free(&e);
}

/* ---- threads: many blocking calls on one connection ---- */

static DBusConnection *shared_c;
static volatile int thread_failures;
static void *caller(void *arg)
{
    (void)arg;
    for (int i = 0; i < 100; i++) {
        DBusMessage *m = dbus_message_new_method_call("io.test.Svc", "/svc/t", "io.test.Svc", "Add");
        dbus_int32_t x = i, y = 1000, sum = 0;
        dbus_message_append_args(m, DBUS_TYPE_INT32, &x, DBUS_TYPE_INT32, &y, DBUS_TYPE_INVALID);
        DBusMessage *r = dbus_connection_send_with_reply_and_block(shared_c, m, 10000, NULL);
        if (!r || !dbus_message_get_args(r, NULL, DBUS_TYPE_INT32, &sum, DBUS_TYPE_INVALID) || sum != x + y) {
            thread_failures++;
        }
        if (r) dbus_message_unref(r);
        dbus_message_unref(m);
    }
    return NULL;
}

static void test_threads(DBusConnection *a)
{
    shared_c = a;
    pthread_t th[4];
    for (int i = 0; i < 4; i++) {
        pthread_create(&th[i], NULL, caller, NULL);
    }
    for (int i = 0; i < 4; i++) {
        pthread_join(th[i], NULL);
    }
    CHECK(thread_failures == 0, "400 concurrent blocking calls on one connection");
}

static void test_shared(void)
{
    DBusError e;
    dbus_error_init(&e);
    DBusConnection *x = dbus_bus_get(DBUS_BUS_SESSION, &e);
    DBusConnection *y = dbus_bus_get(DBUS_BUS_SESSION, &e);
    CHECK(x && x == y, "dbus_bus_get shares the connection");
    dbus_connection_unref(y);
    CHECK(dbus_connection_get_is_connected(x), "still connected after one unref");
    dbus_connection_set_exit_on_disconnect(x, FALSE);
    dbus_connection_close(x);
    dbus_connection_unref(x);
    DBusConnection *z = dbus_bus_get(DBUS_BUS_SESSION, &e);
    CHECK(z && dbus_connection_get_is_connected(z), "a new shared connection after the old one closed");
    dbus_connection_set_exit_on_disconnect(z, FALSE);
    dbus_connection_close(z);
    dbus_connection_unref(z);
}

static void test_validation(void)
{
    DBusError e;
    dbus_error_init(&e);
    CHECK(dbus_validate_path("/a/b", &e) && !dbus_validate_path("a/b", NULL) && !dbus_validate_path("/a/", NULL), "paths");
    CHECK(dbus_validate_bus_name("org.a.B", NULL) && !dbus_validate_bus_name("nodot", NULL), "bus names");
    CHECK(dbus_signature_validate("a{sv}i", NULL) && !dbus_signature_validate("a{vs}", NULL) && !dbus_signature_validate("(", NULL), "signatures");
    CHECK(dbus_signature_validate_single("a{sv}", NULL) && !dbus_signature_validate_single("ii", NULL), "single type");
    DBusSignatureIter it, sub;
    dbus_signature_iter_init(&it, "ia{s(ii)}v");
    CHECK(dbus_signature_iter_get_current_type(&it) == 'i', "sig iter 1");
    CHECK(dbus_signature_iter_next(&it) && dbus_signature_iter_get_current_type(&it) == 'a', "sig iter 2");
    char *s = dbus_signature_iter_get_signature(&it);
    CHECK(s && strcmp(s, "a{s(ii)}") == 0, "sig iter whole type");
    dbus_free(s);
    dbus_signature_iter_recurse(&it, &sub);
    CHECK(dbus_signature_iter_get_current_type(&sub) == DBUS_TYPE_DICT_ENTRY, "sig iter element");
    CHECK(dbus_signature_iter_next(&it) && dbus_signature_iter_get_current_type(&it) == 'v' && !dbus_signature_iter_next(&it), "sig iter end");
    /* a message cannot be built with a bad path, member or signature */
    CHECK(dbus_message_new_method_call("a.b", "bad", "a.b", "M") == NULL, "bad path refused");
    CHECK(dbus_message_new_method_call("a.b", "/p", "a.b", "bad member") == NULL, "bad member refused");
    DBusMessage *m = dbus_message_new_signal("/p", "a.b", "M");
    DBusMessageIter it2, ar;
    dbus_message_iter_init_append(m, &it2);
    CHECK(dbus_message_iter_open_container(&it2, 'a', "i", &ar), "open array");
    const char *str = "x";
    CHECK(!dbus_message_iter_append_basic(&ar, 's', &str), "wrong element type refused");
    dbus_message_iter_abandon_container(&it2, &ar);
    CHECK(strcmp(dbus_message_get_signature(m), "") == 0, "abandoned container leaves no signature");
    const char *bad = "\xff\xfe";
    CHECK(!dbus_message_iter_append_basic(&it2, 's', &bad), "invalid UTF-8 refused");
    dbus_message_unref(m);
}

static void test_extras(void)
{
    DBusError e;
    dbus_error_init(&e);
    /* a message built bare, the way Chromium does */
    DBusMessage *m = dbus_message_new(DBUS_MESSAGE_TYPE_METHOD_CALL);
    CHECK(m && dbus_message_set_path(m, "/p/q") && dbus_message_set_interface(m, "a.b.C")
              && dbus_message_set_member(m, "Go") && dbus_message_set_destination(m, "a.b.D"), "bare message setters");
    CHECK(!dbus_message_set_path(m, "bad") && !dbus_message_set_member(m, "no good"), "setters validate");
    CHECK(dbus_message_has_path(m, "/p/q") && dbus_message_has_destination(m, "a.b.D") && !dbus_message_has_sender(m, "x")
              && dbus_message_is_method_call(m, "a.b.C", "Go"), "has_ and is_method_call");
    const char *str = "text";
    dbus_int32_t num = -5;
    dbus_message_append_args(m, DBUS_TYPE_STRING, &str, DBUS_TYPE_INT32, &num, DBUS_TYPE_INVALID);
    dbus_message_set_serial(m, 77);
    char *wire = NULL;
    int len = 0;
    CHECK(dbus_message_marshal(m, &wire, &len) && len > 16, "marshal");
    DBusMessage *back = dbus_message_demarshal(wire, len, &e);
    const char *s2 = NULL;
    dbus_int32_t n2 = 0;
    CHECK(back && dbus_message_get_serial(back) == 77 && dbus_message_is_method_call(back, "a.b.C", "Go")
              && dbus_message_get_args(back, NULL, DBUS_TYPE_STRING, &s2, DBUS_TYPE_INT32, &n2, DBUS_TYPE_INVALID)
              && strcmp(s2, "text") == 0 && n2 == -5, "demarshal gives the message back");
    CHECK(!dbus_message_demarshal(wire, len - 1, &e) && dbus_error_is_set(&e), "truncated message refused");
    dbus_error_free(&e);
    dbus_free(wire);
    DBusMessage *cp = dbus_message_copy(back);
    CHECK(cp && dbus_message_has_signature(cp, "si") && dbus_message_get_serial(cp) == 77, "copy");
    CHECK(strcmp(dbus_message_type_to_string(DBUS_MESSAGE_TYPE_SIGNAL), "signal") == 0
              && dbus_message_type_from_string("error") == DBUS_MESSAGE_TYPE_ERROR, "type names");
    if (cp) dbus_message_unref(cp);
    if (back) dbus_message_unref(back);
    dbus_message_unref(m);

    /* error helpers */
    DBusError a, b;
    dbus_error_init(&a);
    dbus_error_init(&b);
    dbus_set_error_const(&a, "x.y.Z", "constant");
    CHECK(dbus_error_has_name(&a, "x.y.Z"), "has_name");
    dbus_move_error(&a, &b);
    CHECK(!dbus_error_is_set(&a) && dbus_error_is_set(&b) && strcmp(b.message, "constant") == 0, "move_error");
    dbus_error_free(&b);
    CHECK(dbus_validate_interface("a.b", NULL) && !dbus_validate_interface("ab", NULL)
              && dbus_validate_member("Go", NULL) && !dbus_validate_member("1x", NULL), "validate");

    /* a connection opened by address registers on its own, and has data slots */
    DBusConnection *c = dbus_connection_open_private(getenv("DBUS_SESSION_BUS_ADDRESS"), &e);
    CHECK(c && dbus_bus_get_unique_name(c) == NULL, "open_private does not say Hello");
    CHECK(c && dbus_bus_register(c, &e) && dbus_bus_get_unique_name(c), "bus_register");
    CHECK(c && dbus_bus_request_name(c, "io.test.Extra", 0, &e) == DBUS_REQUEST_NAME_REPLY_PRIMARY_OWNER, "request");
    CHECK(c && dbus_bus_release_name(c, "io.test.Extra", &e) == 1, "release_name");
    CHECK(c && dbus_bus_release_name(c, "io.test.Extra", &e) == 2, "release_name of a name nobody owns");
    CHECK(c && dbus_connection_can_send_type(c, DBUS_TYPE_UNIX_FD), "unix fds negotiated");
    dbus_int32_t slot = -1, again = -1;
    CHECK(dbus_connection_allocate_data_slot(&slot) && slot >= 0, "data slot");
    CHECK(dbus_connection_allocate_data_slot(&again) && again != slot, "second slot differs");
    int marker = 0;
    CHECK(c && dbus_connection_set_data(c, slot, &marker, NULL) && dbus_connection_get_data(c, slot) == &marker, "set/get data");
    CHECK(c && dbus_connection_get_data(c, again) == NULL, "other slot empty");
    dbus_connection_free_data_slot(&slot);
    dbus_connection_free_data_slot(&again);
    if (c) {
        dbus_connection_close(c);
        dbus_connection_unref(c);
    }
    char *esc = dbus_address_escape_value("a b/c%");
    CHECK(esc && strcmp(esc, "a%20b/c%25") == 0, "address escape");
    dbus_free(esc);
    int major = 0;
    dbus_get_version(&major, NULL, NULL);
    CHECK(major == 1, "version");
}

static int g_unregistered;
static void count_unregister(DBusConnection *c, void *d)
{
    (void)c;
    (void)d;
    g_unregistered++;
}

/* wpa_supplicant frees what it registered on the shared connection and drops its
 * reference expecting libdbus to keep the connection (and not call back). */
static void test_shared_connection_outlives_unref(void)
{
    DBusError e;
    dbus_error_init(&e);
    DBusConnection *c = dbus_bus_get(DBUS_BUS_SESSION, &e);
    CHECK(c != NULL, "shared get");
    DBusObjectPathVTable vt = { count_unregister, NULL, NULL, NULL, NULL, NULL };
    CHECK(c && dbus_connection_register_object_path(c, "/shared/keepalive", &vt, NULL), "register on the shared connection");
    int before = g_unregistered;
    if (c) {
        dbus_connection_unref(c);
    }
    CHECK(g_unregistered == before, "dropping the caller's reference does not tear the shared connection down");
    DBusConnection *again = dbus_bus_get(DBUS_BUS_SESSION, &e);
    CHECK(again == c, "the next get returns the same shared connection");
    if (again) {
        dbus_connection_unregister_object_path(again, "/shared/keepalive");
        dbus_connection_unref(again);
    }
}

static int g_wakeups;

static void count_wakeup(void *data)
{
    (void)data;
    g_wakeups++;
}

/* bluetoothd looks a path's data up again to add interfaces to it. */
static void test_object_path_data(DBusConnection *a, DBusConnection *b)
{
    static int marker;
    void *data = &g_wakeups;
    char **kids = NULL;
    DBusObjectPathVTable vt = { NULL, NULL, NULL, NULL, NULL, NULL };

    CHECK(dbus_connection_register_object_path(a, "/tree/one/leaf", &vt, &marker), "register a leaf");
    CHECK(dbus_connection_register_object_path(a, "/tree/two", &vt, NULL), "register a second child");
    CHECK(dbus_connection_get_object_path_data(a, "/tree/one/leaf", &data) && data == &marker, "path data is returned");
    CHECK(dbus_connection_get_object_path_data(a, "/tree/none", &data) && data == NULL, "no data for an unregistered path, result TRUE");
    CHECK(dbus_connection_list_registered(a, "/tree", &kids) && kids && kids[0] && kids[1] && !kids[2], "two children below /tree");
    CHECK(kids && ((!strcmp(kids[0], "one") && !strcmp(kids[1], "two")) || (!strcmp(kids[0], "two") && !strcmp(kids[1], "one"))), "children are one and two");
    dbus_free_string_array(kids);
    dbus_connection_unregister_object_path(a, "/tree/one/leaf");
    dbus_connection_unregister_object_path(a, "/tree/two");

    CHECK(dbus_type_is_container(DBUS_TYPE_ARRAY) && dbus_type_is_container(DBUS_TYPE_VARIANT) && !dbus_type_is_container(DBUS_TYPE_STRING), "container types");
    CHECK(dbus_type_is_fixed(DBUS_TYPE_UINT32) && !dbus_type_is_fixed(DBUS_TYPE_STRING), "fixed types");
    CHECK(dbus_type_is_valid(DBUS_TYPE_STRING) && dbus_type_is_valid(DBUS_TYPE_ARRAY) && !dbus_type_is_valid('z'), "valid types");

    /* An event loop that never sets a dispatch status function is woken by the arrival. */
    g_wakeups = 0;
    dbus_connection_set_wakeup_main_function(a, count_wakeup, NULL, NULL);
    DBusMessage *sig = dbus_message_new_signal("/wake", "io.test.Wake", "Up");
    dbus_message_set_destination(sig, dbus_bus_get_unique_name(a));
    dbus_connection_send(b, sig, NULL);
    dbus_connection_flush(b);
    dbus_message_unref(sig);
    for (int i = 0; i < 50 && g_wakeups == 0; i++) {
        dbus_connection_read_write(a, 100);
    }
    CHECK(g_wakeups > 0, "an arriving message wakes the main loop");
    dbus_connection_set_wakeup_main_function(a, NULL, NULL, NULL);
}

int main(void)
{
    service svc;
    svc_start(&svc, "io.test.Svc");
    DBusConnection *a = connect_bus(), *b = connect_bus(), *silent = connect_bus();
    test_names(a, b);
    test_calls(a);
    test_signals(a, b);
    test_pending(a);
    test_timeout(a, silent);
    test_fd(a);
    test_hooks();
    test_disconnect();
    test_threads(a);
    test_shared();
    test_validation();
    test_extras();
    test_shared_connection_outlives_unref();
    test_object_path_data(a, b);
    dbus_connection_close(silent);
    dbus_connection_unref(silent);
    dbus_connection_close(b);
    dbus_connection_unref(b);
    dbus_connection_close(a);
    dbus_connection_unref(a);
    svc_stop(&svc);
    printf("%d checks, %d failed\n", checks, failures);
    return failures ? 1 : 0;
}
