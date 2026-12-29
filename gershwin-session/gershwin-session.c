/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
/*
 * gershwin-session: the supervisor of one Gershwin desktop session.
 *
 * Supervises the apps given as command line arguments (their names are
 * resolved through $PATH), restarting any of them when they exit
 * unexpectedly, so each user's desktop is self-healing.  It shuts all of
 * them down cleanly when the session manager sends SIGTERM/SIGINT (e.g. on
 * logout).
 *
 * An app that burns more than 95% CPU for over ten seconds straight is
 * treated as runaway: the supervisor kills it and the normal restart
 * logic brings a fresh copy up, so one stuck app cannot pin a core and
 * freeze the whole desktop.
 *
 * An app that dies again within two seconds of being launched is restarted
 * after a delay that grows to a minute, so an app that cannot run at all
 * (a name that is not on the $PATH, a missing library) costs one log line
 * a minute instead of a fork several times a second.
 *
 * Usage:  gershwin-session AppName1 [AppName2 ...]
 * Example: gershwin-session Workspace Menu WindowManager
 *
 * The workspace application (the desktop, the Dock and the file viewers)
 * is Workspace unless the user picked another one, such as WorkspaceNext,
 * with the GershwinWorkspaceApplication key of the global defaults.
 * Gershwin.sh resolves that choice, passes the program among the names and
 * exports it as GERSHWIN_WORKSPACE_APP, which this supervisor (for the OOM
 * protection below) and Menu (for Log Out) read.
 *
 * The pid of this process is exported to every supervised app as the
 * GERSHWIN_SESSION_PID environment variable, so the desktop session (Menu,
 * Workspace) can signal its own supervisor - even when, as is the common
 * case, several users are logged in at the same time and each runs their
 * own copy of this process.
 *
 * For development, automatic restarting can be toggled while the session
 * supervisor is already running:
 *   kill -USR1 <gershwin-session pid>   disable auto restart
 *   kill -USR2 <gershwin-session pid>   enable auto restart
 *
 * On Linux the supervisor inherits a low oom_score_adj from the root step
 * that starts the session (LoginWindow.sh), so the kernel's OOM killer
 * spares it.  Menu, the workspace application and WindowManager inherit
 * that protection across every restart; any other app is started with
 * oom_score_adj 0, so under memory pressure the kernel kills the biggest
 * ordinary app instead of the desktop.  See SessionOOM.h.
 *
 * When WindowManager is among the apps, it is started first, and the others
 * only once it is ready (or after three seconds at most): the X11 backend
 * looks for a window manager once, when an app connects, and an app that
 * comes up before it runs without the window manager's hints for good.
 * Restarts later on never wait.  See SessionWM.h.
 *
 * On NextBSD the apps are LaunchAgents of the user's per-user launchd
 * instead (see SessionLaunchd.h): gershwin-session loads them into an Aqua
 * session of its own, in the same order, and launchd restarts them and
 * keeps their logs in ~/Library/Logs.  The runaway CPU kill and the
 * GERSHWIN_SESSION_PID export work the same; the crash-loop backoff is
 * launchd's ThrottleInterval, and SIGUSR1/SIGUSR2 do nothing there.
 *
 * This is plain C on purpose: the supervisor lives as long as the session
 * and has nothing to do that needs a Foundation runtime, which alone
 * cost it ten megabytes of private memory.
 */
#include <sys/types.h>
#include <sys/param.h>
#include <sys/wait.h>
#if defined(__FreeBSD__) || defined(__OpenBSD__)
#include <sys/sysctl.h>
#endif
#if defined(__FreeBSD__)
#include <sys/user.h>
#endif
#if defined(GS_SESSION_LAUNCHD)
#include <sys/stat.h>
#include <limits.h>
#endif
#include <errno.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include "SessionOOM.h"
#include "SessionWM.h"
#include "SessionWelcome.h"
#if defined(GS_SESSION_LAUNCHD)
#include "SessionAgent.h"
#include "SessionLaunchd.h"
#endif

/* Setup Assistant, which the first login of an account starts once (see
 * SessionWelcome.h); the makefile passes the installed path. */
#ifndef GS_SESSION_WELCOME_APP
#define GS_SESSION_WELCOME_APP \
  "/System/Applications/Utilities/SetupAssistant.app/SetupAssistant"
#endif

/* How long the session start waits for the window manager before it
 * starts the other apps anyway; it is normally ready in well under a
 * fifth of a second */
#define WM_READY_TIMEOUT_SECONDS 3.0

/* A supervised app counts as runaway when its CPU time grows faster than
 * CPU_RUNAWAY_RATE cores continuously for longer than CPU_RUNAWAY_SECONDS.
 */
#define CPU_RUNAWAY_RATE    0.95
#define CPU_RUNAWAY_SECONDS 10.0

/* An app that exits again within CRASH_LOOP_FAST_SECONDS of being launched is
 * not relaunched at once.  gershwin-session restarts an app as soon as it
 * exits, so something that cannot run at all - a name that is not on the
 * $PATH, a missing shared library, a bundle whose loader is gone - would
 * otherwise be launched several times a second for the whole session and the
 * supervisor could never go idle.  The delay doubles on every such death up
 * to CRASH_LOOP_MAX_SECONDS, so a broken app costs one log line a minute; a
 * real app that runs normally is never delayed.
 */
#define CRASH_LOOP_FAST_SECONDS  2.0   /* died within this = crash loop */
#define CRASH_LOOP_FIRST_DELAY   5.0   /* first backoff, in seconds */
#define CRASH_LOOP_MAX_SECONDS  60.0   /* backoff ceiling, in seconds */
#define CRASH_LOOP_NOTICE_SECONDS 60.0 /* at most one log line per this */

/* Per-app state, one entry per supervised app (same order as the names). */
typedef struct {
  const char *name;
  pid_t pid;            /* the running instance, 0 = none */
  int launched;         /* an instance was started and has not been replaced */
  double lastCpu;       /* cumulative CPU seconds at last sample, -1 = unknown */
  double lastAt;        /* monotonic time of that sample */
  double highSince;     /* when the current >limit streak started, 0 = none */
  double launchedAt;    /* when the current instance was launched, 0 = none */
  double diedAt;        /* when it was first seen gone, 0 = still up */
  double nextLaunchAt;  /* do not relaunch before this time, 0 = now */
  double backoff;       /* current crash-loop delay in seconds, 0 = none */
  double lastNoticeAt;  /* when we last logged about the crash loop */
#if defined(GS_SESSION_LAUNCHD)
  char label[128];      /* the LaunchAgent that runs it */
#endif
} App;

static volatile sig_atomic_t keepRunning = 1;
static volatile sig_atomic_t autoRestart = 1;

static void handleSignal(int signo)
{
  if (signo == SIGTERM || signo == SIGINT)
    {
      keepRunning = 0;
    }
  else if (signo == SIGUSR1)
    {
      autoRestart = 0;
    }
  else if (signo == SIGUSR2)
    {
      autoRestart = 1;
    }
}

/* No SA_RESTART: a signal has to cut the sleep of the main loop short. */
static void installSignalHandlers(void)
{
  struct sigaction a;

  memset(&a, 0, sizeof(a));
  sigemptyset(&a.sa_mask);
  a.sa_handler = handleSignal;
  sigaction(SIGTERM, &a, NULL);
  sigaction(SIGINT, &a, NULL);
  sigaction(SIGUSR1, &a, NULL);
  sigaction(SIGUSR2, &a, NULL);
}

static void logLine(const char *fmt, ...)
{
  struct timespec ts;
  struct tm tm;
  char stamp[32];
  va_list ap;

  clock_gettime(CLOCK_REALTIME, &ts);
  localtime_r(&ts.tv_sec, &tm);
  strftime(stamp, sizeof(stamp), "%Y-%m-%d %H:%M:%S", &tm);
  fprintf(stderr, "%s.%03ld gershwin-session[%d] ", stamp,
    ts.tv_nsec / 1000000L, (int)getpid());
  va_start(ap, fmt);
  vfprintf(stderr, fmt, ap);
  va_end(ap);
  fputc('\n', stderr);
}

/* The first-run assistant, after the desktop's apps were started, so it
 * opens on a finished desktop.  It is not supervised: quitting it is
 * final, and it shows nothing to an account that was set up already. */
static void startWelcome(const char *display)
{
  pid_t pid;

  if (display == NULL)
    {
      return;
    }
  switch (GSSessionWelcomeCheck(getenv("HOME"), GS_SESSION_WELCOME_APP))
    {
      case GSSessionWelcomeNotWanted:
        return;
      case GSSessionWelcomeMissing:
        /* Systems without it log in as usual. */
        logLine("%s is not installed; the first-login welcome is skipped.",
          GS_SESSION_WELCOME_APP);
        return;
      case GSSessionWelcomeStart:
        break;
    }
  pid = GSSessionStartWelcome(GS_SESSION_WELCOME_APP);
  if (pid > 0)
    {
      logLine("Started %s (pid %d) for the first login of this account.",
        GS_SESSION_WELCOME_APP, (int)pid);
    }
  else
    {
      logLine("Could not start %s: %s", GS_SESSION_WELCOME_APP,
        strerror(errno));
    }
}

static double monotonicSeconds(void)
{
  struct timespec ts;

  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (double)ts.tv_sec + (double)ts.tv_nsec / 1e9;
}

static void sleepSeconds(double seconds)
{
  struct timespec ts;

  ts.tv_sec = (time_t)seconds;
  ts.tv_nsec = (long)((seconds - (double)ts.tv_sec) * 1e9);
  nanosleep(&ts, NULL);
}

#if !defined(__linux__) && !defined(__FreeBSD__) && !defined(__OpenBSD__)
/* Parse a ps TIME/cputime value.  The column layout differs between
 * systems ("[[dd-]hh:]mm:ss" or "mmm:ss.hh"), so parse colon separated fields
 * from the right as seconds/minutes/hours, with an optional fractional part
 * on the last field and an optional day count before a dash.
 */
static double parsePsTime(char *s)
{
  double mult[] = { 1.0, 60.0, 3600.0, 86400.0 };
  double fields[5] = { 0 };
  double days = 0.0;
  char *dash = strchr(s, '-');
  char *tok;
  int nf = 0;
  double secs = 0.0;
  int i;

  if (dash != NULL)
    {
      *dash = '\0';
      days = atof(s);
      s = dash + 1;
    }
  while ((tok = strsep(&s, ":")) != NULL && nf < 4)
    {
      fields[nf++] = atof(tok);
    }
  for (i = 0; i < nf; i++)
    {
      secs += fields[nf - 1 - i] * mult[i];
    }
  return days * 86400.0 + secs;
}
#endif

/* Cumulative CPU seconds used by pid, or -1 if it cannot be determined. */
static double cpuSecondsForPid(pid_t pid)
{
#if defined(__linux__)
  char path[64];
  char buf[1024];
  FILE *fp;
  char *p;
  unsigned long utime, stime;
  size_t n;

  snprintf(path, sizeof(path), "/proc/%d/stat", (int)pid);
  fp = fopen(path, "r");
  if (fp == NULL) return -1.0;
  n = fread(buf, 1, sizeof(buf) - 1, fp);
  fclose(fp);
  buf[n] = '\0';
  /* The command name may contain spaces and parentheses; the fields that
   * matter follow the last closing parenthesis: state ppid pgrp session
   * tty_nr tpgid flags minflt cminflt majflt cmajflt utime stime. */
  p = strrchr(buf, ')');
  if (p == NULL) return -1.0;
  if (sscanf(p + 1, " %*c %*d %*d %*d %*d %*d %*u %*u %*u %*u %*u %lu %lu",
             &utime, &stime) != 2)
    {
      return -1.0;
    }
  return (double)(utime + stime) / (double)sysconf(_SC_CLK_TCK);
#elif defined(__FreeBSD__)
  int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_PID, (int)pid };
  struct kinfo_proc kp;
  size_t len = sizeof(kp);

  if (sysctl(mib, 4, &kp, &len, NULL, 0) != 0 || len != sizeof(kp)
    || kp.ki_pid != pid)
    {
      return -1.0;
    }
  return (double)kp.ki_runtime / 1e6;     /* microseconds */
#elif defined(__OpenBSD__)
  int mib[6] = { CTL_KERN, KERN_PROC, KERN_PROC_PID, (int)pid,
                 (int)sizeof(struct kinfo_proc), 1 };
  struct kinfo_proc kp;
  size_t len = sizeof(kp);

  if (sysctl(mib, 6, &kp, &len, NULL, 0) != 0 || len != sizeof(kp))
    {
      return -1.0;
    }
  return (double)kp.p_rtime_sec + (double)kp.p_rtime_usec / 1e6;
#else
  /* Other BSDs (NetBSD, DragonFly, ...): their kinfo_proc layouts differ in
   * ways that cannot be checked here, but ps accepts the same cputime query
   * everywhere. */
  char cmd[64];
  char line[256];
  FILE *fp;
  double secs = -1.0;

  snprintf(cmd, sizeof(cmd), "ps -o cputime= -p %d", (int)pid);
  fp = popen(cmd, "r");
  if (fp == NULL) return -1.0;
  if (fgets(line, sizeof(line), fp) != NULL)
    {
      secs = parsePsTime(line);
    }
  pclose(fp);
  return secs;
#endif
}

/* Starts w's CPU accounting over, for an instance that is gone or new. */
static void forgetCpuSamples(App *w)
{
  w->lastCpu = -1.0;
  w->highSince = 0.0;
}

/* Takes one CPU sample of pid, the running instance of w, and returns
 * nonzero once it has been above the limit for CPU_RUNAWAY_SECONDS
 * straight. */
static int sampleIsRunaway(App *w, pid_t pid, double now)
{
  double cpu = cpuSecondsForPid(pid);
  double dt, rate;

  if (cpu < 0.0 || w->lastCpu < 0.0)
    {
      w->lastCpu = cpu;
      w->lastAt = now;
      return 0;
    }

  dt = now - w->lastAt;
  rate = dt > 0.0 ? (cpu - w->lastCpu) / dt : 0.0;
  w->lastCpu = cpu;
  w->lastAt = now;

  if (rate <= CPU_RUNAWAY_RATE)
    {
      w->highSince = 0.0;
      return 0;
    }
  if (w->highSince == 0.0)
    {
      w->highSince = now;
      return 0;
    }
  return now - w->highSince >= CPU_RUNAWAY_SECONDS;
}

static void logRunaway(App *w, pid_t pid)
{
  logLine("%s (pid %d) has been using more than %.0f%% CPU"
    " for over %.0f seconds; restarting it.",
    w->name, (int)pid, CPU_RUNAWAY_RATE * 100, CPU_RUNAWAY_SECONDS);
}

/* Waits until the window manager wm, just started, is ready, so the apps
 * started after it see it when they connect to the display. */
static void waitForWindowManager(App *wm, int (*stillStarting)(void *ctx))
{
  double started = monotonicSeconds();
  GSSessionWMResult r;

  r = GSSessionWaitForWindowManager(NULL, WM_READY_TIMEOUT_SECONDS, stillStarting, wm);
  switch (r)
    {
    case GSSessionWMReady:
      logLine("%s is ready after %.0f ms; starting the other apps.", wm->name,
        (monotonicSeconds() - started) * 1000.0);
      break;
    case GSSessionWMTimedOut:
      logLine("%s is not ready after %.0f s; starting the other apps anyway.",
        wm->name, WM_READY_TIMEOUT_SECONDS);
      break;
    case GSSessionWMUnreachable:
      logLine("The display did not answer within %.0f s; starting the other"
        " apps without waiting for %s.", WM_READY_TIMEOUT_SECONDS, wm->name);
      break;
    case GSSessionWMGaveUp:
      logLine("Stopped waiting for %s, which exited or the session is"
        " ending.", wm->name);
      break;
    }
}

#if defined(GS_SESSION_LAUNCHD)
static int windowManagerAgentStillStarting(void *ctx)
{
  return keepRunning && GSSessionLaunchdJobPID(((App *)ctx)->label) >= 0;
}

/* launchd opens the log as the user, and a missing directory would leave
 * the app without one */
static void makeLogDirectory(const char *home)
{
  char path[PATH_MAX];

  snprintf(path, sizeof(path), "%s/Library", home);
  if (mkdir(path, 0755) != 0 && errno != EEXIST)
    {
      logLine("Cannot create %s: %s", path, strerror(errno));
      return;
    }
  snprintf(path, sizeof(path), "%s/Library/Logs", home);
  if (mkdir(path, 0755) != 0 && errno != EEXIST)
    {
      logLine("Cannot create %s: %s", path, strerror(errno));
    }
}

/* Loads the LaunchAgent of a, from a copy in copyDir whose "~/" paths name
 * home.  Returns 0, or -1 when a does not run. */
static int loadAgent(App *a, const char *copyDir, const char *home)
{
  char src[PATH_MAX], dst[PATH_MAX];
  int r;

  snprintf(src, sizeof(src), "%s/%s.plist", GS_SESSION_AGENT_DIR, a->label);
  snprintf(dst, sizeof(dst), "%s/%s.plist", copyDir, a->label);
  logLine("Loading %s...", src);
  if (GSSessionAgentWriteExpandedCopy(src, dst, home) != 0)
    {
      logLine("Cannot read %s: %s; %s does not run.", src, strerror(errno), a->name);
      return -1;
    }
  r = GSSessionLaunchdLoad(dst);
  unlink(dst);
  /* launchctl load exits 0 even when launchd refused the job, so only
   * launchd itself can say whether it took it */
  if (r != 0 || GSSessionLaunchdJobPID(a->label) < 0)
    {
      logLine("launchd did not load %s; %s does not run.", src, a->name);
      return -1;
    }
  return 0;
}

/* The runaway CPU kill for apps that launchd runs.  SIGKILL at once: an
 * app that spun for ten seconds has nothing left to save, and launchd
 * starts the fresh copy. */
static void watchForRunawayAgents(App *apps, int count)
{
  static double nextSampleAt = 0;
  double now = monotonicSeconds();
  int i;

  if (now < nextSampleAt) return;
  nextSampleAt = now + 1.0;

  for (i = 0; i < count; i++)
    {
      App *w = &apps[i];
      pid_t pid = GSSessionLaunchdJobPID(w->label);

      if (pid <= 0)
        {
          forgetCpuSamples(w);
          continue;
        }
      if (sampleIsRunaway(w, pid, now))
        {
          logRunaway(w, pid);
          kill(pid, SIGKILL);
          forgetCpuSamples(w);
        }
    }
}

/* The whole session on NextBSD: the apps run as LaunchAgents in an Aqua
 * session that belongs to this process, so launchd ends them when it
 * exits, even if it is killed.  Returns the exit status. */
static int superviseWithLaunchd(App *apps, int count, int wm, const char *display)
{
  extern char **environ;
  const char *home = getenv("HOME");
  char copyDir[] = "/tmp/gershwin-session.XXXXXX";
  int i;

  if (home == NULL)
    {
      logLine("HOME is not set; cannot prepare the LaunchAgents.");
      return 1;
    }
  for (i = 0; i < count; i++)
    {
      if (GSSessionAgentLabel(apps[i].name, apps[i].label, sizeof(apps[i].label)) != 0)
        {
          logLine("The name %s is too long for a LaunchAgent label.", apps[i].name);
          return 1;
        }
    }
  /* The agents are started by launchd, not by us, so the session's
   * environment (DISPLAY, the GNUstep paths, GERSHWIN_SESSION_PID) reaches
   * them only this way; before the Aqua session exists, because creating it
   * starts the other Aqua agents installed */
  if (GSSessionLaunchdSetUserEnvironment(environ) != 0)
    {
      logLine("Cannot hand the session's environment to launchd: %s",
        strerror(errno));
      return 1;
    }
  if (GSSessionLaunchdEnterAquaSession() != 0)
    {
      logLine("The per-user launchd refused an Aqua session; check that"
        " pam_launchd is in the login's PAM session stack.");
      return 1;
    }
  makeLogDirectory(home);
  if (mkdtemp(copyDir) == NULL)
    {
      logLine("Cannot create %s: %s", copyDir, strerror(errno));
      return 1;
    }

  if (wm >= 0 && display != NULL && loadAgent(&apps[wm], copyDir, home) == 0)
    {
      waitForWindowManager(&apps[wm], windowManagerAgentStillStarting);
    }
  for (i = 0; i < count; i++)
    {
      if (i != wm || display == NULL)
        {
          loadAgent(&apps[i], copyDir, home);
        }
    }
  rmdir(copyDir);
  startWelcome(display);

  while (keepRunning)
    {
      watchForRunawayAgents(apps, count);
      sleepSeconds(0.25);
    }

  logLine("Shutdown signal received; removing the LaunchAgents.");
  for (i = 0; i < count; i++)
    {
      if (GSSessionLaunchdJobPID(apps[i].label) >= 0
        && GSSessionLaunchdRemove(apps[i].label) != 0)
        {
          logLine("launchd did not remove %s: %s", apps[i].label, strerror(errno));
        }
    }
  return 0;
}
#else
/* Start one app.  The name is resolved through $PATH by execvp(); the
 * environment, with GERSHWIN_SESSION_PID, is inherited.  A name that cannot
 * be run ends the child at once with status 127, which the crash-loop
 * logic treats like any other fast death.
 */
static pid_t launchApp(const char *name)
{
  pid_t pid;

  logLine("Starting %s...", name);
  pid = fork();
  if (pid < 0)
    {
      logLine("Failed to launch %s: %s", name, strerror(errno));
      return 0;
    }
  if (pid == 0)
    {
      char *argv[2];

      argv[0] = (char *)name;
      argv[1] = NULL;
#if defined(__linux__)
      {
        const char *adj = GSSessionOOMScoreAdjForApp(name);

        /* Raising the value needs no privilege, so a failure means the
         * kernel file is not there or not ours; the app still starts, but
         * it says so, since it now shares the core's protection. */
        if (adj != NULL
          && GSSessionWriteOOMScoreAdj("/proc/self/oom_score_adj", adj) != 0)
          {
            fprintf(stderr, "gershwin-session: %s: could not set"
              " oom_score_adj to %s: %s; it keeps the session's OOM"
              " protection.\n", name, adj, strerror(errno));
          }
      }
#endif
      execvp(name, argv);
      fprintf(stderr, "gershwin-session: %s: %s\n", name, strerror(errno));
      _exit(127);
    }
  return pid;
}

/* Reap the app if it exited; returns nonzero while it is still running. */
static int appIsRunning(App *a)
{
  int status;
  pid_t r;

  if (a->pid <= 0) return 0;
  r = waitpid(a->pid, &status, WNOHANG);
  if (r == 0) return 1;
  a->pid = 0;
  return 0;
}

/* Stop the given apps, SIGKILLing any that did not leave after SIGTERM so
 * we never leak a half-shut-down app into the next session.  All of them get
 * the signal first and share the grace period.
 */
static void terminateApps(App *apps, int count)
{
  int i, round, anyUp;

  for (i = 0; i < count; i++)
    {
      if (appIsRunning(&apps[i])) kill(apps[i].pid, SIGTERM);
    }
  for (round = 0, anyUp = 1; round < 20 && anyUp; round++)
    {
      anyUp = 0;
      for (i = 0; i < count; i++) anyUp |= appIsRunning(&apps[i]);
      if (anyUp) sleepSeconds(0.05);          /* up to ~1s */
    }
  for (i = 0; i < count; i++)
    {
      if (appIsRunning(&apps[i]))
        {
          logLine("%s did not exit after SIGTERM; SIGKILLing pid %d.",
            apps[i].name, (int)apps[i].pid);
          kill(apps[i].pid, SIGKILL);
        }
    }
  for (round = 0, anyUp = 1; round < 20 && anyUp; round++)
    {
      anyUp = 0;
      for (i = 0; i < count; i++) anyUp |= appIsRunning(&apps[i]);
      if (anyUp) sleepSeconds(0.05);
    }
}

/* Kill any supervised app that has been above the CPU limit for over
 * CPU_RUNAWAY_SECONDS straight; killing hands it to the normal restart
 * logic, which brings a fresh copy up.  Samples once per second.
 */
static void watchForRunawayApps(App *apps, int count)
{
  static double nextSampleAt = 0;
  double now = monotonicSeconds();
  int i;

  if (now < nextSampleAt) return;
  nextSampleAt = now + 1.0;

  for (i = 0; i < count; i++)
    {
      App *w = &apps[i];

      if (!appIsRunning(w))
        {
          forgetCpuSamples(w);
          continue;
        }
      if (sampleIsRunaway(w, w->pid, now))
        {
          logRunaway(w, w->pid);
          terminateApps(w, 1);
          forgetCpuSamples(w);
        }
    }
}

/* (Re)start anything that exited.  An app that died within
 * CRASH_LOOP_FAST_SECONDS of being launched enters a crash loop: it is
 * retried after a delay that doubles up to CRASH_LOOP_MAX_SECONDS, so an app
 * that cannot run at all does not turn the supervisor into a fork bomb.  One
 * attempt survives longer than CRASH_LOOP_FAST_SECONDS and the app is
 * treated as healthy again, with no delay on its next restart.
 */
static void launchMissingApps(App *apps, int count)
{
  double now = monotonicSeconds();
  int i;

  for (i = 0; i < count; i++)
    {
      App *w = &apps[i];
      double ran;

      if (appIsRunning(w))
        {
          w->diedAt = 0.0;
          /* An instance that stays up past the crash-loop window means the
           * app works again, so the next death starts over with no delay. */
          if (w->backoff > 0.0 && w->launchedAt > 0.0
            && now - w->launchedAt >= CRASH_LOOP_FAST_SECONDS)
            {
              w->backoff = 0.0;
            }
          continue; /* still up */
        }

      /* First poll at which this instance is seen gone.  It is remembered,
       * because otherwise the time the instance ran would be measured
       * against whenever we next happened to look, and after a backoff has
       * overshot, every attempt would look like it had run for the whole
       * delay - so the delay would never grow.
       */
      if (w->launched && w->diedAt == 0.0)
        {
          w->diedAt = now;
        }

      /* Ignored for apps that died while auto restart was disabled, so a
       * developer can keep a broken instance down for debugging.
       */
      if (autoRestart == 0) continue;

      if (w->backoff > 0.0)
        {
          /* In a crash loop: wait out the delay, then try once more. */
          if (now < w->nextLaunchAt) continue;
        }
      else
        {
          /* How long the last instance lasted: from being launched to being
           * first seen gone.  Short means it is not getting anywhere. */
          ran = (w->launchedAt > 0.0 && w->diedAt > 0.0)
            ? w->diedAt - w->launchedAt : 0.0;

          if (w->launchedAt > 0.0 && ran < CRASH_LOOP_FAST_SECONDS)
            {
              w->backoff = CRASH_LOOP_FIRST_DELAY;
              w->nextLaunchAt = now + w->backoff;
              w->lastNoticeAt = now;
              logLine("%s keeps exiting after %.1fs; next attempt in %.0fs."
                " Check that %s is installed and on the PATH.",
                w->name, ran, w->backoff, w->name);
              continue;
            }
        }

      w->launchedAt = now;
      w->diedAt = 0.0;
      w->launched = 1;
      w->pid = launchApp(w->name);
      if (w->pid == 0)
        {
          w->diedAt = now; /* could not even start: the same fast death */
        }

      if (w->backoff > 0.0)
        {
          /* Hold off until this long after the attempt just made, so the
           * wait survives this round having launched something. */
          w->nextLaunchAt = now + w->backoff;

          /* One line a minute about an app that is still not coming up, so
           * the cause stays visible without filling the log. */
          if (now - w->lastNoticeAt >= CRASH_LOOP_NOTICE_SECONDS)
            {
              w->lastNoticeAt = now;
              logLine("%s still is not running; retrying about every %.0fs.",
                w->name, w->backoff);
            }

          /* The next death, if it dies again that fast, waits twice as
           * long. */
          if (w->backoff * 2.0 < CRASH_LOOP_MAX_SECONDS)
            {
              w->backoff *= 2.0;
            }
        }
    }
}

/* Asked while the session waits for the window manager: the wait ends at
 * once when the session is told to end or the window manager has died. */
static int windowManagerStillStarting(void *ctx)
{
  return keepRunning && appIsRunning((App *)ctx);
}

/* Starts the window manager on its own, ahead of the other apps. */
static void startWindowManagerFirst(App *wm)
{
  launchMissingApps(wm, 1);
  if (wm->pid > 0)
    {
      waitForWindowManager(wm, windowManagerStillStarting);
    }
}

#endif

#if defined(__linux__)
/* Say whether the core apps are protected from the OOM killer.  Only root
 * can lower oom_score_adj, so a session that was not started through
 * LoginWindow.sh (a nested or remote session) runs unprotected; that is
 * not an error, but it has to be visible when the desktop got killed.
 */
static void logOOMProtection(void)
{
  FILE *fp = fopen("/proc/self/oom_score_adj", "r");
  int adj;

  if (fp == NULL)
    {
      logLine("Cannot read /proc/self/oom_score_adj: %s; OOM protection"
        " of the core apps is unknown.", strerror(errno));
      return;
    }
  if (fscanf(fp, "%d", &adj) != 1)
    {
      logLine("Cannot parse /proc/self/oom_score_adj; OOM protection of the"
        " core apps is unknown.");
      fclose(fp);
      return;
    }
  fclose(fp);
  if (adj < 0)
    {
      logLine("oom_score_adj is %d: Menu, %s and WindowManager keep"
        " it, every other app is started with 0.", adj,
        GSSessionWorkspaceApp());
    }
  else
    {
      logLine("oom_score_adj is %d: the core apps are NOT protected from"
        " the OOM killer (only the root step in LoginWindow.sh can lower"
        " it).", adj);
    }
}
#endif

int main(int argc, char *argv[])
{
  App *apps;
  int count = argc - 1;
#if !defined(GS_SESSION_LAUNCHD)
  int lastAutoRestart = -1;
#endif
  int wm;
  const char *display;
  char pidText[32];
  int i;

  if (count < 1)
    {
      fprintf(stderr,
        "Usage: %s AppName1 [AppName2 ...]\n"
        "Supervises the named apps, restarting any that exit.\n", argv[0]);
      return 1;
    }

  apps = calloc((size_t)count, sizeof(App));
  if (apps == NULL)
    {
      fprintf(stderr, "%s: out of memory\n", argv[0]);
      return 1;
    }
  for (i = 0; i < count; i++)
    {
      apps[i].name = argv[i + 1];
      apps[i].lastCpu = -1.0;
    }

  /* Make our own pid discoverable by the supervised apps so they can tell
   * their own session to log out, instead of acting on another user's
   * session that happens to run the same binary names.
   */
  snprintf(pidText, sizeof(pidText), "%d", (int)getpid());
  setenv("GERSHWIN_SESSION_PID", pidText, 1);

  installSignalHandlers();
  display = getenv("DISPLAY");
  logLine("Gershwin session supervisor started (pid %d, display %s)."
    " Supervising:", (int)getpid(), display != NULL ? display : "(none)");
  for (i = 0; i < count; i++) logLine("  %s", apps[i].name);
  wm = GSSessionWindowManagerIndex(argv + 1, count);

#if defined(GS_SESSION_LAUNCHD)
  logLine("They run as LaunchAgents; launchd restarts them.");
  i = superviseWithLaunchd(apps, count, wm, display);
  logLine("G session manager exiting.");
  free(apps);
  return i;
#else
  logLine("Auto restart is on; send SIGUSR1 to disable, SIGUSR2 to enable.");
#if defined(__linux__)
  logOOMProtection();
#endif

  if (wm >= 0 && display != NULL)
    {
      startWindowManagerFirst(&apps[wm]);
    }
  launchMissingApps(apps, count);
  startWelcome(display);

  while (keepRunning)
    {
      if (lastAutoRestart != autoRestart)
        {
          logLine("%s", autoRestart ? "Auto restart ENABLED."
                                    : "Auto restart DISABLED (dev mode).");
          lastAutoRestart = (int)autoRestart;
        }

      /* (Re)start anything that exited, with a backoff for apps that keep
       * dying at once. */
      launchMissingApps(apps, count);

      watchForRunawayApps(apps, count);

      if (keepRunning) sleepSeconds(0.25);
    }

  logLine("Shutdown signal received; terminating supervised apps.");
  terminateApps(apps, count);

  logLine("G session manager exiting.");
  free(apps);
  return 0;
#endif
}
