/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Client side of a bus connection: address parsing, SASL EXTERNAL, framing,
 * descriptor passing, pending calls, filters and object paths, and the hooks
 * (watches, timeouts, dispatch status) an event loop plugs into.
 *
 * Locking: one recursive mutex per connection. It is released while polling
 * and around every call into user code (handlers, notify functions). The
 * watch, timeout and dispatch-status callbacks are the exception: they run
 * with the lock held, which is safe because the lock is recursive, but they
 * must not block on another thread's use of the connection. Only one thread
 * at a time waits in poll(); the others wait on a condition variable. */

#include "internal.h"

#include <errno.h>
#include <limits.h>
#include <fcntl.h>
#include <poll.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/uio.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

#ifndef MSG_NOSIGNAL
#define MSG_NOSIGNAL 0
#endif

#define DEFAULT_TIMEOUT_MS 25000
#define AUTH_TIMEOUT_MS 25000
#define READ_CHUNK 65536

typedef struct qnode {
    DBusMessage *m;
    struct qnode *next;
} qnode;

typedef struct outitem {
    mb_msg *wire;
    size_t off;
    int *fds;
    int nfds;
    bool fds_sent;
    struct outitem *next;
} outitem;

typedef struct filter {
    DBusHandleMessageFunction fn;
    void *data;
    DBusFreeFunction free_data;
    struct filter *next;
} filter;

typedef struct objpath {
    char *path;
    DBusObjectPathVTable vt;
    void *data;
    bool fallback;
    struct objpath *next;
} objpath;

struct DBusWatch {
    DBusConnection *conn;
    void *data;
    DBusFreeFunction free_data;
};

struct DBusTimeout {
    DBusPendingCall *pending;
    int interval;
    void *data;
    DBusFreeFunction free_data;
};

struct DBusPendingCall {
    int refs;
    DBusConnection *conn;
    uint32_t serial;
    DBusMessage *reply;
    bool completed, blocking, cancelled, in_list, in_nq;
    int64_t deadline;
    DBusTimeout *timeout;
    DBusPendingCallNotifyFunction notify;
    void *notify_data;
    DBusFreeFunction notify_free;
    DBusPendingCall *next, *nnext;
};

struct DBusConnection {
    int refs;
    pthread_mutex_t mu;
    pthread_cond_t cond;
    int fd;
    bool connected, unix_fd_ok, io_busy, dispatching, exit_on_disconnect, no_builtin_filters;
    int shared_slot;
    char *unique_name;
    uint32_t next_serial;
    mb_buf rbuf;
    int *fdq;
    int nfdq;
    outitem *outh, *outt;
    qnode *inh, *int_;
    DBusPendingCall *pend, *nqh, *nqt;
    filter *filters;
    objpath *paths;
    DBusWatch *watch;
    bool wwant;
    DBusAddWatchFunction add_watch;
    DBusRemoveWatchFunction remove_watch;
    DBusWatchToggledFunction toggle_watch;
    void *watch_data;
    DBusFreeFunction watch_free;
    DBusAddTimeoutFunction add_timeout;
    DBusRemoveTimeoutFunction remove_timeout;
    DBusTimeoutToggledFunction toggle_timeout;
    void *timeout_data;
    DBusFreeFunction timeout_free;
    DBusDispatchStatusFunction status_fn;
    void *status_data;
    DBusFreeFunction status_free;
    DBusDispatchStatus last_status;
    struct slot { void *data; DBusFreeFunction free_data; } *slots;
    int nslots;
    DBusWakeupMainFunction wakeup;
    void *wakeup_data;
    DBusFreeFunction wakeup_free;
};

#define LOCK(c) pthread_mutex_lock(&(c)->mu)
#define UNLOCK(c) pthread_mutex_unlock(&(c)->mu)

static void disconnect_locked(DBusConnection *c);
static void complete_locked(DBusConnection *c, DBusPendingCall *p, DBusMessage *reply);

/* ------------------------------------------------------------- addresses */

static char *unescape(const char *s, size_t n)
{
    char *out = malloc(n + 1);
    size_t o = 0;
    for (size_t i = 0; out && i < n; i++) {
        if (s[i] == '%' && n - i >= 3) {
            char h[3] = { s[i + 1], s[i + 2], 0 };
            out[o++] = (char)strtol(h, NULL, 16);
            i += 2;
        } else {
            out[o++] = s[i];
        }
    }
    if (out) {
        out[o] = 0;
    }
    return out;
}

/* One "unix:key=value,..." entry to a socket address. */
static bool entry_to_sockaddr(const char *entry, size_t n, struct sockaddr_un *sa, socklen_t *len,
                              char *why, size_t whylen)
{
    if (n < 5 || strncmp(entry, "unix:", 5) != 0) {
        snprintf(why, whylen, "unsupported transport in \"%.*s\"", (int)n, entry);
        return false;
    }
    char *path = NULL, *abstract = NULL;
    bool runtime = false;
    const char *p = entry + 5, *end = entry + n;
    while (p < end) {
        const char *comma = memchr(p, ',', (size_t)(end - p));
        const char *e = comma ? comma : end;
        const char *eq = memchr(p, '=', (size_t)(e - p));
        if (eq) {
            size_t kl = (size_t)(eq - p);
            char *val = unescape(eq + 1, (size_t)(e - eq - 1));
            if (kl == 4 && strncmp(p, "path", 4) == 0) {
                free(path);
                path = val;
            } else if (kl == 8 && strncmp(p, "abstract", 8) == 0) {
                free(abstract);
                abstract = val;
            } else if (kl == 7 && strncmp(p, "runtime", 7) == 0) {
                runtime = val && strcmp(val, "yes") == 0;
                free(val);
            } else {
                free(val);
            }
        }
        p = e + 1;
    }
    memset(sa, 0, sizeof *sa);
    sa->sun_family = AF_UNIX;
    bool ok = false;
    if (runtime) {
        const char *dir = getenv("XDG_RUNTIME_DIR");
        if (!dir || !*dir) {
            snprintf(why, whylen, "runtime=yes without XDG_RUNTIME_DIR");
        } else if (snprintf(sa->sun_path, sizeof sa->sun_path, "%s/bus", dir) >= (int)sizeof sa->sun_path) {
            snprintf(why, whylen, "socket path too long");
        } else {
            *len = (socklen_t)sizeof *sa;
            ok = true;
        }
    } else if (path) {
        if (strlen(path) >= sizeof sa->sun_path) {
            snprintf(why, whylen, "socket path too long");
        } else {
            strcpy(sa->sun_path, path);
            *len = (socklen_t)sizeof *sa;
            ok = true;
        }
    } else if (abstract) {
#ifdef __linux__
        size_t al = strlen(abstract);
        if (al + 1 > sizeof sa->sun_path) {
            snprintf(why, whylen, "socket name too long");
        } else {
            memcpy(sa->sun_path + 1, abstract, al);
            *len = (socklen_t)(offsetof(struct sockaddr_un, sun_path) + 1 + al);
            ok = true;
        }
#else
        snprintf(why, whylen, "abstract sockets are not available on this system");
#endif
    } else {
        snprintf(why, whylen, "no path, abstract or runtime key");
    }
    free(path);
    free(abstract);
    return ok;
}

/* ------------------------------------------------------------------ SASL */

static bool write_all(int fd, const void *d, size_t n)
{
    const char *p = d;
    while (n) {
        ssize_t w = send(fd, p, n, MSG_NOSIGNAL);
        if (w < 0) {
            if (errno == EINTR) {
                continue;
            }
            return false;
        }
        p += w;
        n -= (size_t)w;
    }
    return true;
}

static bool read_line(int fd, char *buf, size_t cap)
{
    int64_t deadline = lmb_now_ms() + AUTH_TIMEOUT_MS;
    size_t n = 0;
    for (;;) {
        int64_t rem = deadline - lmb_now_ms();
        struct pollfd pf = { fd, POLLIN, 0 };
        if (rem <= 0 || poll(&pf, 1, (int)rem) <= 0) {
            if (rem > 0 && errno == EINTR) {
                continue;
            }
            return false;
        }
        char ch;
        ssize_t r = read(fd, &ch, 1);
        if (r <= 0) {
            return false;
        }
        if (ch == '\n') {
            if (n && buf[n - 1] == '\r') {
                n--;
            }
            buf[n] = 0;
            return true;
        }
        if (n + 1 >= cap) {
            return false;
        }
        buf[n++] = ch;
    }
}

static bool auth_client(int fd, bool *fd_ok, DBusError *error)
{
    char uid[32], hex[80], cmd[160], line[512];
    snprintf(uid, sizeof uid, "%lu", (unsigned long)geteuid());
    size_t h = 0;
    for (const char *p = uid; *p; p++) {
        h += (size_t)snprintf(hex + h, sizeof hex - h, "%02x", (unsigned char)*p);
    }
    int cl = snprintf(cmd, sizeof cmd, "%cAUTH EXTERNAL %s\r\n", 0, hex);
    if (!write_all(fd, cmd, (size_t)cl) || !read_line(fd, line, sizeof line)) {
        return lmb_set_error(error, DBUS_ERROR_IO_ERROR, "Lost the connection during authentication");
    }
    if (strncmp(line, "OK ", 3) != 0 && strcmp(line, "OK") != 0) {
        return lmb_set_error(error, DBUS_ERROR_AUTH_FAILED, "The bus refused EXTERNAL authentication: %s", line);
    }
    static const char neg[] = "NEGOTIATE_UNIX_FD\r\n";
    if (!write_all(fd, neg, sizeof neg - 1) || !read_line(fd, line, sizeof line)) {
        return lmb_set_error(error, DBUS_ERROR_IO_ERROR, "Lost the connection during authentication");
    }
    *fd_ok = strcmp(line, "AGREE_UNIX_FD") == 0;
    if (!*fd_ok && strncmp(line, "ERROR", 5) != 0) {
        return lmb_set_error(error, DBUS_ERROR_AUTH_FAILED, "Unexpected answer from the bus: %s", line);
    }
    static const char begin[] = "BEGIN\r\n";
    if (!write_all(fd, begin, sizeof begin - 1)) {
        return lmb_set_error(error, DBUS_ERROR_IO_ERROR, "Lost the connection during authentication");
    }
    return true;
}

static int set_cloexec_nonblock(int fd, bool nonblock)
{
    int fl = fcntl(fd, F_GETFD);
    if (fl < 0 || fcntl(fd, F_SETFD, fl | FD_CLOEXEC) < 0) {
        return -1;
    }
    if (nonblock) {
        fl = fcntl(fd, F_GETFL);
        if (fl < 0 || fcntl(fd, F_SETFL, fl | O_NONBLOCK) < 0) {
            return -1;
        }
    }
    return 0;
}

/* ------------------------------------------------------------ construction */

static DBusConnection *conn_new(int fd, bool unix_fd_ok)
{
    DBusConnection *c = calloc(1, sizeof *c);
    if (!c) {
        return NULL;
    }
    pthread_mutexattr_t ma;
    pthread_mutexattr_init(&ma);
    pthread_mutexattr_settype(&ma, PTHREAD_MUTEX_RECURSIVE);
    pthread_mutex_init(&c->mu, &ma);
    pthread_mutexattr_destroy(&ma);
    pthread_cond_init(&c->cond, NULL);
    c->refs = 1;
    c->fd = fd;
    c->connected = true;
    c->unix_fd_ok = unix_fd_ok;
    c->shared_slot = -1;
    c->next_serial = 1;
    c->last_status = DBUS_DISPATCH_COMPLETE;
    c->watch = calloc(1, sizeof *c->watch);
    if (!c->watch) {
        free(c);
        return NULL;
    }
    c->watch->conn = c;
    return c;
}

DBusConnection *lmb_connection_open(const char *address, DBusError *error)
{
    char why[256] = "no address";
    const char *p = address ? address : "";
    while (*p) {
        const char *semi = strchr(p, ';');
        size_t n = semi ? (size_t)(semi - p) : strlen(p);
        struct sockaddr_un sa;
        socklen_t sl = 0;
        if (n && entry_to_sockaddr(p, n, &sa, &sl, why, sizeof why)) {
            int fd = socket(AF_UNIX, SOCK_STREAM, 0);
            if (fd >= 0 && set_cloexec_nonblock(fd, false) == 0) {
#ifdef SO_NOSIGPIPE
                int one = 1;
                setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one);
#endif
                if (connect(fd, (struct sockaddr *)&sa, sl) == 0) {
                    bool fd_ok = false;
                    if (!auth_client(fd, &fd_ok, error)) {
                        close(fd);
                        return NULL;
                    }
                    if (set_cloexec_nonblock(fd, true) != 0) {
                        close(fd);
                        lmb_set_error(error, DBUS_ERROR_FAILED, "fcntl: %s", strerror(errno));
                        return NULL;
                    }
                    DBusConnection *c = conn_new(fd, fd_ok);
                    if (!c) {
                        close(fd);
                        lmb_set_error(error, DBUS_ERROR_NO_MEMORY, "Out of memory");
                    }
                    return c;
                }
                snprintf(why, sizeof why, "%s", strerror(errno));
            }
            if (fd >= 0) {
                close(fd);
            }
        }
        p += n + (semi ? 1 : 0);
    }
    lmb_set_error(error, DBUS_ERROR_NO_SERVER, "Failed to connect to \"%s\": %s", address ? address : "", why);
    return NULL;
}

void lmb_connection_set_unique_name(DBusConnection *c, const char *name)
{
    LOCK(c);
    free(c->unique_name);
    c->unique_name = strdup(name);
    UNLOCK(c);
}

const char *dbus_bus_get_unique_name(DBusConnection *c)
{
    return c->unique_name;
}

/* --------------------------------------------------------- shared buses */

static pthread_mutex_t shared_mu = PTHREAD_MUTEX_INITIALIZER;
static DBusConnection *shared_conn[2];

DBusConnection *lmb_shared_ref(int slot)
{
    pthread_mutex_lock(&shared_mu);
    DBusConnection *c = shared_conn[slot];
    if (c && c->connected) {
        __atomic_add_fetch(&c->refs, 1, __ATOMIC_RELAXED);
    } else {
        c = NULL;
    }
    pthread_mutex_unlock(&shared_mu);
    return c;
}

/* The table keeps a reference of its own, as libdbus does: a program may drop its
 * reference to the shared bus connection and expect it, and the object paths and
 * callbacks registered on it, to stay alive. */
bool lmb_shared_store(int slot, DBusConnection *c)
{
    bool ok = false;
    DBusConnection *dead = NULL;
    pthread_mutex_lock(&shared_mu);
    if (!shared_conn[slot] || !shared_conn[slot]->connected) {
        dead = shared_conn[slot];
        shared_conn[slot] = c;
        c->shared_slot = slot;
        __atomic_add_fetch(&c->refs, 1, __ATOMIC_RELAXED);
        ok = true;
    }
    pthread_mutex_unlock(&shared_mu);
    if (dead) {
        dbus_connection_unref(dead);
    }
    return ok;
}

/* ------------------------------------------------------------ ref counting */

DBusConnection *dbus_connection_ref(DBusConnection *c)
{
    __atomic_add_fetch(&c->refs, 1, __ATOMIC_RELAXED);
    return c;
}

static void free_connection(DBusConnection *c)
{
    LOCK(c);
    disconnect_locked(c);
    if (c->fd >= 0) {
        close(c->fd);
        c->fd = -1;
    }
    UNLOCK(c);
    for (objpath *o = c->paths; o;) {
        objpath *n = o->next;
        if (o->vt.unregister_function) {
            o->vt.unregister_function(c, o->data);
        }
        free(o->path);
        free(o);
        o = n;
    }
    for (filter *f = c->filters; f;) {
        filter *n = f->next;
        if (f->free_data) {
            f->free_data(f->data);
        }
        free(f);
        f = n;
    }
    while (c->inh) {
        qnode *n = c->inh->next;
        dbus_message_unref(c->inh->m);
        free(c->inh);
        c->inh = n;
    }
    if (c->watch_free) {
        c->watch_free(c->watch_data);
    }
    if (c->timeout_free) {
        c->timeout_free(c->timeout_data);
    }
    if (c->status_free) {
        c->status_free(c->status_data);
    }
    for (int i = 0; i < c->nslots; i++) {
        if (c->slots[i].free_data) {
            c->slots[i].free_data(c->slots[i].data);
        }
    }
    free(c->slots);
    if (c->wakeup_free) {
        c->wakeup_free(c->wakeup_data);
    }
    mb_buf_free(&c->rbuf);
    for (int i = 0; i < c->nfdq; i++) {
        close(c->fdq[i]);
    }
    free(c->fdq);
    free(c->unique_name);
    pthread_cond_destroy(&c->cond);
    pthread_mutex_destroy(&c->mu);
    free(c);
}

void dbus_connection_unref(DBusConnection *c)
{
    if (!c) {
        return;
    }
    int n;
    if (c->shared_slot >= 0) {
        /* Decrement under the table lock so dbus_bus_get cannot revive it. */
        pthread_mutex_lock(&shared_mu);
        n = __atomic_sub_fetch(&c->refs, 1, __ATOMIC_ACQ_REL);
        if (n == 0 && shared_conn[c->shared_slot] == c) {
            shared_conn[c->shared_slot] = NULL;
        }
        pthread_mutex_unlock(&shared_mu);
    } else {
        n = __atomic_sub_fetch(&c->refs, 1, __ATOMIC_ACQ_REL);
    }
    if (n == 0) {
        free_connection(c);
    }
}

/* ------------------------------------------------------------ status hooks */

static DBusDispatchStatus status_locked(DBusConnection *c)
{
    return (c->inh || c->nqh) ? DBUS_DISPATCH_DATA_REMAINS : DBUS_DISPATCH_COMPLETE;
}

/* Tell the event loop when there is something to dispatch (or nothing left). */
static void report_status(DBusConnection *c)
{
    LOCK(c);
    DBusDispatchStatus st = status_locked(c);
    if (st != c->last_status) {
        c->last_status = st;
        if (c->status_fn) {
            c->status_fn(c, st, c->status_data);
        }
    }
    UNLOCK(c);
}

static void want_write_locked(DBusConnection *c)
{
    bool want = c->outh != NULL;
    if (want != c->wwant) {
        c->wwant = want;
        if (c->watch && c->toggle_watch) {
            c->toggle_watch(c->watch, c->watch_data);
        }
    }
}

/* ------------------------------------------------------------- pending */

static DBusPendingCall *pending_new(DBusConnection *c, uint32_t serial)
{
    DBusPendingCall *p = calloc(1, sizeof *p);
    if (!p) {
        return NULL;
    }
    p->refs = 1;
    p->conn = dbus_connection_ref(c);
    p->serial = serial;
    return p;
}

DBusPendingCall *dbus_pending_call_ref(DBusPendingCall *p)
{
    __atomic_add_fetch(&p->refs, 1, __ATOMIC_RELAXED);
    return p;
}

void dbus_pending_call_unref(DBusPendingCall *p)
{
    if (!p || __atomic_sub_fetch(&p->refs, 1, __ATOMIC_ACQ_REL) != 0) {
        return;
    }
    if (p->reply) {
        dbus_message_unref(p->reply);
    }
    if (p->notify_free) {
        p->notify_free(p->notify_data);
    }
    dbus_connection_unref(p->conn);
    free(p);
}

static void remove_timeout_locked(DBusConnection *c, DBusPendingCall *p)
{
    if (p->timeout) {
        if (c->remove_timeout) {
            c->remove_timeout(p->timeout, c->timeout_data);
        }
        if (p->timeout->free_data) {
            p->timeout->free_data(p->timeout->data);
        }
        free(p->timeout);
        p->timeout = NULL;
    }
}

static void list_remove_locked(DBusConnection *c, DBusPendingCall *p)
{
    if (!p->in_list) {
        return;
    }
    for (DBusPendingCall **pp = &c->pend; *pp; pp = &(*pp)->next) {
        if (*pp == p) {
            *pp = p->next;
            break;
        }
    }
    p->in_list = false;
    remove_timeout_locked(c, p);
    dbus_pending_call_unref(p); /* the list's reference; the caller holds another */
}

static void notify_queue_locked(DBusConnection *c, DBusPendingCall *p)
{
    if (p->in_nq || !p->notify || p->cancelled) {
        return;
    }
    p->in_nq = true;
    dbus_pending_call_ref(p);
    p->nnext = NULL;
    if (c->nqt) {
        c->nqt->nnext = p;
    } else {
        c->nqh = p;
    }
    c->nqt = p;
}

static void complete_locked(DBusConnection *c, DBusPendingCall *p, DBusMessage *reply)
{
    dbus_pending_call_ref(p); /* the list may hold the last reference */
    list_remove_locked(c, p);
    p->reply = reply;
    __atomic_store_n(&p->completed, true, __ATOMIC_RELEASE);
    if (!p->blocking) {
        notify_queue_locked(c, p);
    }
    pthread_cond_broadcast(&c->cond);
    dbus_pending_call_unref(p);
}

static void fail_locked(DBusConnection *c, DBusPendingCall *p, const char *name, const char *text)
{
    DBusMessage *e = lmb_message_error_reply(p->serial, NULL, name, text);
    complete_locked(c, p, e);
}

static void expire_locked(DBusConnection *c)
{
    int64_t now = lmb_now_ms();
    for (DBusPendingCall *p = c->pend; p;) {
        DBusPendingCall *n = p->next;
        if (p->deadline && p->deadline <= now) {
            fail_locked(c, p, DBUS_ERROR_NO_REPLY,
                        "Did not receive a reply. Possible causes include: the remote application "
                        "did not send a reply, the message bus security policy blocked the reply, "
                        "the reply timeout expired, or the network connection was broken.");
        }
        p = n;
    }
}

static int effective_timeout(int ms)
{
    return ms == DBUS_TIMEOUT_USE_DEFAULT ? DEFAULT_TIMEOUT_MS : ms;
}

/* Register a pending call; the caller holds the lock and a reference on c. */
static void pending_register_locked(DBusConnection *c, DBusPendingCall *p, int timeout_ms)
{
    int t = effective_timeout(timeout_ms);
    p->deadline = t == DBUS_TIMEOUT_INFINITE ? 0 : lmb_now_ms() + (t > 0 ? t : 1);
    p->next = c->pend;
    c->pend = p;
    p->in_list = true;
    dbus_pending_call_ref(p);
    if (!p->blocking && p->deadline && c->add_timeout) {
        DBusTimeout *to = calloc(1, sizeof *to);
        if (to) {
            to->pending = p;
            to->interval = t;
            p->timeout = to;
            if (!c->add_timeout(to, c->timeout_data)) {
                free(to);
                p->timeout = NULL;
            }
        }
    }
}

dbus_bool_t dbus_pending_call_set_notify(DBusPendingCall *p, DBusPendingCallNotifyFunction fn,
                                         void *data, DBusFreeFunction free_data)
{
    DBusConnection *c = p->conn;
    LOCK(c);
    if (p->notify_free) {
        p->notify_free(p->notify_data);
    }
    p->notify = fn;
    p->notify_data = data;
    p->notify_free = free_data;
    if (p->completed) {
        notify_queue_locked(c, p);
    }
    UNLOCK(c);
    report_status(c);
    return TRUE;
}

void dbus_pending_call_cancel(DBusPendingCall *p)
{
    DBusConnection *c = p->conn;
    LOCK(c);
    p->cancelled = true;
    list_remove_locked(c, p);
    UNLOCK(c);
}

dbus_bool_t dbus_pending_call_get_completed(DBusPendingCall *p)
{
    return __atomic_load_n(&p->completed, __ATOMIC_ACQUIRE);
}

DBusMessage *dbus_pending_call_steal_reply(DBusPendingCall *p)
{
    return __atomic_exchange_n(&p->reply, NULL, __ATOMIC_ACQ_REL);
}

/* ------------------------------------------------------------- transport */

static void out_free(outitem *o)
{
    if (!o->fds_sent) {
        for (int i = 0; i < o->nfds; i++) {
            close(o->fds[i]);
        }
    }
    free(o->fds);
    mb_msg_unref(o->wire);
    free(o);
}

/* Returns false when the connection broke. */
static bool write_locked(DBusConnection *c)
{
    while (c->outh) {
        outitem *o = c->outh;
        struct iovec iov = { o->wire->data + o->off, o->wire->len - o->off };
        struct msghdr mh;
        union {
            struct cmsghdr h;
            char buf[CMSG_SPACE(sizeof(int) * MB_MAX_MSG_FDS)];
        } ctl;
        memset(&mh, 0, sizeof mh);
        mh.msg_iov = &iov;
        mh.msg_iovlen = 1;
        if (o->nfds && !o->fds_sent) {
            memset(&ctl, 0, sizeof ctl);
            mh.msg_control = ctl.buf;
            mh.msg_controllen = CMSG_SPACE(sizeof(int) * (size_t)o->nfds);
            struct cmsghdr *ch = CMSG_FIRSTHDR(&mh);
            ch->cmsg_level = SOL_SOCKET;
            ch->cmsg_type = SCM_RIGHTS;
            ch->cmsg_len = CMSG_LEN(sizeof(int) * (size_t)o->nfds);
            memcpy(CMSG_DATA(ch), o->fds, sizeof(int) * (size_t)o->nfds);
        }
        ssize_t n = sendmsg(c->fd, &mh, MSG_NOSIGNAL);
        if (n < 0) {
            if (errno == EINTR) {
                continue;
            }
            if (errno == EAGAIN || errno == EWOULDBLOCK) {
                break;
            }
            return false;
        }
        if (n > 0 && o->nfds && !o->fds_sent) {
            for (int i = 0; i < o->nfds; i++) {
                close(o->fds[i]);
            }
            o->fds_sent = true;
        }
        o->off += (size_t)n;
        if (o->off >= o->wire->len) {
            c->outh = o->next;
            if (!c->outh) {
                c->outt = NULL;
            }
            out_free(o);
        }
    }
    want_write_locked(c);
    return true;
}

static void received_locked(DBusConnection *c, DBusMessage *m)
{
    if ((m->type == DBUS_MESSAGE_TYPE_METHOD_RETURN || m->type == DBUS_MESSAGE_TYPE_ERROR)
        && m->has_reply_serial) {
        for (DBusPendingCall *p = c->pend; p; p = p->next) {
            if (p->serial == m->reply_serial) {
                complete_locked(c, p, m);
                return;
            }
        }
    }
    qnode *n = malloc(sizeof *n);
    if (!n) {
        dbus_message_unref(m);
        return;
    }
    n->m = m;
    n->next = NULL;
    if (c->int_) {
        c->int_->next = n;
    } else {
        c->inh = n;
    }
    c->int_ = n;
    pthread_cond_broadcast(&c->cond);
    /* A loop that dispatches from this call (wpa_supplicant) never sets a
     * dispatch status function and would leave the message unanswered. */
    if (c->wakeup) {
        c->wakeup(c->wakeup_data);
    }
}

static void parse_locked(DBusConnection *c)
{
    while (c->connected && c->rbuf.len > 0) {
        size_t total;
        mb_parse_result r = mb_msg_peek(c->rbuf.p, c->rbuf.len, &total);
        if (r == MB_PARSE_NEED_MORE) {
            break;
        }
        if (r == MB_PARSE_INVALID) {
            disconnect_locked(c);
            return;
        }
        if (c->rbuf.len < total) {
            break;
        }
        mb_msg view;
        const char *why;
        if (mb_msg_view(c->rbuf.p, total, &view, &why) != MB_PARSE_OK) {
            disconnect_locked(c);
            return;
        }
        DBusMessage *m = lmb_message_from_wire(&view, c->rbuf.p, c->fdq, c->nfdq);
        if (!m) {
            disconnect_locked(c);
            return;
        }
        int used = (int)view.unix_fds;
        if (used) {
            memmove(c->fdq, c->fdq + used, sizeof(int) * (size_t)(c->nfdq - used));
            c->nfdq -= used;
        }
        mb_buf_consume(&c->rbuf, total);
        received_locked(c, m);
    }
}

static void read_locked(DBusConnection *c)
{
    bool eof = false;
    static _Thread_local uint8_t chunk[READ_CHUNK];
    while (c->connected) {
        union {
            struct cmsghdr h;
            char buf[CMSG_SPACE(sizeof(int) * MB_MAX_UNIX_FDS)];
        } ctl;
        struct iovec iov = { chunk, sizeof chunk };
        struct msghdr mh;
        memset(&mh, 0, sizeof mh);
        mh.msg_iov = &iov;
        mh.msg_iovlen = 1;
        mh.msg_control = ctl.buf;
        mh.msg_controllen = sizeof ctl.buf;
        ssize_t n = recvmsg(c->fd, &mh, 0);
        if (n < 0) {
            if (errno == EINTR) {
                continue;
            }
            if (errno != EAGAIN && errno != EWOULDBLOCK) {
                eof = true;
            }
            break;
        }
        if (n == 0) {
            eof = true;
            break;
        }
        for (struct cmsghdr *ch = CMSG_FIRSTHDR(&mh); ch; ch = CMSG_NXTHDR(&mh, ch)) {
            if (ch->cmsg_level != SOL_SOCKET || ch->cmsg_type != SCM_RIGHTS) {
                continue;
            }
            int cnt = (int)((ch->cmsg_len - CMSG_LEN(0)) / sizeof(int));
            int *nf = realloc(c->fdq, sizeof(int) * (size_t)(c->nfdq + cnt));
            for (int i = 0; i < cnt; i++) {
                int fd;
                memcpy(&fd, CMSG_DATA(ch) + sizeof(int) * (size_t)i, sizeof fd);
                if (nf) {
                    fcntl(fd, F_SETFD, FD_CLOEXEC);
                    nf[c->nfdq + i] = fd;
                } else {
                    close(fd);
                }
            }
            if (nf) {
                c->fdq = nf;
                c->nfdq += cnt;
            }
        }
        if (!mb_buf_append(&c->rbuf, chunk, (size_t)n)) {
            eof = true;
            break;
        }
        if ((size_t)n < sizeof chunk) {
            break;
        }
    }
    parse_locked(c);
    if (eof) {
        disconnect_locked(c);
    }
}

static void disconnect_locked(DBusConnection *c)
{
    if (!c->connected) {
        return;
    }
    c->connected = false;
    /* The watch goes first, while its socket and flags are still the
       ones it was added with, as with libdbus: a main loop takes back
       what it registered by asking the watch for them. */
    if (c->watch) {
        if (c->remove_watch) {
            c->remove_watch(c->watch, c->watch_data);
        }
        if (c->watch->free_data) {
            c->watch->free_data(c->watch->data);
        }
        free(c->watch);
        c->watch = NULL;
    }
    shutdown(c->fd, SHUT_RDWR);
    if (!c->io_busy) {
        close(c->fd);
        c->fd = -1;
    }
    while (c->outh) {
        outitem *o = c->outh;
        c->outh = o->next;
        out_free(o);
    }
    c->outt = NULL;
    for (DBusPendingCall *p = c->pend; p;) {
        DBusPendingCall *n = p->next;
        fail_locked(c, p, DBUS_ERROR_DISCONNECTED, "Connection was disconnected before a reply was received");
        p = n;
    }
    DBusMessage *d = dbus_message_new_signal(DBUS_PATH_LOCAL, DBUS_INTERFACE_LOCAL, "Disconnected");
    if (d) {
        received_locked(c, d);
    }
    pthread_cond_broadcast(&c->cond);
}

/* One round of waiting for the socket; timeout_ms < 0 waits for ever. */
static void iterate_locked(DBusConnection *c, int timeout_ms)
{
    if (!c->connected) {
        return;
    }
    if (c->io_busy) {
        if (timeout_ms != 0) {
            struct timespec ts;
            clock_gettime(CLOCK_REALTIME, &ts);
            int ms = timeout_ms < 0 ? 1000 : timeout_ms;
            ts.tv_sec += ms / 1000;
            ts.tv_nsec += (long)(ms % 1000) * 1000000L;
            if (ts.tv_nsec >= 1000000000L) {
                ts.tv_sec++;
                ts.tv_nsec -= 1000000000L;
            }
            pthread_cond_timedwait(&c->cond, &c->mu, &ts);
        }
        return;
    }
    int64_t now = lmb_now_ms();
    int64_t to = timeout_ms;
    for (DBusPendingCall *p = c->pend; p; p = p->next) {
        if (p->deadline) {
            int64_t rem = p->deadline - now;
            if (rem < 0) {
                rem = 0;
            }
            if (to < 0 || rem < to) {
                to = rem;
            }
        }
    }
    struct pollfd pf = { c->fd, (short)(POLLIN | (c->outh ? POLLOUT : 0)), 0 };
    c->io_busy = true;
    UNLOCK(c);
    int r = poll(&pf, 1, to > INT_MAX ? INT_MAX : (int)to);
    LOCK(c);
    c->io_busy = false;
    if (!c->connected) {
        if (c->fd >= 0) {
            close(c->fd);
            c->fd = -1;
        }
    } else {
        if (r > 0 && (pf.revents & POLLOUT) && !write_locked(c)) {
            disconnect_locked(c);
        }
        if (r > 0 && c->connected && (pf.revents & (POLLIN | POLLHUP | POLLERR))) {
            read_locked(c);
        }
        expire_locked(c);
    }
    pthread_cond_broadcast(&c->cond);
}

/* ------------------------------------------------------------------ send */

static bool send_locked(DBusConnection *c, DBusMessage *m, uint32_t *serial_out)
{
    if (!c->connected || (m->nfds && !c->unix_fd_ok)) {
        return false;
    }
    uint32_t serial = c->next_serial++;
    if (c->next_serial == 0) {
        c->next_serial = 1;
    }
    mb_msg *w = lmb_message_to_wire(m, serial);
    if (!w) {
        return false;
    }
    outitem *o = calloc(1, sizeof *o);
    if (o && m->nfds) {
        o->fds = malloc(sizeof(int) * (size_t)m->nfds);
        for (int i = 0; o->fds && i < m->nfds; i++) {
            int fd = fcntl(m->fds[i], F_DUPFD_CLOEXEC, 3);
            if (fd < 0) {
                break;
            }
            o->fds[o->nfds++] = fd;
        }
        if (!o->fds || o->nfds != m->nfds) {
            out_free(o);
            o = NULL;
        }
    }
    if (!o) {
        mb_msg_unref(w);
        return false;
    }
    o->wire = w;
    if (c->outt) {
        c->outt->next = o;
    } else {
        c->outh = o;
    }
    c->outt = o;
    if (serial_out) {
        *serial_out = serial;
    }
    if (c->wakeup) {
        c->wakeup(c->wakeup_data);
    }
    if (!write_locked(c)) {
        disconnect_locked(c);
        return false;
    }
    want_write_locked(c);
    return true;
}

dbus_bool_t dbus_connection_send(DBusConnection *c, DBusMessage *m, dbus_uint32_t *client_serial)
{
    LOCK(c);
    bool ok = send_locked(c, m, client_serial);
    UNLOCK(c);
    report_status(c);
    return ok ? TRUE : FALSE;
}

dbus_bool_t dbus_connection_send_with_reply(DBusConnection *c, DBusMessage *m,
                                            DBusPendingCall **pending_return, int timeout_ms)
{
    bool ok = false;
    LOCK(c);
    if (!c->connected) {
        *pending_return = NULL;
        UNLOCK(c);
        return TRUE;
    }
    uint32_t serial;
    if (send_locked(c, m, &serial)) {
        DBusPendingCall *p = pending_new(c, serial);
        if (p) {
            pending_register_locked(c, p, timeout_ms);
            *pending_return = p;
            ok = true;
        }
    }
    UNLOCK(c);
    report_status(c);
    return ok ? TRUE : FALSE;
}

DBusMessage *dbus_connection_send_with_reply_and_block(DBusConnection *c, DBusMessage *m,
                                                       int timeout_ms, DBusError *error)
{
    DBusMessage *reply = NULL;
    dbus_connection_ref(c);
    LOCK(c);
    uint32_t serial;
    DBusPendingCall *p = NULL;
    if (!c->connected) {
        lmb_set_error(error, DBUS_ERROR_DISCONNECTED, "Not connected to the bus");
    } else if (!send_locked(c, m, &serial) || !(p = pending_new(c, serial))) {
        lmb_set_error(error, DBUS_ERROR_FAILED, "Could not send the message");
    } else {
        p->blocking = true;
        pending_register_locked(c, p, timeout_ms);
        while (!p->completed) {
            iterate_locked(c, -1);
        }
        reply = dbus_pending_call_steal_reply(p);
        if (reply && reply->type == DBUS_MESSAGE_TYPE_ERROR) {
            dbus_set_error_from_message(error, reply);
            dbus_message_unref(reply);
            reply = NULL;
        }
        dbus_pending_call_unref(p);
    }
    UNLOCK(c);
    report_status(c);
    dbus_connection_unref(c);
    return reply;
}

void dbus_connection_flush(DBusConnection *c)
{
    LOCK(c);
    while (c->connected && c->outh) {
        if (!write_locked(c)) {
            disconnect_locked(c);
            break;
        }
        if (c->outh) {
            struct pollfd pf = { c->fd, POLLOUT, 0 };
            UNLOCK(c);
            poll(&pf, 1, 100);
            LOCK(c);
        }
    }
    UNLOCK(c);
    report_status(c);
}

dbus_bool_t dbus_connection_has_messages_to_send(DBusConnection *c)
{
    LOCK(c);
    bool r = c->outh != NULL;
    UNLOCK(c);
    return r;
}

/* ------------------------------------------------------------- iteration */

dbus_bool_t dbus_connection_read_write(DBusConnection *c, int timeout_ms)
{
    dbus_connection_ref(c);
    LOCK(c);
    iterate_locked(c, timeout_ms);
    bool connected = c->connected;
    UNLOCK(c);
    report_status(c);
    dbus_connection_unref(c);
    return connected ? TRUE : FALSE;
}

dbus_bool_t dbus_connection_read_write_dispatch(DBusConnection *c, int timeout_ms)
{
    dbus_connection_ref(c);
    LOCK(c);
    DBusDispatchStatus st = status_locked(c);
    UNLOCK(c);
    if (st == DBUS_DISPATCH_DATA_REMAINS) {
        dbus_connection_dispatch(c);
        LOCK(c);
        iterate_locked(c, 0);
    } else {
        LOCK(c);
        iterate_locked(c, timeout_ms);
    }
    bool progress = c->connected || status_locked(c) == DBUS_DISPATCH_DATA_REMAINS;
    UNLOCK(c);
    report_status(c);
    dbus_connection_unref(c);
    return progress ? TRUE : FALSE;
}

DBusMessage *dbus_connection_pop_message(DBusConnection *c)
{
    LOCK(c);
    DBusMessage *m = NULL;
    qnode *n = c->inh;
    if (n) {
        c->inh = n->next;
        if (!c->inh) {
            c->int_ = NULL;
        }
        m = n->m;
        free(n);
    }
    UNLOCK(c);
    report_status(c);
    return m;
}

DBusDispatchStatus dbus_connection_get_dispatch_status(DBusConnection *c)
{
    LOCK(c);
    DBusDispatchStatus st = status_locked(c);
    UNLOCK(c);
    return st;
}

void dbus_connection_set_dispatch_status_function(DBusConnection *c, DBusDispatchStatusFunction fn,
                                                  void *data, DBusFreeFunction free_data)
{
    LOCK(c);
    if (c->status_free) {
        c->status_free(c->status_data);
    }
    c->status_fn = fn;
    c->status_data = data;
    c->status_free = free_data;
    /* A new listener learns about data that is already waiting. */
    c->last_status = DBUS_DISPATCH_COMPLETE;
    UNLOCK(c);
    report_status(c);
}

dbus_bool_t dbus_connection_get_is_connected(DBusConnection *c)
{
    LOCK(c);
    bool r = c->connected;
    UNLOCK(c);
    return r;
}

dbus_bool_t dbus_connection_get_unix_fd(DBusConnection *c, int *fd)
{
    LOCK(c);
    bool ok = c->connected && c->fd >= 0;
    if (ok) {
        *fd = c->fd;
    }
    UNLOCK(c);
    return ok;
}

/* dbus-monitor turns the built-in answers to org.freedesktop.DBus.Peer off so a
 * monitor does not reply to the traffic it watches. */
void dbus_connection_set_builtin_filters_enabled(DBusConnection *c, dbus_bool_t enabled)
{
    LOCK(c);
    c->no_builtin_filters = !enabled;
    UNLOCK(c);
}

void dbus_connection_set_exit_on_disconnect(DBusConnection *c, dbus_bool_t v)
{
    LOCK(c);
    c->exit_on_disconnect = v != 0;
    UNLOCK(c);
}

void dbus_connection_close(DBusConnection *c)
{
    LOCK(c);
    disconnect_locked(c);
    UNLOCK(c);
    report_status(c);
}

/* -------------------------------------------------------- watch, timeout */

dbus_bool_t dbus_connection_set_watch_functions(DBusConnection *c, DBusAddWatchFunction add,
                                                DBusRemoveWatchFunction remove,
                                                DBusWatchToggledFunction toggled, void *data,
                                                DBusFreeFunction free_data)
{
    LOCK(c);
    if (c->watch && c->remove_watch) {
        c->remove_watch(c->watch, c->watch_data);
    }
    if (c->watch_free) {
        c->watch_free(c->watch_data);
    }
    c->add_watch = add;
    c->remove_watch = remove;
    c->toggle_watch = toggled;
    c->watch_data = data;
    c->watch_free = free_data;
    bool ok = true;
    if (c->watch && add) {
        ok = add(c->watch, data);
    }
    UNLOCK(c);
    return ok ? TRUE : FALSE;
}

dbus_bool_t dbus_connection_set_timeout_functions(DBusConnection *c, DBusAddTimeoutFunction add,
                                                  DBusRemoveTimeoutFunction remove,
                                                  DBusTimeoutToggledFunction toggled, void *data,
                                                  DBusFreeFunction free_data)
{
    LOCK(c);
    for (DBusPendingCall *p = c->pend; p; p = p->next) {
        if (p->timeout && c->remove_timeout) {
            c->remove_timeout(p->timeout, c->timeout_data);
        }
    }
    if (c->timeout_free) {
        c->timeout_free(c->timeout_data);
    }
    c->add_timeout = add;
    c->remove_timeout = remove;
    c->toggle_timeout = toggled;
    c->timeout_data = data;
    c->timeout_free = free_data;
    /* Calls already waiting get their timers from the new owner. */
    for (DBusPendingCall *p = c->pend; p; p = p->next) {
        if (!p->blocking && p->deadline && add && p->timeout) {
            add(p->timeout, data);
        }
    }
    UNLOCK(c);
    return TRUE;
}

int dbus_watch_get_unix_fd(DBusWatch *w)
{
    return w->conn->fd;
}

unsigned int dbus_watch_get_flags(DBusWatch *w)
{
    LOCK(w->conn);
    unsigned int f = DBUS_WATCH_READABLE | (w->conn->outh ? DBUS_WATCH_WRITABLE : 0);
    UNLOCK(w->conn);
    return f;
}

void *dbus_watch_get_data(DBusWatch *w)
{
    return w->data;
}

void dbus_watch_set_data(DBusWatch *w, void *data, DBusFreeFunction free_data)
{
    if (w->free_data) {
        w->free_data(w->data);
    }
    w->data = data;
    w->free_data = free_data;
}

dbus_bool_t dbus_watch_get_enabled(DBusWatch *w)
{
    (void)w;
    return TRUE;
}

dbus_bool_t dbus_watch_handle(DBusWatch *w, unsigned int flags)
{
    DBusConnection *c = dbus_connection_ref(w->conn);
    LOCK(c);
    if (c->connected && (flags & DBUS_WATCH_WRITABLE) && !write_locked(c)) {
        disconnect_locked(c);
    }
    if (c->connected && (flags & (DBUS_WATCH_READABLE | DBUS_WATCH_ERROR | DBUS_WATCH_HANGUP))) {
        read_locked(c);
    }
    UNLOCK(c);
    report_status(c);
    dbus_connection_unref(c);
    return TRUE;
}

int dbus_timeout_get_interval(DBusTimeout *t)
{
    return t->interval;
}

void *dbus_timeout_get_data(DBusTimeout *t)
{
    return t->data;
}

void dbus_timeout_set_data(DBusTimeout *t, void *data, DBusFreeFunction free_data)
{
    if (t->free_data) {
        t->free_data(t->data);
    }
    t->data = data;
    t->free_data = free_data;
}

dbus_bool_t dbus_timeout_get_enabled(DBusTimeout *t)
{
    (void)t;
    return TRUE;
}

dbus_bool_t dbus_timeout_handle(DBusTimeout *t)
{
    DBusPendingCall *p = t->pending;
    DBusConnection *c = dbus_connection_ref(p->conn);
    LOCK(c);
    if (!p->completed && p->in_list) {
        fail_locked(c, p, DBUS_ERROR_NO_REPLY,
                    "Did not receive a reply. Possible causes include: the remote application "
                    "did not send a reply, the message bus security policy blocked the reply, "
                    "the reply timeout expired, or the network connection was broken.");
    }
    UNLOCK(c);
    report_status(c);
    dbus_connection_unref(c);
    return TRUE;
}

/* --------------------------------------------------- filters, object paths */

dbus_bool_t dbus_connection_add_filter(DBusConnection *c, DBusHandleMessageFunction fn,
                                       void *user_data, DBusFreeFunction free_data)
{
    filter *f = calloc(1, sizeof *f);
    if (!f) {
        return FALSE;
    }
    f->fn = fn;
    f->data = user_data;
    f->free_data = free_data;
    LOCK(c);
    filter **pp = &c->filters;
    while (*pp) {
        pp = &(*pp)->next;
    }
    *pp = f;
    UNLOCK(c);
    return TRUE;
}

void dbus_connection_remove_filter(DBusConnection *c, DBusHandleMessageFunction fn, void *user_data)
{
    filter *gone = NULL;
    LOCK(c);
    for (filter **pp = &c->filters; *pp; pp = &(*pp)->next) {
        if ((*pp)->fn == fn && (*pp)->data == user_data) {
            gone = *pp;
            *pp = gone->next;
            break;
        }
    }
    UNLOCK(c);
    if (gone) {
        if (gone->free_data) {
            gone->free_data(gone->data);
        }
        free(gone);
    }
}

static bool register_path(DBusConnection *c, const char *path, const DBusObjectPathVTable *vt,
                          void *data, bool fallback, DBusError *error)
{
    if (!path || !vt || !mb_valid_object_path(path)) {
        return lmb_set_error(error, DBUS_ERROR_INVALID_ARGS, "Invalid object path");
    }
    LOCK(c);
    for (objpath *o = c->paths; o; o = o->next) {
        if (strcmp(o->path, path) == 0) {
            UNLOCK(c);
            return lmb_set_error(error, DBUS_ERROR_ADDRESS_IN_USE, "A handler is already registered for %s", path);
        }
    }
    objpath *o = calloc(1, sizeof *o);
    if (!o || !(o->path = strdup(path))) {
        free(o);
        UNLOCK(c);
        return lmb_set_error(error, DBUS_ERROR_NO_MEMORY, "Out of memory");
    }
    o->vt = *vt;
    o->data = data;
    o->fallback = fallback;
    o->next = c->paths;
    c->paths = o;
    UNLOCK(c);
    return true;
}

dbus_bool_t dbus_connection_register_object_path(DBusConnection *c, const char *path,
                                                 const DBusObjectPathVTable *vt, void *user_data)
{
    return register_path(c, path, vt, user_data, false, NULL);
}

dbus_bool_t dbus_connection_try_register_object_path(DBusConnection *c, const char *path,
                                                     const DBusObjectPathVTable *vt,
                                                     void *user_data, DBusError *error)
{
    return register_path(c, path, vt, user_data, false, error);
}

dbus_bool_t dbus_connection_register_fallback(DBusConnection *c, const char *path,
                                              const DBusObjectPathVTable *vt, void *user_data)
{
    return register_path(c, path, vt, user_data, true, NULL);
}

dbus_bool_t dbus_connection_unregister_object_path(DBusConnection *c, const char *path)
{
    objpath *gone = NULL;
    LOCK(c);
    for (objpath **pp = &c->paths; *pp; pp = &(*pp)->next) {
        if (strcmp((*pp)->path, path) == 0) {
            gone = *pp;
            *pp = gone->next;
            break;
        }
    }
    UNLOCK(c);
    if (!gone) {
        return FALSE;
    }
    if (gone->vt.unregister_function) {
        gone->vt.unregister_function(c, gone->data);
    }
    free(gone->path);
    free(gone);
    return TRUE;
}

/* Programs that register several interfaces on one path (bluetoothd) keep
 * their own table behind the path's user data and look it up again here. */
dbus_bool_t dbus_connection_get_object_path_data(DBusConnection *c, const char *path, void **data_p)
{
    if (!c || !path || !data_p) {
        return FALSE;
    }
    *data_p = NULL;
    LOCK(c);
    for (objpath *o = c->paths; o; o = o->next) {
        if (strcmp(o->path, path) == 0) {
            *data_p = o->data;
            break;
        }
    }
    UNLOCK(c);
    /* TRUE with NULL data for a path nobody registered, as libdbus does:
     * callers test the data, not the result. */
    return TRUE;
}

/* The names of the paths registered directly below parent_path, for
 * introspection. */
dbus_bool_t dbus_connection_list_registered(DBusConnection *c, const char *parent_path,
                                            char ***child_entries)
{
    size_t plen, n = 0, cap = 8;
    char **out;

    if (!c || !parent_path || !child_entries) {
        return FALSE;
    }
    plen = strlen(parent_path);
    if (plen == 1 && parent_path[0] == '/') {
        plen = 0;
    }
    out = calloc(cap + 1, sizeof *out);
    if (!out) {
        return FALSE;
    }
    LOCK(c);
    for (objpath *o = c->paths; o; o = o->next) {
        const char *rest, *slash;
        char *name;
        size_t len;

        if (strncmp(o->path, parent_path, plen) != 0 || o->path[plen] != '/') {
            continue;
        }
        rest = o->path + plen + 1;
        slash = strchr(rest, '/');
        len = slash ? (size_t)(slash - rest) : strlen(rest);
        if (len == 0) {
            continue;
        }
        name = strndup(rest, len);
        if (!name) {
            continue;
        }
        for (size_t k = 0; k < n; k++) {
            if (strcmp(out[k], name) == 0) {
                free(name);
                name = NULL;
                break;
            }
        }
        if (!name) {
            continue;
        }
        if (n == cap) {
            char **bigger = realloc(out, (cap * 2 + 1) * sizeof *out);
            if (!bigger) {
                free(name);
                continue;
            }
            out = bigger;
            cap *= 2;
        }
        out[n++] = name;
    }
    UNLOCK(c);
    out[n] = NULL;
    *child_entries = out;
    return TRUE;
}

/* The handler for this exact path, else the closest fallback above it. */
static bool find_path_handler(DBusConnection *c, const char *path, DBusObjectPathVTable *vt, void **data)
{
    char *p = strdup(path);
    bool found = false, exact = true;
    while (p) {
        LOCK(c);
        for (objpath *o = c->paths; o; o = o->next) {
            if (strcmp(o->path, p) == 0 && (exact || o->fallback)) {
                *vt = o->vt;
                *data = o->data;
                found = true;
                break;
            }
        }
        UNLOCK(c);
        if (found || strcmp(p, "/") == 0) {
            break;
        }
        char *slash = strrchr(p, '/');
        if (slash == p) {
            p[1] = 0;
        } else {
            *slash = 0;
        }
        exact = false;
    }
    free(p);
    return found;
}

/* -------------------------------------------------------------- dispatch */

static void reply_and_unref(DBusConnection *c, DBusMessage *r)
{
    if (r) {
        dbus_connection_send(c, r, NULL);
        dbus_message_unref(r);
    }
}

static DBusHandlerResult handle_peer(DBusConnection *c, DBusMessage *m)
{
    if (strcmp(m->member, "Ping") == 0 && m->siglen == 0) {
        if (!(m->flags & MB_FLAG_NO_REPLY)) {
            reply_and_unref(c, dbus_message_new_method_return(m));
        }
        return DBUS_HANDLER_RESULT_HANDLED;
    }
    if (strcmp(m->member, "GetMachineId") == 0 && m->siglen == 0) {
        if (!(m->flags & MB_FLAG_NO_REPLY)) {
            char *id = dbus_get_local_machine_id();
            DBusMessage *r = id ? dbus_message_new_method_return(m)
                                : dbus_message_new_error(m, DBUS_ERROR_FAILED, "Machine ID is not available");
            if (id && r) {
                dbus_message_append_args(r, DBUS_TYPE_STRING, &id, DBUS_TYPE_INVALID);
            }
            free(id);
            reply_and_unref(c, r);
        }
        return DBUS_HANDLER_RESULT_HANDLED;
    }
    return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
}

static void dispatch_message(DBusConnection *c, DBusMessage *m)
{
    if (m->type == DBUS_MESSAGE_TYPE_SIGNAL && m->path && m->interface
        && strcmp(m->path, DBUS_PATH_LOCAL) == 0 && strcmp(m->interface, DBUS_INTERFACE_LOCAL) == 0
        && m->member && strcmp(m->member, "Disconnected") == 0 && c->exit_on_disconnect) {
        _exit(1);
    }

    /* A copy, so a filter may add or remove filters while running. */
    LOCK(c);
    int nf = 0;
    for (filter *f = c->filters; f; f = f->next) {
        nf++;
    }
    filter *list = nf ? malloc(sizeof *list * (size_t)nf) : NULL;
    nf = 0;
    for (filter *f = c->filters; list && f; f = f->next) {
        list[nf++] = *f;
    }
    UNLOCK(c);
    DBusHandlerResult res = DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
    for (int i = 0; i < nf && res == DBUS_HANDLER_RESULT_NOT_YET_HANDLED; i++) {
        res = list[i].fn(c, m, list[i].data);
    }
    free(list);
    if (res != DBUS_HANDLER_RESULT_NOT_YET_HANDLED || m->type != DBUS_MESSAGE_TYPE_METHOD_CALL) {
        if (res == DBUS_HANDLER_RESULT_NOT_YET_HANDLED && m->path) {
            /* Signals reach the registered handlers too. */
            DBusObjectPathVTable vt;
            void *data;
            if (m->type == DBUS_MESSAGE_TYPE_SIGNAL && find_path_handler(c, m->path, &vt, &data)
                && vt.message_function) {
                vt.message_function(c, m, data);
            }
        }
        return;
    }

    if (!c->no_builtin_filters && m->interface && strcmp(m->interface, DBUS_INTERFACE_PEER) == 0) {
        if (handle_peer(c, m) == DBUS_HANDLER_RESULT_HANDLED) {
            return;
        }
    }
    DBusObjectPathVTable vt;
    void *data;
    if (m->path && find_path_handler(c, m->path, &vt, &data) && vt.message_function) {
        if (vt.message_function(c, m, data) != DBUS_HANDLER_RESULT_NOT_YET_HANDLED) {
            return;
        }
    }
    if (!(m->flags & MB_FLAG_NO_REPLY)) {
        char text[512];
        snprintf(text, sizeof text, "Method \"%s\" with signature \"%s\" on interface \"%s\" doesn't exist\n",
                 m->member ? m->member : "", m->sig, m->interface ? m->interface : "");
        reply_and_unref(c, dbus_message_new_error(m, DBUS_ERROR_UNKNOWN_METHOD, text));
    }
}

DBusDispatchStatus dbus_connection_dispatch(DBusConnection *c)
{
    dbus_connection_ref(c);
    LOCK(c);
    if (c->dispatching) {
        DBusDispatchStatus st = status_locked(c);
        UNLOCK(c);
        dbus_connection_unref(c);
        return st;
    }
    c->dispatching = true;
    DBusPendingCall *p = c->nqh;
    if (p) {
        c->nqh = p->nnext;
        if (!c->nqh) {
            c->nqt = NULL;
        }
        p->in_nq = false;
        DBusPendingCallNotifyFunction fn = p->cancelled ? NULL : p->notify;
        void *data = p->notify_data;
        UNLOCK(c);
        if (fn) {
            fn(p, data);
        }
        dbus_pending_call_unref(p);
        LOCK(c);
    } else if (c->inh) {
        qnode *n = c->inh;
        c->inh = n->next;
        if (!c->inh) {
            c->int_ = NULL;
        }
        DBusMessage *m = n->m;
        free(n);
        UNLOCK(c);
        dispatch_message(c, m);
        dbus_message_unref(m);
        LOCK(c);
    }
    c->dispatching = false;
    DBusDispatchStatus st = status_locked(c);
    UNLOCK(c);
    report_status(c);
    dbus_connection_unref(c);
    return st;
}

/* ------------------------------------------------------------ extra calls */

DBusConnection *dbus_connection_open_private(const char *address, DBusError *error)
{
    return lmb_connection_open(address, error);
}

/* libdbus shares these per address; one connection per call is simpler and
 * only differs for a caller that opens the same address twice. */
DBusConnection *dbus_connection_open(const char *address, DBusError *error)
{
    return lmb_connection_open(address, error);
}

dbus_bool_t dbus_connection_try_register_fallback(DBusConnection *c, const char *path,
                                                  const DBusObjectPathVTable *vt, void *user_data,
                                                  DBusError *error)
{
    return register_path(c, path, vt, user_data, true, error);
}

dbus_bool_t dbus_connection_get_socket(DBusConnection *c, int *fd)
{
    return dbus_connection_get_unix_fd(c, fd);
}

int dbus_watch_get_socket(DBusWatch *w)
{
    return dbus_watch_get_unix_fd(w);
}

dbus_bool_t dbus_connection_can_send_type(DBusConnection *c, int type)
{
    return type != DBUS_TYPE_UNIX_FD || c->unix_fd_ok;
}

void dbus_connection_set_wakeup_main_function(DBusConnection *c, DBusWakeupMainFunction fn,
                                              void *data, DBusFreeFunction free_data)
{
    LOCK(c);
    if (c->wakeup_free) {
        c->wakeup_free(c->wakeup_data);
    }
    c->wakeup = fn;
    c->wakeup_data = data;
    c->wakeup_free = free_data;
    UNLOCK(c);
}

/* Slot numbers are shared by all connections; a slot is freed with its last user. */
#define MAX_SLOTS 64
static pthread_mutex_t slot_mu = PTHREAD_MUTEX_INITIALIZER;
static int slot_users[MAX_SLOTS];

dbus_bool_t dbus_connection_allocate_data_slot(dbus_int32_t *slot_p)
{
    bool ok = false;
    pthread_mutex_lock(&slot_mu);
    if (*slot_p >= 0 && *slot_p < MAX_SLOTS && slot_users[*slot_p] > 0) {
        slot_users[*slot_p]++;
        ok = true;
    } else {
        for (int i = 0; i < MAX_SLOTS; i++) {
            if (slot_users[i] == 0) {
                slot_users[i] = 1;
                *slot_p = i;
                ok = true;
                break;
            }
        }
    }
    pthread_mutex_unlock(&slot_mu);
    return ok;
}

void dbus_connection_free_data_slot(dbus_int32_t *slot_p)
{
    pthread_mutex_lock(&slot_mu);
    if (*slot_p >= 0 && *slot_p < MAX_SLOTS && slot_users[*slot_p] > 0 && --slot_users[*slot_p] == 0) {
        *slot_p = -1;
    }
    pthread_mutex_unlock(&slot_mu);
}

dbus_bool_t dbus_connection_set_data(DBusConnection *c, dbus_int32_t slot, void *data,
                                     DBusFreeFunction free_data)
{
    if (slot < 0 || slot >= MAX_SLOTS) {
        return FALSE;
    }
    LOCK(c);
    bool ok = true;
    if (slot >= c->nslots) {
        struct slot *n = realloc(c->slots, sizeof *n * (size_t)(slot + 1));
        ok = n != NULL;
        if (ok) {
            memset(n + c->nslots, 0, sizeof *n * (size_t)(slot + 1 - c->nslots));
            c->slots = n;
            c->nslots = slot + 1;
        }
    }
    if (ok) {
        struct slot old = c->slots[slot];
        c->slots[slot].data = data;
        c->slots[slot].free_data = free_data;
        if (old.free_data) {
            old.free_data(old.data);
        }
    }
    UNLOCK(c);
    return ok ? TRUE : FALSE;
}

void *dbus_connection_get_data(DBusConnection *c, dbus_int32_t slot)
{
    LOCK(c);
    void *d = slot >= 0 && slot < c->nslots ? c->slots[slot].data : NULL;
    UNLOCK(c);
    return d;
}
