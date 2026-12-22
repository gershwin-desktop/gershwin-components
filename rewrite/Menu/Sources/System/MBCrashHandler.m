/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBCrashHandler.h"
#include <execinfo.h>
#include <pthread.h>
#include <fcntl.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#ifdef __linux__
#include <sys/prctl.h>
#endif

static int gLog = STDERR_FILENO;
static volatile sig_atomic_t gCrashing;

size_t MBCrashFormatNumber(char *buffer, unsigned long value)
{
    char reversed[21];
    size_t length = 0;
    do {
        reversed[length++] = (char)('0' + value % 10);
        value /= 10;
    } while (value > 0);
    for (size_t i = 0; i < length; i++) {
        buffer[i] = reversed[length - 1 - i];
    }
    buffer[length] = '\0';
    return length;
}

static void MBWrite(const char *text)
{
    size_t length = strlen(text);
    while (length > 0) {
        ssize_t written = write(gLog, text, length);
        if (written <= 0) {
            return;
        }
        text += written;
        length -= (size_t)written;
    }
}

static void MBWriteNumber(const char *label, unsigned long value)
{
    char digits[21];
    MBCrashFormatNumber(digits, value);
    MBWrite(label);
    MBWrite(digits);
}

/* Lines written outside a signal handler carry the time. */
static void MBLogLine(NSString *line)
{
    char stamp[64] = "";
    time_t now = time(NULL);
    struct tm local;
    if (localtime_r(&now, &local) != NULL) {
        strftime(stamp, sizeof(stamp), "[%Y-%m-%d %H:%M:%S %z] ", &local);
    }
    MBWrite(stamp);
    MBWrite([line UTF8String] ?: "");
    MBWrite("\n");
}

static void MBFatalSignal(int sig, siginfo_t *info, void *context)
{
    (void)context;
    /* A crash while reporting one ends at once. */
    if (gCrashing) {
        _exit(128 + sig);
    }
    gCrashing = 1;
    MBWrite("\n=== MenuNext fatal signal ===\n");
    MBWriteNumber("signal=", (unsigned long)sig);
    if (info != NULL) {
        MBWriteNumber(" code=", (unsigned long)(unsigned int)info->si_code);
        MBWriteNumber(" pid=", (unsigned long)info->si_pid);
    }
    MBWrite("\n");
    void *frames[64];
    int count = backtrace(frames, 64);
    if (count > 0) {
        backtrace_symbols_fd(frames, count, gLog);
    }
    MBWrite("=== End fatal signal report ===\n");
    /* Ends by the signal itself (the handler is reset and the signal not
       held, SA_RESETHAND and SA_NODEFER): the supervisor sees a crash and
       the kernel may write a core. */
    raise(sig);
    _exit(128 + sig);
}

static void MBUncaughtException(NSException *exception)
{
    MBLogLine(@"=== MenuNext uncaught exception ===");
    MBLogLine([NSString stringWithFormat:@"name=%@", [exception name]]);
    MBLogLine([NSString stringWithFormat:@"reason=%@", [exception reason]]);
    NSArray *stack = [exception callStackSymbols];
    for (NSUInteger i = 0; i < [stack count]; i++) {
        MBLogLine([NSString stringWithFormat:@"stack[%lu]=%@", (unsigned long)i, stack[i]]);
    }
    MBLogLine(@"Aborting after uncaught exception to preserve core dump.");
    abort();
}

/* The log is opened without following a link and kept only when it is
   this user's: /tmp is shared, and anyone could put a link to another
   file of this user there. */
static int MBOpenLog(const char *path)
{
    int fd = open(path, O_CREAT | O_APPEND | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0644);
    struct stat info;
    if (fd >= 0 && (fstat(fd, &info) != 0 || info.st_uid != geteuid()
                    || !S_ISREG(info.st_mode))) {
        close(fd);
        fd = -1;
    }
    return fd >= 0 ? fd : STDERR_FILENO;
}

/* Each thread has a signal stack of its own; one a thread set up is freed
   when it ends, after it is switched off. */
static pthread_key_t gSignalStackKey;
static pthread_once_t gSignalStackOnce = PTHREAD_ONCE_INIT;

static void MBFreeSignalStack(void *memory)
{
    stack_t off;
    memset(&off, 0, sizeof(off));
    off.ss_flags = SS_DISABLE;
    sigaltstack(&off, NULL);
    free(memory);
}

static void MBMakeSignalStackKey(void)
{
    pthread_key_create(&gSignalStackKey, MBFreeSignalStack);
}

void MBCrashHandlerPrepareThread(void)
{
    pthread_once(&gSignalStackOnce, MBMakeSignalStackKey);
    if (pthread_getspecific(gSignalStackKey) != NULL) {
        return;
    }
    stack_t stack;
    memset(&stack, 0, sizeof(stack));
    stack.ss_size = (size_t)SIGSTKSZ * 4;
    stack.ss_sp = malloc(stack.ss_size);
    if (stack.ss_sp == NULL) {
        return;
    }
    if (sigaltstack(&stack, NULL) != 0) {
        free(stack.ss_sp);
        return;
    }
    pthread_setspecific(gSignalStackKey, stack.ss_sp);
}

void MBCrashHandlerInstall(void)
{
    const char *path = getenv("MENU_CRASH_LOG");
    if (path == NULL || path[0] == '\0') {
        path = "/tmp/Menu.app.crash.log";
    }
    gLog = MBOpenLog(path);
    MBLogLine([NSString stringWithFormat:@"Installing crash handlers (log=%s)", path]);

    struct rlimit limit;
    if (getrlimit(RLIMIT_CORE, &limit) == 0 && limit.rlim_max != 0) {
        limit.rlim_cur = limit.rlim_max;
        if (setrlimit(RLIMIT_CORE, &limit) == 0) {
            MBLogLine([NSString stringWithFormat:@"Core dumps enabled (RLIMIT_CORE=%llu)",
                                                 (unsigned long long)limit.rlim_cur]);
        }
    }
#ifdef __linux__
    prctl(PR_SET_DUMPABLE, 1, 0, 0, 0);
#endif
    NSSetUncaughtExceptionHandler(MBUncaughtException);
    /* The first backtrace() loads the unwinder, which allocates: done
       here, not first inside a signal handler. */
    void *warm[1];
    (void)backtrace(warm, 1);

    /* The main thread's stack overflowing still gets its report; the
       other threads set up their own (MBCrashHandlerPrepareThread). */
    MBCrashHandlerPrepareThread();
    struct sigaction action;
    memset(&action, 0, sizeof(action));
    action.sa_sigaction = MBFatalSignal;
    sigemptyset(&action.sa_mask);
    action.sa_flags = SA_SIGINFO | SA_ONSTACK | SA_RESETHAND | SA_NODEFER;
    const int fatal[] = { SIGSEGV, SIGABRT, SIGBUS, SIGILL, SIGFPE, SIGTRAP };
    for (size_t i = 0; i < sizeof(fatal) / sizeof(fatal[0]); i++) {
        sigaction(fatal[i], &action, NULL);
    }
}
