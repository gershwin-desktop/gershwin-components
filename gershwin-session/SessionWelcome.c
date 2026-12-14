/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#include "SessionWelcome.h"
#include "SessionOOM.h"

#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

#define WELCOME_MARKER "Library/Preferences/.SetupAssistantDone"

int GSSessionWelcomeMarker(const char *home, char *buf, size_t size)
{
  int n;

  if (home == NULL || *home == '\0')
    {
      return -1;
    }
  n = snprintf(buf, size, "%s/%s", home, WELCOME_MARKER);
  return (n < 0 || (size_t)n >= size) ? -1 : 0;
}

GSSessionWelcomeState GSSessionWelcomeCheck(const char *home, const char *program)
{
  char marker[4096];
  struct stat st;

  if (GSSessionWelcomeMarker(home, marker, sizeof(marker)) != 0
    || stat(marker, &st) == 0 || errno != ENOENT)
    {
      return GSSessionWelcomeNotWanted;
    }
  if (program == NULL || access(program, X_OK) != 0)
    {
      return GSSessionWelcomeMissing;
    }
  return GSSessionWelcomeStart;
}

int GSSessionWelcomeWanted(const char *home, const char *program)
{
  return GSSessionWelcomeCheck(home, program) == GSSessionWelcomeStart;
}

pid_t GSSessionStartWelcome(const char *program)
{
  int fds[2];
  pid_t middle;
  pid_t started = -1;
  int status;

  /* The grandchild's pid comes back through the pipe. */
  if (pipe(fds) != 0)
    {
      return -1;
    }
  middle = fork();
  if (middle < 0)
    {
      close(fds[0]);
      close(fds[1]);
      return -1;
    }
  if (middle == 0)
    {
      pid_t pid;

      close(fds[0]);
      pid = fork();
      if (pid == 0)
        {
          char *argv[4];

          close(fds[1]);
#if defined(__linux__)
          {
            /* Not part of the desktop's core: under memory pressure it
             * goes like any other app. */
            const char *adj = GSSessionOOMScoreAdjForApp(program);

            if (adj != NULL)
              {
                GSSessionWriteOOMScoreAdj("/proc/self/oom_score_adj", adj);
              }
          }
#endif
          argv[0] = (char *)program;
          argv[1] = "-SAStartedAtLogin";
          argv[2] = "YES";
          argv[3] = NULL;
          execv(program, argv);
          fprintf(stderr, "gershwin-session: %s: %s\n", program, strerror(errno));
          _exit(127);
        }
      if (write(fds[1], &pid, sizeof(pid)) != (ssize_t)sizeof(pid))
        {
          _exit(1);
        }
      /* Exiting at once hands the program to init, so this supervisor,
       * which waits only for the apps it supervises, leaves no zombie. */
      _exit(pid > 0 ? 0 : 1);
    }
  close(fds[1]);
  if (read(fds[0], &started, sizeof(started)) != (ssize_t)sizeof(started))
    {
      started = -1;
    }
  close(fds[0]);
  while (waitpid(middle, &status, 0) < 0 && errno == EINTR)
    {
    }
  return started > 0 ? started : -1;
}
