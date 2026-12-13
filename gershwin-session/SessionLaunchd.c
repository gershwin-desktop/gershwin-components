/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#include <sys/types.h>
#include <sys/wait.h>
#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <launch.h>

#include "SessionLaunchd.h"

#define LAUNCHCTL "/bin/launchctl"

/* launch_priv.h is not installed; these are what launchctl setenv sends */
#define LAUNCH_KEY_SETUSERENVIRONMENT "SetUserEnvironment"

/* liblaunch has the session switch, but only in vproc_priv.h, which is not
 * installed either */
typedef void *vproc_err_t;
extern vproc_err_t _vprocmgr_switch_to_session(const char *target_session,
                                               unsigned int flags);

int GSSessionLaunchdEnterAquaSession(void)
{
  return _vprocmgr_switch_to_session("Aqua", 0) == NULL ? 0 : -1;
}

/* Sends msg, frees it, and answers 0 when launchd replied with success. */
static int sendForErrno(launch_data_t msg)
{
  launch_data_t resp = launch_msg(msg);
  int err;

  launch_data_free(msg);
  if (resp == NULL)
    {
      return -1;                      /* launch_msg() set errno */
    }
  err = launch_data_get_type(resp) == LAUNCH_DATA_ERRNO
    ? launch_data_get_errno(resp) : EINVAL;
  launch_data_free(resp);
  if (err != 0)
    {
      errno = err;
      return -1;
    }
  return 0;
}

int GSSessionLaunchdSetUserEnvironment(char *const envp[])
{
  launch_data_t vars = launch_data_alloc(LAUNCH_DATA_DICTIONARY);
  launch_data_t msg = launch_data_alloc(LAUNCH_DATA_DICTIONARY);
  int i;

  for (i = 0; envp[i] != NULL; i++)
    {
      const char *eq = strchr(envp[i], '=');
      char name[256];
      size_t n;

      if (eq == NULL)
        {
          continue;
        }
      n = (size_t)(eq - envp[i]);
      if (n == 0 || n >= sizeof(name))
        {
          continue;
        }
      memcpy(name, envp[i], n);
      name[n] = '\0';
      launch_data_dict_insert(vars, launch_data_new_string(eq + 1), name);
    }
  launch_data_dict_insert(msg, vars, LAUNCH_KEY_SETUSERENVIRONMENT);
  return sendForErrno(msg);
}

int GSSessionLaunchdLoad(const char *path)
{
  pid_t pid = fork();
  int status;

  if (pid < 0)
    {
      return -1;
    }
  if (pid == 0)
    {
      execl(LAUNCHCTL, LAUNCHCTL, "load", "-F", "-S", "Aqua", path, (char *)NULL);
      fprintf(stderr, "gershwin-session: %s: %s\n", LAUNCHCTL, strerror(errno));
      _exit(127);
    }
  while (waitpid(pid, &status, 0) < 0)
    {
      if (errno != EINTR)
        {
          return -1;
        }
    }
  return (WIFEXITED(status) && WEXITSTATUS(status) == 0) ? 0 : -1;
}

pid_t GSSessionLaunchdJobPID(const char *label)
{
  launch_data_t msg = launch_data_alloc(LAUNCH_DATA_DICTIONARY);
  launch_data_t resp, pid;
  pid_t result = -1;

  launch_data_dict_insert(msg, launch_data_new_string(label), LAUNCH_KEY_GETJOB);
  resp = launch_msg(msg);
  launch_data_free(msg);
  if (resp == NULL)
    {
      return -1;
    }
  if (launch_data_get_type(resp) == LAUNCH_DATA_DICTIONARY)
    {
      pid = launch_data_dict_lookup(resp, LAUNCH_JOBKEY_PID);
      result = (pid != NULL && launch_data_get_type(pid) == LAUNCH_DATA_INTEGER)
        ? (pid_t)launch_data_get_integer(pid) : 0;
    }
  launch_data_free(resp);
  return result;
}

int GSSessionLaunchdRemove(const char *label)
{
  launch_data_t msg = launch_data_alloc(LAUNCH_DATA_DICTIONARY);

  launch_data_dict_insert(msg, launch_data_new_string(label), LAUNCH_KEY_REMOVEJOB);
  return sendForErrno(msg);
}
