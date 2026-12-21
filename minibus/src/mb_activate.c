/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Service activation: *.service files, starting a service on demand and
 * holding the calls that wait for it. */

#include "mb_int.h"

#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <limits.h>
#include <pwd.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define E_LIMITS "org.freedesktop.DBus.Error.LimitsExceeded"
#define E_CHILD_EXITED "org.freedesktop.DBus.Error.Spawn.ChildExited"
#define E_EXEC_FAILED "org.freedesktop.DBus.Error.Spawn.ExecFailed"
#define E_TIMED_OUT "org.freedesktop.DBus.Error.TimedOut"

/* ------------------------------------------------------------ service files */

static char *strip(char *s)
{
    while (isspace((unsigned char)*s)) {
        s++;
    }
    char *e = s + strlen(s);
    while (e > s && isspace((unsigned char)e[-1])) {
        e--;
    }
    *e = 0;
    return s;
}

static void set_err(char *err, size_t len, const char *fmt, const char *a, const char *b)
{
    snprintf(err, len, fmt, a, b);
}

/* Takes ownership of the three strings. */
static bool table_add(mb_bus *b, char *name, char *exec, char *user)
{
    for (int i = 0; i < b->nservices; i++) {
        if (strcmp(b->services[i].name, name) == 0) {
            free(name);
            free(exec);
            free(user);
            return true;
        }
    }
    mb_service *p = realloc(b->services, sizeof *p * (size_t)(b->nservices + 1));
    if (!p) {
        free(name);
        free(exec);
        free(user);
        return false;
    }
    b->services = p;
    b->services[b->nservices].name = name;
    b->services[b->nservices].exec = exec;
    b->services[b->nservices].user = user;
    b->nservices++;
    return true;
}

static bool load_file(mb_bus *b, const char *path, char *err, size_t errlen)
{
    FILE *f = fopen(path, "r");
    if (!f) {
        set_err(err, errlen, "cannot read %s: %s", path, strerror(errno));
        return false;
    }
    char *line = NULL, *name = NULL, *exec = NULL, *user = NULL;
    size_t cap = 0;
    bool in_section = false, ok = true;
    while (getline(&line, &cap, f) >= 0) {
        char *s = strip(line);
        if (!*s || *s == '#' || *s == ';') {
            continue;
        }
        if (*s == '[') {
            in_section = strcmp(s, "[D-BUS Service]") == 0;
            continue;
        }
        char *eq = strchr(s, '=');
        if (!in_section || !eq) {
            continue;
        }
        *eq = 0;
        const char *key = strip(s);
        char **slot = NULL;
        if (strcmp(key, "Name") == 0) {
            slot = &name;
        } else if (strcmp(key, "Exec") == 0) {
            slot = &exec;
        } else if (strcmp(key, "User") == 0) {
            slot = &user;
        }
        if (!slot) {
            continue;
        }
        char *dup = strdup(strip(eq + 1));
        if (!dup) {
            ok = false;
            break;
        }
        free(*slot);
        *slot = dup;
    }
    if (ferror(f) || !ok) {
        set_err(err, errlen, "cannot read %s: %s", path, ok ? strerror(errno) : "out of memory");
        ok = false;
    }
    fclose(f);
    free(line);
    if (ok && name && exec && *name && *exec && mb_valid_well_known_name(name)) {
        if (user && !*user) {
            free(user);
            user = NULL;
        }
        if (!table_add(b, name, exec, user)) {
            set_err(err, errlen, "cannot read %s: %s", path, "out of memory");
            return false;
        }
        return true;
    }
    if (ok) {
        mb_log(1, "%s has no usable Name and Exec, skipped", path);
    }
    free(name);
    free(exec);
    free(user);
    return ok;
}

static int service_filter(const struct dirent *e)
{
    size_t n = strlen(e->d_name);
    return n > 8 && strcmp(e->d_name + n - 8, ".service") == 0;
}

static bool load_dir(mb_bus *b, const char *dir, char *err, size_t errlen)
{
    struct dirent **list = NULL;
    int n = scandir(dir, &list, service_filter, alphasort);
    if (n < 0) {
        if (errno == ENOENT) {
            mb_log(1, "service directory %s does not exist", dir);
            return true;
        }
        set_err(err, errlen, "cannot read service directory %s: %s", dir, strerror(errno));
        return false;
    }
    bool ok = true;
    for (int i = 0; i < n; i++) {
        char path[PATH_MAX];
        struct stat st;
        if (ok) {
            if (snprintf(path, sizeof path, "%s/%s", dir, list[i]->d_name) >= (int)sizeof path) {
                set_err(err, errlen, "service file path too long in %s%s", dir, "");
                ok = false;
            } else if (stat(path, &st) == 0 && S_ISREG(st.st_mode)) {
                ok = load_file(b, path, err, errlen);
            }
        }
        free(list[i]);
    }
    free(list);
    return ok;
}

bool mb_act_configure(mb_bus *b, const char *const *dirs, int ndirs, const char *address,
                      char *err, size_t errlen)
{
    b->starter_type = b->system ? "system" : "session";
    /* only the first of several listening addresses is handed to services */
    size_t alen = strcspn(address, ";");
    b->starter_address = strndup(address, alen);
    if (!b->starter_address) {
        set_err(err, errlen, "%s%s", "out of memory", "");
        return false;
    }
    for (int i = 0; i < ndirs; i++) {
        if (!load_dir(b, dirs[i], err, errlen)) {
            return false;
        }
    }
    return true;
}

const mb_service *mb_act_find(mb_bus *b, const char *name)
{
    for (int i = 0; i < b->nservices; i++) {
        if (strcmp(b->services[i].name, name) == 0) {
            return &b->services[i];
        }
    }
    return NULL;
}

/* ------------------------------------------------------------------ starting */

/* Words separated by whitespace; a double quoted word may hold blanks, and
 * inside quotes a backslash escapes a quote or a backslash. No shell is involved. */
static char **split_exec(const char *s)
{
    size_t cap = 8, n = 0;
    char **argv = calloc(cap, sizeof *argv);
    if (!argv) {
        return NULL;
    }
    char *word = malloc(strlen(s) + 1);
    if (!word) {
        free(argv);
        return NULL;
    }
    bool ok = true;
    while (ok) {
        while (isspace((unsigned char)*s)) {
            s++;
        }
        if (!*s) {
            break;
        }
        size_t len = 0;
        while (*s && !isspace((unsigned char)*s)) {
            if (*s != '"') {
                word[len++] = *s++;
                continue;
            }
            s++;
            while (*s && *s != '"') {
                if (*s == '\\' && (s[1] == '"' || s[1] == '\\')) {
                    s++;
                }
                word[len++] = *s++;
            }
            if (!*s) {
                ok = false;
                break;
            }
            s++;
        }
        word[len] = 0;
        if (ok && n + 2 > cap) {
            char **p = realloc(argv, sizeof *argv * cap * 2);
            if (!p) {
                ok = false;
            } else {
                argv = p;
                cap *= 2;
            }
        }
        if (ok) {
            argv[n] = strdup(word);
            ok = argv[n] != NULL;
            if (ok) {
                n++;
                argv[n] = NULL;
            }
        }
    }
    free(word);
    if (!ok || n == 0) {
        for (size_t i = 0; i < n; i++) {
            free(argv[i]);
        }
        free(argv);
        return NULL;
    }
    return argv;
}

static void free_argv(char **argv)
{
    for (size_t i = 0; argv[i]; i++) {
        free(argv[i]);
    }
    free(argv);
}

/* Everything above descriptor 3 goes: a service must not hold the bus's
 * listening sockets or its clients' connections. */
static int close_from_4(void)
{
#if defined(__FreeBSD__) || defined(__OpenBSD__) || defined(__NetBSD__) || defined(__DragonFly__)
    closefrom(4);
    return 0;
#else
    DIR *d = opendir("/proc/self/fd");
    if (!d) {
        return errno;
    }
    int dfd = dirfd(d);
    struct dirent *e;
    while ((e = readdir(d)) != NULL) {
        char *end;
        long fd = strtol(e->d_name, &end, 10);
        if (*end || end == e->d_name || fd < 4 || fd == dfd) {
            continue;
        }
        close((int)fd);
    }
    closedir(d);
    return 0;
#endif
}

/* In the child, before exec. Returns an errno value, 0 when ready. */
static int child_prepare(const mb_bus *b, const mb_service *svc)
{
    for (int s = 1; s < NSIG; s++) {
        if (s != SIGKILL && s != SIGSTOP) {
            signal(s, SIG_DFL);
        }
    }
    sigset_t none;
    sigemptyset(&none);
    sigprocmask(SIG_SETMASK, &none, NULL);

    if (setenv("DBUS_STARTER_BUS_TYPE", b->starter_type, 1) != 0 ||
        setenv("DBUS_STARTER_ADDRESS", b->starter_address, 1) != 0) {
        return errno;
    }

    if (svc->user) {
        struct passwd *pw = getpwnam(svc->user);
        if (!pw) {
            return ENOENT;
        }
        if (pw->pw_uid != geteuid()) {
            if (geteuid() != 0) {
                return EPERM;
            }
            if (initgroups(svc->user, pw->pw_gid) != 0 || setgid(pw->pw_gid) != 0 ||
                setuid(pw->pw_uid) != 0) {
                return errno ? errno : EPERM;
            }
        }
    }

    int dn = open("/dev/null", O_RDWR);
    if (dn < 0) {
        return errno;
    }
    for (int fd = 0; fd < 3; fd++) {
        if (dn != fd && dup2(dn, fd) < 0) {
            return errno;
        }
    }
    if (dn > 2) {
        close(dn);
    }
    return close_from_4();
}

/* Fork and exec. 0 on success; otherwise the errno of the failed step. A child that
 * could not exec is reaped here, so a failure never leaves a zombie. */
static int spawn(const mb_bus *b, const mb_service *svc, pid_t *pid_out)
{
    char **argv = split_exec(svc->exec);
    if (!argv) {
        return EINVAL;
    }
    int pp[2];
    if (pipe(pp) != 0) {
        int e = errno;
        free_argv(argv);
        return e;
    }
    /* above the stdio descriptors, which the child reopens */
    for (int i = 0; i < 2; i++) {
        int moved = fcntl(pp[i], F_DUPFD_CLOEXEC, 4);
        close(pp[i]);
        pp[i] = moved;
    }
    if (pp[0] < 0 || pp[1] < 0) {
        int e = errno;
        close(pp[0] >= 0 ? pp[0] : pp[1]);
        free_argv(argv);
        return e;
    }
    pid_t pid = fork();
    if (pid < 0) {
        int e = errno;
        close(pp[0]);
        close(pp[1]);
        free_argv(argv);
        return e;
    }
    if (pid == 0) {
        /* the report pipe moves to a known descriptor so everything else can be closed in one go */
        int e = 0, report = pp[1];
        if (dup2(pp[1], 3) < 0 || fcntl(3, F_SETFD, FD_CLOEXEC) != 0) {
            e = errno;
        } else {
            report = 3;
            e = child_prepare(b, svc);
        }
        if (e == 0) {
            execvp(argv[0], argv);
            e = errno;
        }
        if (write(report, &e, sizeof e) < 0) { }
        _exit(127);
    }
    close(pp[1]);
    free_argv(argv);
    /* the pipe closes on a successful exec, so waiting here lasts as long as the exec takes */
    int e = 0;
    ssize_t r;
    do {
        r = read(pp[0], &e, sizeof e);
    } while (r < 0 && errno == EINTR);
    close(pp[0]);
    if (r == 0) {
        *pid_out = pid;
        return 0;
    }
    if (r != (ssize_t)sizeof e) {
        e = r < 0 ? errno : EIO;
        kill(pid, SIGKILL);
    }
    while (waitpid(pid, NULL, 0) < 0 && errno == EINTR) { }
    return e;
}

/* ------------------------------------------------------------------- states */

static mb_act_start *start_find(mb_bus *b, const mb_service *svc)
{
    for (mb_act_start *s = b->starts; s; s = s->next) {
        if (s->svc == svc) {
            return s;
        }
    }
    return NULL;
}

static void start_unlink(mb_bus *b, mb_act_start *s)
{
    mb_act_start **pp = &b->starts;
    while (*pp && *pp != s) {
        pp = &(*pp)->next;
    }
    if (*pp) {
        *pp = s->next;
        b->nstarts--;
    }
}

static void start_free(mb_act_start *s)
{
    mb_act_waiter *w = s->head;
    while (w) {
        mb_act_waiter *next = w->next;
        mb_msg_unref(w->msg);
        free(w);
        w = next;
    }
    free(s);
}

/* Every call that waited gets the error, except those that expect no answer. */
static void start_fail(mb_bus *b, mb_act_start *s, const char *errname, const char *text)
{
    start_unlink(b, s);
    for (mb_act_waiter *w = s->head; w; w = w->next) {
        if (!(w->msg->flags & MB_FLAG_NO_REPLY)) {
            mb_bus_send_error(b, w->msg, errname, "%s", text);
        }
    }
    start_free(s);
}

static bool waiter_add(mb_act_start *s, mb_msg *m, uint64_t from_id, bool start_call)
{
    mb_act_waiter *w = calloc(1, sizeof *w);
    if (!w) {
        return false;
    }
    w->msg = mb_msg_ref(m);
    w->from_id = from_id;
    w->start_call = start_call;
    if (s->tail) {
        s->tail->next = w;
    } else {
        s->head = w;
    }
    s->tail = w;
    s->nwaiters++;
    s->nbytes += m->len;
    return true;
}

/* Hold m for the service, starting it unless it is already starting. */
static void hold(mb_bus *b, const mb_service *svc, mb_msg *m, mb_conn *from, bool start_call)
{
    mb_act_start *s = start_find(b, svc);
    size_t held = s ? s->nbytes : 0;
    int count = s ? s->nwaiters : 0;
    if (count >= MB_ACT_MAX_MSGS || held + m->len > MB_ACT_MAX_BYTES) {
        mb_bus_send_error(b, m, E_LIMITS, "Too many messages are waiting for %s to start", svc->name);
        return;
    }
    bool fresh = s == NULL;
    if (fresh) {
        if (b->nstarts >= MB_ACT_MAX_STARTS) {
            mb_bus_send_error(b, m, E_LIMITS, "Too many services are starting at once%s", "");
            return;
        }
        s = calloc(1, sizeof *s);
        if (!s) {
            mb_bus_send_error(b, m, E_LIMITS, "Out of memory%s", "");
            return;
        }
        s->svc = svc;
        s->deadline_ms = mb_now_ms() + MB_ACT_TIMEOUT_MS;
        s->next = b->starts;
        b->starts = s;
        b->nstarts++;
    }
    if (!waiter_add(s, m, from->id, start_call)) {
        if (fresh) {
            start_unlink(b, s);
            free(s);
        }
        mb_bus_send_error(b, m, E_LIMITS, "Out of memory%s", "");
        return;
    }
    if (!fresh) {
        return;
    }
    int e = spawn(b, svc, &s->pid);
    if (e != 0) {
        mb_log(0, "cannot start %s (%s): %s", svc->name, svc->exec, strerror(e));
        char text[300];
        snprintf(text, sizeof text, "Failed to execute the service of %s: %s", svc->name, strerror(e));
        start_fail(b, s, E_EXEC_FAILED, text);
    }
}

void mb_act_queue_call(mb_bus *b, const mb_service *svc, mb_msg *m, mb_conn *from)
{
    hold(b, svc, m, from, false);
}

void mb_act_start_call(mb_bus *b, const mb_service *svc, mb_msg *m, mb_conn *from)
{
    hold(b, svc, m, from, true);
}

/* The name has an owner: answer the starters, deliver the held calls in order. */
void mb_act_name_acquired(mb_bus *b, const char *name)
{
    const mb_service *svc = mb_act_find(b, name);
    mb_act_start *s = svc ? start_find(b, svc) : NULL;
    if (!s) {
        return;
    }
    start_unlink(b, s);
    for (mb_act_waiter *w = s->head; w; w = w->next) {
        if (w->start_call) {
            mb_driver_reply_u32(b, w->msg, 1);
            continue;
        }
        mb_conn *from = mb_bus_conn_by_id(b, w->from_id);
        if (from && from->state == MBC_ACTIVE) {
            mb_bus_route_again(b, w->msg, from);
        }
    }
    start_free(s);
}

void mb_act_conn_closed(mb_bus *b, mb_conn *c)
{
    for (mb_act_start *s = b->starts; s; s = s->next) {
        mb_act_waiter **pp = &s->head;
        s->tail = NULL;
        while (*pp) {
            mb_act_waiter *w = *pp;
            if (w->from_id == c->id) {
                *pp = w->next;
                s->nwaiters--;
                s->nbytes -= w->msg->len;
                mb_msg_unref(w->msg);
                free(w);
                continue;
            }
            s->tail = w;
            pp = &w->next;
        }
    }
}

void mb_act_reap(mb_bus *b)
{
    for (;;) {
        int st;
        pid_t pid = waitpid(-1, &st, WNOHANG);
        if (pid < 0 && errno == EINTR) {
            continue;
        }
        if (pid <= 0) {
            return;
        }
        mb_act_start *s = b->starts;
        while (s && s->pid != pid) {
            s = s->next;
        }
        if (!s) {
            continue;
        }
        s->pid = 0;
        /* a daemon that forked and exited 0 may still claim the name; the timeout decides */
        if (WIFEXITED(st) && WEXITSTATUS(st) == 0) {
            continue;
        }
        char what[64];
        if (WIFEXITED(st)) {
            snprintf(what, sizeof what, "exited with status %d", WEXITSTATUS(st));
        } else {
            snprintf(what, sizeof what, "was killed by signal %d", WTERMSIG(st));
        }
        mb_log(0, "the service of %s %s before it got its name", s->svc->name, what);
        char text[300];
        snprintf(text, sizeof text, "The service of %s %s", s->svc->name, what);
        start_fail(b, s, E_CHILD_EXITED, text);
    }
}

int64_t mb_act_next_deadline(const mb_bus *b)
{
    int64_t next = 0;
    for (const mb_act_start *s = b->starts; s; s = s->next) {
        if (!next || s->deadline_ms < next) {
            next = s->deadline_ms;
        }
    }
    return next;
}

void mb_act_expire(mb_bus *b, int64_t now)
{
    mb_act_start *s = b->starts;
    while (s) {
        if (s->deadline_ms <= now) {
            mb_log(0, "the service of %s did not get its name in time", s->svc->name);
            char text[300];
            snprintf(text, sizeof text, "Activation of %s timed out", s->svc->name);
            start_fail(b, s, E_TIMED_OUT, text);
            s = b->starts;
        } else {
            s = s->next;
        }
    }
}

void mb_act_free(mb_bus *b)
{
    while (b->starts) {
        mb_act_start *s = b->starts;
        b->starts = s->next;
        start_free(s);
    }
    for (int i = 0; i < b->nservices; i++) {
        free(b->services[i].name);
        free(b->services[i].exec);
        free(b->services[i].user);
    }
    free(b->services);
    free(b->starter_address);
    b->services = NULL;
    b->nservices = 0;
    b->starter_address = NULL;
}
