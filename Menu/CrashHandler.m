/*
 * Copyright (c) 2026
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "CrashHandler.h"

#import <execinfo.h>
#import <objc/runtime.h>
#import <fcntl.h>
#import <pthread.h>
#import <signal.h>
#import <stdarg.h>
#import <stdbool.h>
#import <stdio.h>
#import <string.h>
#import <sys/resource.h>
#import <sys/stat.h>
#import <sys/types.h>
#import <time.h>
#import <unistd.h>

#ifdef __linux__
#import <sys/prctl.h>
#endif

static int gCrashLogFD = -1;
static volatile sig_atomic_t gHandlingFatalSignal = 0;
/* Each thread has a signal stack of its own (S38); one a thread set up is
   freed when it ends, after it is switched off. */
static pthread_key_t gSignalStackKey;
static pthread_once_t gSignalStackOnce = PTHREAD_ONCE_INIT;

static void menuSafeWriteString(const char *s)
{
    if (!s) {
        return;
    }

    size_t len = strlen(s);
    while (len > 0) {
        ssize_t written = write(gCrashLogFD >= 0 ? gCrashLogFD : STDERR_FILENO, s, len);
        if (written <= 0) {
            break;
        }
        s += written;
        len -= (size_t)written;
    }
}

static void menuSafeWriteUInt(unsigned int value)
{
    char buf[32];
    unsigned int i = 0;

    if (value == 0) {
        menuSafeWriteString("0");
        return;
    }

    while (value > 0 && i < sizeof(buf)) {
        buf[i++] = (char)('0' + (value % 10U));
        value /= 10U;
    }

    while (i > 0) {
        char c = buf[--i];
        (void)write(gCrashLogFD >= 0 ? gCrashLogFD : STDERR_FILENO, &c, 1);
    }
}

static void menuWriteTimestampPrefix(void)
{
    char ts[128];
    time_t now = time(NULL);
    struct tm tmNow;

    if (now == (time_t)-1) {
        return;
    }
    if (localtime_r(&now, &tmNow) == NULL) {
        return;
    }
    if (strftime(ts, sizeof(ts), "%Y-%m-%d %H:%M:%S %z", &tmNow) == 0) {
        return;
    }

    menuSafeWriteString("[");
    menuSafeWriteString(ts);
    menuSafeWriteString("] ");
}

static void menuLogLine(const char *fmt, ...)
{
    char line[1024];
    va_list args;
    int n;

    va_start(args, fmt);
    n = vsnprintf(line, sizeof(line), fmt, args);
    va_end(args);

    if (n <= 0) {
        return;
    }

    menuWriteTimestampPrefix();
    menuSafeWriteString(line);
    menuSafeWriteString("\n");
}

static void menuFatalSignalHandler(int sig, siginfo_t *info, void *context)
{
    (void)context;

    if (gHandlingFatalSignal) {
        _exit(128 + sig);
    }
    gHandlingFatalSignal = 1;

    menuSafeWriteString("\n=== Menu.app fatal signal ===\n");
    menuSafeWriteString("signal=");
    menuSafeWriteUInt((unsigned int)sig);
    if (info) {
        menuSafeWriteString(" code=");
        menuSafeWriteUInt((unsigned int)info->si_code);
        menuSafeWriteString(" pid=");
        menuSafeWriteUInt((unsigned int)info->si_pid);
    }
    menuSafeWriteString("\n");

    void *frames[64];
    int count = backtrace(frames, (int)(sizeof(frames) / sizeof(frames[0])));
    if (count > 0) {
        backtrace_symbols_fd(frames, count, gCrashLogFD >= 0 ? gCrashLogFD : STDERR_FILENO);
    }

    menuSafeWriteString("=== End fatal signal report ===\n");

    /* End by the signal itself, so the kernel may write a core and whoever
       waits for Menu sees a crash: the default action back, and the signal,
       held while its handler runs, let through before it is raised. */
    struct sigaction defaultAction;
    memset(&defaultAction, 0, sizeof(defaultAction));
    defaultAction.sa_handler = SIG_DFL;
    sigemptyset(&defaultAction.sa_mask);
    sigaction(sig, &defaultAction, NULL);
    sigset_t thisSignal;
    sigemptyset(&thisSignal);
    sigaddset(&thisSignal, sig);
    pthread_sigmask(SIG_UNBLOCK, &thisSignal, NULL);
    raise(sig);
    _exit(128 + sig);
}

static void menuUncaughtExceptionHandler(NSException *exception)
{
    @autoreleasepool {
        menuLogLine("=== Menu.app uncaught exception ===");
        menuLogLine("name=%s", [[exception name] UTF8String]);
        menuLogLine("reason=%s", [[exception reason] UTF8String]);

        NSArray *stack = [exception callStackSymbols];
        NSUInteger i;
        for (i = 0; i < [stack count]; i++) {
            NSString *line = [stack objectAtIndex:i];
            menuLogLine("stack[%u]=%s", (unsigned int)i, [line UTF8String]);
        }

        menuLogLine("Aborting after uncaught exception to preserve core dump.");
    }

    abort();
}

static void menuEnableCoreDumps(void)
{
    struct rlimit rl;

    if (getrlimit(RLIMIT_CORE, &rl) == 0) {
        rl.rlim_cur = rl.rlim_max;
        if (rl.rlim_cur == RLIM_INFINITY || rl.rlim_cur > 0) {
            if (setrlimit(RLIMIT_CORE, &rl) == 0) {
                menuLogLine("Core dumps enabled (RLIMIT_CORE=%llu)", (unsigned long long)rl.rlim_cur);
            } else {
                menuLogLine("Warning: failed to set RLIMIT_CORE");
            }
        }
    } else {
        menuLogLine("Warning: failed to read RLIMIT_CORE");
    }

#ifdef __linux__
    if (prctl(PR_SET_DUMPABLE, 1, 0, 0, 0) != 0) {
        menuLogLine("Warning: prctl(PR_SET_DUMPABLE) failed");
    }
#endif
}

static void menuFreeSignalStack(void *memory)
{
    stack_t off;
    memset(&off, 0, sizeof(off));
    off.ss_flags = SS_DISABLE;
    sigaltstack(&off, NULL);
    free(memory);
}

static void menuMakeSignalStackKey(void)
{
    pthread_key_create(&gSignalStackKey, menuFreeSignalStack);
}

void MenuCrashPrepareThread(void)
{
    pthread_once(&gSignalStackOnce, menuMakeSignalStackKey);
    if (pthread_getspecific(gSignalStackKey) != NULL) {
        return;
    }
    stack_t stack;
    memset(&stack, 0, sizeof(stack));
    stack.ss_size = (size_t)SIGSTKSZ * 2U;
    stack.ss_sp = malloc(stack.ss_size);
    if (stack.ss_sp == NULL) {
        menuLogLine("Warning: failed to allocate alternate signal stack");
        return;
    }
    if (sigaltstack(&stack, NULL) != 0) {
        menuLogLine("Warning: sigaltstack installation failed");
        free(stack.ss_sp);
        return;
    }
    pthread_setspecific(gSignalStackKey, stack.ss_sp);
}

/* Menu starts its threads in many places; every NSThread runs -main, so
   that is where each one gets its signal stack, before its own work. */
typedef void (*MenuThreadMain)(id, SEL);
static MenuThreadMain gThreadMain;

static void menuPreparedThreadMain(id thread, SEL selector)
{
    MenuCrashPrepareThread();
    gThreadMain(thread, selector);
}

static void menuPrepareEveryNSThread(void)
{
    if (gThreadMain != NULL) {
        return;
    }
    Method main = class_getInstanceMethod([NSThread class], @selector(main));
    if (main == NULL) {
        return;
    }
    gThreadMain = (MenuThreadMain)(void *)method_getImplementation(main);
    method_setImplementation(main, (IMP)(void *)menuPreparedThreadMain);
}

static void menuInstallFatalSignalHandlers(void)
{
    static const int fatalSignals[] = {SIGSEGV, SIGABRT, SIGBUS, SIGILL, SIGFPE, SIGTRAP};
    struct sigaction action;
    size_t i;

    memset(&action, 0, sizeof(action));
    action.sa_sigaction = menuFatalSignalHandler;
    sigemptyset(&action.sa_mask);
    action.sa_flags = SA_SIGINFO | SA_RESETHAND | SA_ONSTACK;

    // Use an alternate stack so stack-overflow crashes can still be logged.
    MenuCrashPrepareThread();
    menuPrepareEveryNSThread();

    for (i = 0; i < sizeof(fatalSignals) / sizeof(fatalSignals[0]); i++) {
        if (sigaction(fatalSignals[i], &action, NULL) != 0) {
            menuLogLine("Warning: failed to install handler for signal %u", (unsigned int)fatalSignals[i]);
        }
    }
}

/* /tmp is shared: the log is opened without following a link and kept only
   when it is a file of this user, so nobody can make Menu append to another
   file.  It is closed in the programs Menu starts. */
static int menuOpenCrashLog(const char *path)
{
    int fd = open(path, O_CREAT | O_APPEND | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0644);
    struct stat info;

    if (fd >= 0 && (fstat(fd, &info) != 0 || !S_ISREG(info.st_mode)
                    || info.st_uid != geteuid())) {
        close(fd);
        fd = -1;
    }
    if (fd < 0) {
        menuSafeWriteString("Menu.app: the crash log cannot be used safely; reporting to stderr\n");
        return STDERR_FILENO;
    }
    return fd;
}

void MenuInstallCrashHandlers(void)
{
    const char *path = getenv("MENU_CRASH_LOG");

    if (!path || path[0] == '\0') {
        path = "/tmp/Menu.app.crash.log";
    }

    gCrashLogFD = menuOpenCrashLog(path);

    menuLogLine("Installing crash handlers (log=%s)", path);

    menuEnableCoreDumps();
    NSSetUncaughtExceptionHandler(menuUncaughtExceptionHandler);
    menuInstallFatalSignalHandlers();
}
