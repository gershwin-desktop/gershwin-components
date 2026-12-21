/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Service activation: *.service files, StartServiceByName, calls that start
 * a service and wait for it, and the ways a start fails. The services are
 * this very program started with --service (see service_main). */

#include "t.h"
#include <dirent.h>
#include <pwd.h>
#include <signal.h>
#include <sys/stat.h>

#define E_CHILD_EXITED "org.freedesktop.DBus.Error.Spawn.ChildExited"
#define E_EXEC_FAILED "org.freedesktop.DBus.Error.Spawn.ExecFailed"
#define E_TIMED_OUT "org.freedesktop.DBus.Error.TimedOut"
#define E_LIMITS "org.freedesktop.DBus.Error.LimitsExceeded"

/* ------------------------------------------------------------ the services */

static int count_open_fds (void)
{
  DIR *d = opendir ("/proc/self/fd"); struct dirent *e; int n = 0, dfd;
  if (!d)
    {
      return -1;
    }
  dfd = dirfd (d);
  while ((e = readdir (d)))
    {
      int fd = atoi (e->d_name);
      if (e->d_name[0] != '.' && fd > 2 && fd != dfd)
        {
          n++;
        }
    }
  closedir (d);
  return n;
}

/* argv: --service MODE NAME [ARG]
 *   serve NAME [DELAY_MS [ARG]]  own NAME and answer calls until the bus goes
 *   daemonize NAME               like serve, but the started process exits 0 first
 *   exit1                        exit with status 1 at once
 *   sleep                        never own anything
 * Methods: Echo(s) -> s + "!", Len(s) -> u, Note() counts, Count() -> u of
 * Echo/Len/Note calls seen, Info() -> s about the environment, Quit(). */
static int service_main (int argc, char **argv)
{
  const char *mode = argv[2], *name = argc > 3 ? argv[3] : "";
  int delay = argc > 4 ? atoi (argv[4]) : 0, seen = 0, fds_at_start;
  const char *arg = argc > 5 ? argv[5] : "-";
  const char *addr = getenv ("DBUS_STARTER_ADDRESS"), *type = getenv ("DBUS_STARTER_BUS_TYPE");
  char stdin_target[100] = "", info[1200], path[600], *p; ssize_t n;
  wconn *c; wmsg *m;

  alarm (45);
  if (!strcmp (mode, "exit1"))
    {
      return 1;
    }
  if (!strcmp (mode, "sleep")) { sleep (40); return 0; }
  fds_at_start = count_open_fds ();
  n = readlink ("/proc/self/fd/0", stdin_target, sizeof stdin_target - 1);
  if (n > 0)
    {
      stdin_target[n] = 0;
    }
  if (!strcmp (mode, "daemonize"))
    {
      pid_t pid = fork ();
      if (pid < 0)
        {
          return 2;
        }
      if (pid > 0)
        {
          return 0;
        }
      setsid ();
    }
  if (!addr || strncmp (addr, "unix:path=", 10))
    {
      return 3;
    }
  snprintf (path, sizeof path, "%s", addr + 10);
  if ((p = strchr (path, ',')))
    {
      *p = 0;
    }
  snprintf (info, sizeof info, "fds=%d stdin=%s type=%s addr=%s arg=%s", fds_at_start,
            stdin_target, type ? type : "-", addr, arg);
  if (delay)
    {
      usleep ((useconds_t) delay * 1000);
    }
  c = wc_connect (path);
  if (!c || wc_auth (c, WA_EXTERNAL) || wc_hello (c))
    {
      return 4;
    }
  if (wc_request_name (c, name, 0) != 1)
    {
      return 5;
    }
  for (;;)
    {
      int rc = wc_recv (c, &m, 60000);
      if (rc <= 0)
        {
          return 0;
        }
      if (m->type == W_CALL && m->member)
        {
          wmsg *rep = NULL;
          if (!strcmp (m->member, "Echo"))
            {
              char *s = wm_arg_str (m, 0), out[100000];
              seen++;
              snprintf (out, sizeof out, "%s!", s ? s : "");
              rep = wm_return (m); wm_args (rep, "s", out);
            }
          else if (!strcmp (m->member, "Len"))
            {
              char *s = wm_arg_str (m, 0);
              seen++;
              rep = wm_return (m); wm_args (rep, "u", (uint32_t) (s ? strlen (s) : 0));
            }
          else if (!strcmp (m->member, "Note"))
            {
              seen++;
            }
          else if (!strcmp (m->member, "Count")) { rep = wm_return (m); wm_args (rep, "u", (uint32_t) seen); }
          else if (!strcmp (m->member, "Info")) { rep = wm_return (m); wm_args (rep, "s", info); }
          else if (!strcmp (m->member, "Quit")) { rep = wm_return (m); wc_send (c, rep); wm_free (rep); return 0; }
          if (rep && !(m->flags & W_F_NOREPLY))
            {
              wc_send (c, rep);
            }
          wm_free (rep);
        }
      wm_free (m);
    }
}

/* ------------------------------------------------------------------ helpers */

static char exe[400];
static char dir1[300], dir2[300];

static void write_file (const char *dir, const char *file, const char *fmt, ...)
{
  char p[700]; va_list ap; FILE *f;
  snprintf (p, sizeof p, "%s/%s", dir, file);
  f = fopen (p, "w");
  if (!f) { fprintf (stderr, "cannot write %s\n", p); return; }
  va_start (ap, fmt); vfprintf (f, fmt, ap); va_end (ap);
  fclose (f);
}

/* a service file whose Exec runs this program in the given mode */
static void svc (const char *dir, const char *name, const char *mode, const char *delay, const char *arg)
{
  char file[200];
  snprintf (file, sizeof file, "%s.service", name);
  write_file (dir, file, "[D-BUS Service]\nName=%s\nExec=\"%s\" --service %s %s %s %s\n",
              name, exe, mode, name, delay, arg);
}

static int reply_pred (const wmsg *m, void *x)
{
  uint32_t *s = x;
  return (m->type == W_RETURN || m->type == W_ERROR) && m->has_reply_serial && m->reply_serial == *s;
}
/* the answer to the call with this serial, within ms */
static wmsg *answer (wconn *c, uint32_t serial, int ms)
{
  return wc_wait (c, reply_pred, &serial, ms);
}
static int is_err (const wmsg *r, const char *name)
{
  int ok = r && r->type == W_ERROR && r->errname && strcmp (r->errname, name) == 0;
  if (!ok)
    {
      tdump ("expected an error", r);
    }
  return ok;
}
static int is_u32 (const wmsg *r, uint32_t want)
{
  uint32_t v = 0;
  int ok = r && r->type == W_RETURN && wm_arg_u32 (r, 0, &v) && v == want;
  if (!ok)
    {
      tdump ("expected a u32", r);
    }
  return ok;
}
static int is_str (const wmsg *r, const char *want)
{
  char *s = r && r->type == W_RETURN ? wm_arg_str (r, 0) : NULL;
  int ok = s && strcmp (s, want) == 0;
  if (!ok)
    {
      tdump ("expected a string", r);
    }
  return ok;
}

static uint32_t start_by_name (wconn *c, const char *name)
{
  return wc_send (c, wm_bus ("StartServiceByName", "su", name, 0));
}
static uint32_t echo_call (wconn *c, const char *dest, const char *text, int flags)
{
  wmsg *m = wm_call (dest, "/", "org.t.Svc", "Echo");
  m->flags = flags; wm_args (m, "s", text);
  return wc_send (c, m);
}
static wmsg *svc_call (wconn *c, const char *dest, const char *member)
{
  wmsg *r = NULL;
  tcall (c, wm_call (dest, "/", "org.t.Svc", member), &r);
  return r;
}
static int info_has (wconn *c, const char *name, const char *needle)
{
  wmsg *r = svc_call (c, name, "Info"); char *s = r ? wm_arg_str (r, 0) : NULL; int ok = s && strstr (s, needle);
  if (!ok)
    {
      fprintf (stderr, "  Info of %s is %s, wanted %s\n", name, s ? s : "(none)", needle);
    }
  wm_free (r);
  return ok;
}
static uint32_t count_of (wconn *c, const char *name)
{
  wmsg *r = svc_call (c, name, "Count"); uint32_t v = 9999;
  if (r)
    {
      wm_arg_u32 (r, 0, &v);
    }
  wm_free (r);
  return v;
}
static int activatable (wconn *c, const char *name)
{
  wmsg *l = tok (c, wm_bus ("ListActivatableNames", "")); char *d = l ? wm_dump (l) : NULL, q[300]; int ok;
  snprintf (q, sizeof q, "\"%s\"", name);
  ok = d && strstr (d, q);
  free (d); wm_free (l);
  return ok;
}

/* ------------------------------------------------------------------- tests */

int main (int argc, char **argv)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  tdaemon *D; wconn *A, *B, *S; const char *dirs[3];
  uint32_t sleep_start = 0, sleep_call = 0;
  int t0;

  if (getenv ("MBT_NEVER_SET"))
    {
      NSLog (@"link anchor string, never printed");
    }
  if (argc >= 3 && !strcmp (argv[1], "--service"))
    {
      return service_main (argc, argv);
    }
  th_init ("t_Activation");
  {
    ssize_t n = readlink ("/proc/self/exe", exe, sizeof exe - 1);
    if (n <= 0) { fprintf (stderr, "SKIP: t_Activation needs /proc/self/exe\n"); return 0; }
    exe[n] = 0;
  }
  { char *a = th_mkdtemp (), *b = th_mkdtemp ();
    snprintf (dir1, sizeof dir1, "%s", a); snprintf (dir2, sizeof dir2, "%s", b); free (a); free (b); }

  /* services: the ones the tests start, and files that must be ignored */
  svc (dir1, "org.t.Act1", "serve", "0", "-");
  svc (dir1, "org.t.Act2", "serve", "400", "-");
  svc (dir1, "org.t.Act3", "serve", "0", "-");
  svc (dir1, "org.t.Act4", "serve", "600", "-");
  svc (dir1, "org.t.Info", "serve", "0", "\"a b\"");
  /* the reference daemon reads backslashes as desktop file escapes, so this is minibus only */
  if (!th_is_real ())
    {
      svc (dir1, "org.t.Quote", "serve", "0", "\"x\\\"y\\\\z\"");
    }
  svc (dir1, "org.t.Daemon", "daemonize", "200", "-");
  svc (dir1, "org.t.Exit1", "exit1", "0", "-");
  svc (dir1, "org.t.Exit1b", "exit1", "0", "-");
  svc (dir1, "org.t.Sleep", "sleep", "0", "-");
  svc (dir1, "org.t.Big", "serve", "1500", "-");
  svc (dir1, "org.t.Mem", "serve", "1500", "-");
  svc (dir1, "org.t.Dup", "exit1", "0", "-");
  svc (dir2, "org.t.Dup", "serve", "0", "-");
  svc (dir2, "org.t.Later", "serve", "0", "-");
  write_file (dir1, "org.t.Missing.service", "[D-BUS Service]\nName=org.t.Missing\nExec=/nonexistent/mbt-binary --x\n");
  write_file (dir1, "org.t.Systemd.service", "[D-BUS Service]\nName=org.t.Systemd\nExec=/bin/false\nSystemdService=mbt.service\nUser=root\n");
  write_file (dir1, "org.t.True.service", "[D-BUS Service]\nName=org.t.True\nExec=/bin/true\n");
  write_file (dir1, "org.t.NoExec.service", "[D-BUS Service]\nName=org.t.NoExec\n");
  write_file (dir1, "org.t.NoName.service", "[D-BUS Service]\nExec=/bin/true\n");
  write_file (dir1, "other.txt", "[D-BUS Service]\nName=org.t.NotAService\nExec=/bin/true\n");
  write_file (dir1, "org.t.OtherSection.service", "[Other]\nName=org.t.OtherSection\nExec=/bin/true\n");

  dirs[0] = dir1; dirs[1] = dir2; dirs[2] = NULL;
  D = th_start_svc (dirs, NULL);
  T (D != NULL, "daemon with two service directories starts");
  if (!D) { [pool release]; return 1; }
  A = th_client (D); B = th_client (D); S = th_client (D);
  T (A && B && S, "three clients connect");

  /* the slowest case runs in the background of everything else: a service
   * that never takes its name, asked for by StartServiceByName and by a call */
  sleep_start = start_by_name (S, "org.t.Sleep");
  sleep_call = echo_call (S, "org.t.Sleep", "never", 0);
  t0 = wire_ms ();

  /* --- ListActivatableNames */
  T (activatable (A, "org.freedesktop.DBus"), "ListActivatableNames lists the bus itself");
  T (activatable (A, "org.t.Act1") && activatable (A, "org.t.Later"), "... and the services of both directories");
  T (activatable (A, "org.t.True") && activatable (A, "org.t.Systemd"), "... also Exec=/bin/true and /bin/false, and a file with SystemdService= and User=");
  T (!activatable (A, "org.t.NoExec") && !activatable (A, "org.t.NoName"), "... not a file without Exec or without Name");
  T (!activatable (A, "org.t.NotAService") && !activatable (A, "org.t.OtherSection"), "... not a file that is not *.service, nor keys of another section");

  /* --- StartServiceByName */
  T (terr (A, wm_bus ("StartServiceByName", "su", "org.t.Absent", 0), E_SERVICE_UNKNOWN), "StartServiceByName of a name without service file: ServiceUnknown");
  T (terr (A, wm_bus ("StartServiceByName", "s", "org.t.Act1"), E_INVALID_ARGS), "StartServiceByName with one argument: InvalidArgs");
  /* the reference daemon answers ServiceUnknown here; minibus keeps InvalidArgs */
  if (!th_is_real ())
    {
      T (terr (A, wm_bus ("StartServiceByName", "su", "not a name", 0), E_INVALID_ARGS), "StartServiceByName of an invalid name: InvalidArgs");
    }
  { wmsg *r = NULL; tcall (A, wm_bus ("StartServiceByName", "su", "org.t.Act1", 0), &r);
    T (is_u32 (r, 1), "StartServiceByName starts the service: 1 once it owns the name"); wm_free (r); }
  T (wc_name_has_owner (A, "org.t.Act1") == 1, "the service owns its name");
  { wmsg *r = NULL; tcall (A, wm_bus ("StartServiceByName", "su", "org.t.Act1", 0), &r);
    T (is_u32 (r, 2), "StartServiceByName of a running service: 2 (already running)"); wm_free (r); }
  { uint32_t s = echo_call (B, "org.t.Act1", "hi", 0); wmsg *r = answer (B, s, 3000);
    T (is_str (r, "hi!"), "the started service answers calls"); wm_free (r); }

  /* --- what the service sees: environment, descriptors, quoting */
  { wmsg *r = NULL; uint32_t s;
    s = start_by_name (A, "org.t.Info"); r = answer (A, s, 5000); T (is_u32 (r, 1), "org.t.Info starts"); wm_free (r); }
  T (info_has (A, "org.t.Info", "fds=0 "), "the service inherits no descriptor above 2");
  T (info_has (A, "org.t.Info", "stdin=/dev/null "), "its standard input is /dev/null");
  T (info_has (A, "org.t.Info", "type=session "), "DBUS_STARTER_BUS_TYPE is session");
  { char want[400]; snprintf (want, sizeof want, "addr=unix:path=%s", D->sock);
    T (info_has (A, "org.t.Info", want), "DBUS_STARTER_ADDRESS is the address of the bus"); }
  T (info_has (A, "org.t.Info", "arg=a b"), "a quoted Exec word keeps its blank");
  if (!th_is_real ())
    {
      uint32_t s = start_by_name (A, "org.t.Quote"); wmsg *r = answer (A, s, 5000);
      T (is_u32 (r, 1), "org.t.Quote starts"); wm_free (r);
      T (info_has (A, "org.t.Quote", "arg=x\"y\\z"), "inside quotes a backslash escapes a quote and a backslash");
    }

  /* --- a call starts the service, and waits for it */
  { uint32_t s1, s2, s3; wmsg *r;
    wmsg *note = wm_call ("org.t.Act2", "/", "org.t.Svc", "Note");
    note->flags = W_F_NOREPLY;
    wc_send (A, note);
    s1 = echo_call (A, "org.t.Act2", "one", 0);
    s2 = echo_call (B, "org.t.Act2", "two", 0);
    s3 = echo_call (A, "org.t.Act2", "three", 0);
    T (wc_name_has_owner (S, "org.t.Act2") == 0, "the service of org.t.Act2 is still starting while the calls wait");
    r = answer (A, s1, 5000); T (is_str (r, "one!"), "a call to an unowned activatable name is answered once the service is up"); wm_free (r);
    r = answer (B, s2, 5000); T (is_str (r, "two!"), "... also one from another client"); wm_free (r);
    r = answer (A, s3, 5000); T (is_str (r, "three!"), "... and the third"); wm_free (r);
    T (count_of (A, "org.t.Act2") == 4, "the service saw all four calls, the one that expects no reply too"); }

  /* --- NO_AUTO_START */
  { uint32_t s = echo_call (A, "org.t.Act3", "x", W_F_NOAUTOSTART); wmsg *r = answer (A, s, 5000);
    T (is_err (r, E_NAME_HAS_NO_OWNER), "a call with NO_AUTO_START to an unowned activatable name: NameHasNoOwner"); wm_free (r); }
  T (wc_name_has_owner (A, "org.t.Act3") == 0, "... and it did not start the service");
  { wmsg *r = NULL; tcall (A, wm_bus ("StartServiceByName", "su", "org.t.Act3", 0), &r);
    T (is_u32 (r, 1), "StartServiceByName still starts it"); wm_free (r); }
  { uint32_t s = echo_call (A, "org.t.Absent", "x", 0); wmsg *r = answer (A, s, 5000);
    T (is_err (r, E_SERVICE_UNKNOWN), "a call to a name without service file: ServiceUnknown"); wm_free (r); }

  /* --- the sender goes away while the service starts */
  { wconn *G = th_client (D); uint32_t s;
    s = echo_call (G, "org.t.Act4", "ghost", 0); (void) s;
    wc_sync (G);
    wc_close (G);
    { wmsg *r = NULL; uint32_t st = start_by_name (A, "org.t.Act4"); r = answer (A, st, 5000);
      T (is_u32 (r, 1), "a service whose first caller left starts anyway"); wm_free (r); }
    T (count_of (A, "org.t.Act4") == 0, "... and it never gets the call of the caller that disconnected"); }

  /* --- a service that forks and lets the started process exit 0 */
  { uint32_t s = start_by_name (A, "org.t.Daemon"); wmsg *r = answer (A, s, 5000);
    T (is_u32 (r, 1), "a started process that exits 0 is no failure: the daemon it left behind takes the name"); wm_free (r); }

  /* --- the first directory wins */
  { uint32_t s = start_by_name (A, "org.t.Dup"); wmsg *r = answer (A, s, 5000);
    T (is_err (r, E_CHILD_EXITED), "a name in two directories uses the file of the first one"); wm_free (r); }
  { uint32_t s = start_by_name (A, "org.t.Later"); wmsg *r = answer (A, s, 5000);
    T (is_u32 (r, 1), "a service only in the second directory starts"); wm_free (r); }

  /* --- failures */
  { uint32_t s = start_by_name (A, "org.t.Exit1"); wmsg *r = answer (A, s, 5000);
    T (is_err (r, E_CHILD_EXITED), "StartServiceByName of a service that exits 1: Spawn.ChildExited"); wm_free (r); }
  { uint32_t s = echo_call (A, "org.t.Exit1b", "x", 0); wmsg *r = answer (A, s, 5000);
    T (is_err (r, E_CHILD_EXITED), "a call that waited for it: Spawn.ChildExited"); wm_free (r); }
  { wmsg *n = wm_call ("org.t.Exit1b", "/", "org.t.Svc", "Note"); uint32_t s;
    n->flags = W_F_NOREPLY; wc_send (A, n);
    s = echo_call (A, "org.t.Exit1b", "y", 0);
    { wmsg *r = answer (A, s, 5000); T (is_err (r, E_CHILD_EXITED), "a failed start answers the calls that expect an answer"); wm_free (r); }
    T (wc_silent (A, 300), "... and drops those that do not"); }
  { uint32_t s = start_by_name (A, "org.t.Missing"); wmsg *r = answer (A, s, 5000);
    T (is_err (r, E_EXEC_FAILED), "StartServiceByName with a binary that does not exist: Spawn.ExecFailed"); wm_free (r); }
  { uint32_t s = echo_call (A, "org.t.Missing", "x", 0); wmsg *r = answer (A, s, 5000);
    T (is_err (r, E_EXEC_FAILED), "a call that would start it: Spawn.ExecFailed"); wm_free (r); }
  T (th_healthy (D), "the daemon is healthy after the failures");

  /* --- minibus decides alone about User=, limits and its own caps */
  if (!th_is_real ())
    {
      struct passwd *pw = getpwuid (geteuid ());
      if (geteuid () != 0 && pw)
        {
          write_file (dir1, "org.t.UserSelf.service", "[D-BUS Service]\nName=org.t.UserSelf\nExec=\"%s\" --service serve org.t.UserSelf 0\nUser=%s\n", exe, pw->pw_name);
          write_file (dir1, "org.t.UserOther.service", "[D-BUS Service]\nName=org.t.UserOther\nExec=\"%s\" --service serve org.t.UserOther 0\nUser=root\n", exe);
        }
      { tdaemon *U = th_start_svc ((const char *[]) { dir1, NULL }, NULL); wconn *C = U ? th_client (U) : NULL;
        T (C != NULL, "a second daemon reads the directory again");
        if (C && geteuid () != 0)
          {
            uint32_t s = start_by_name (C, "org.t.UserSelf"); wmsg *r = answer (C, s, 5000);
            T (is_u32 (r, 1), "User= naming the current user starts the service"); wm_free (r);
            s = start_by_name (C, "org.t.UserOther"); r = answer (C, s, 5000);
            T (is_err (r, E_EXEC_FAILED), "User= naming another user without being root: Spawn.ExecFailed"); wm_free (r);
          }
        wc_close (C); th_stop (U); }
    }
  if (!th_is_real ())
    {
      /* 64 messages per name */
      uint32_t ser[70]; int limited = 0, answered = 0;
      for (int i = 0; i < 70; i++)
        {
          ser[i] = echo_call (A, "org.t.Mem", "m", 0);
        }
      for (int i = 0; i < 70; i++)
        {
          wmsg *r = answer (A, ser[i], 8000);
          if (r && r->type == W_ERROR && r->errname && !strcmp (r->errname, E_LIMITS))
            {
              limited++;
            }
          else if (r && r->type == W_RETURN)
            {
              answered++;
            }
          wm_free (r);
        }
      T (answered == 64 && limited == 6, "at most 64 calls wait for one service, the rest get LimitsExceeded (%d answered, %d refused)", answered, limited);
    }
  if (!th_is_real ())
    {
      /* 8 MiB per name */
      uint32_t ser[3]; int limited = 0, answered = 0; size_t big = 3 * 1024 * 1024; char *text = malloc (big + 1);
      memset (text, 'x', big); text[big] = 0;
      for (int i = 0; i < 3; i++)
        {
          wmsg *m = wm_call ("org.t.Big", "/", "org.t.Svc", "Len"); wm_args (m, "s", text);
          ser[i] = wc_send (A, m); wm_free (m);
        }
      for (int i = 0; i < 3; i++)
        {
          wmsg *r = answer (A, ser[i], 8000);
          if (r && r->type == W_ERROR && r->errname && !strcmp (r->errname, E_LIMITS))
            {
              limited++;
            }
          else if (r && r->type == W_RETURN)
            {
              answered++;
            }
          wm_free (r);
        }
      free (text);
      T (answered == 2 && limited == 1, "at most 8 MiB of calls wait for one service (%d answered, %d refused)", answered, limited);
    }
  if (!th_is_real ())
    {
      /* 64 starts at once: 70 services that never take their name */
      tdaemon *L; wconn *C; uint32_t ser[70]; int limited = 0;
      for (int i = 0; i < 70; i++)
        {
          char f[100];
          snprintf (f, sizeof f, "org.t.Many%d.service", i);
          write_file (dir2, f, "[D-BUS Service]\nName=org.t.Many%d\nExec=/bin/sleep 2\n", i);
        }
      L = th_start_svc ((const char *[]) { dir2, NULL }, NULL); C = L ? th_client (L) : NULL;
      T (C != NULL, "a daemon with many services starts");
      if (C)
        {
          for (int i = 0; i < 70; i++)
            {
              char n[60]; snprintf (n, sizeof n, "org.t.Many%d", i);
              ser[i] = start_by_name (C, n);
            }
          for (int i = 64; i < 70; i++)
            {
              wmsg *r = answer (C, ser[i], 5000);
              if (r && r->type == W_ERROR && r->errname && !strcmp (r->errname, E_LIMITS))
                {
                  limited++;
                }
              wm_free (r);
            }
          T (limited == 6, "at most 64 services start at once, the next ones get LimitsExceeded (%d)", limited);
        }
      wc_close (C); th_stop (L);
    }

  /* --- the slow one: nobody takes the name within 25 seconds */
  {
    wmsg *r = answer (S, sleep_start, 40000);
    T (is_err (r, E_TIMED_OUT), "StartServiceByName of a service that never takes its name: TimedOut after about 25 s (%d ms)", wire_ms () - t0);
    wm_free (r);
    r = answer (S, sleep_call, 5000);
    T (is_err (r, E_TIMED_OUT), "the call that waited for it: TimedOut too");
    wm_free (r);
    T (wire_ms () - t0 >= 24000, "... not before the time was up");
  }
  T (th_healthy (D), "daemon healthy at the end");

  wc_close (A); wc_close (B); wc_close (S);
  th_stop (D);
  th_rmtree (dir1); th_rmtree (dir2);
  [pool release];
  return 0;
}
