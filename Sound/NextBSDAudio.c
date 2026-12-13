/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "NextBSDAudio.h"
#include "NextBSDSettingsHelperTypes.h"
#include "SoundAudiod.h"

#include <sys/ioctl.h>
#include <sys/wait.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <string.h>
#include <unistd.h>

#include <mach/mach.h>
#include <servers/bootstrap.h>
#include <virtual_oss.h>

#include "nbsettingshelperUser.h"

static int
NextBSDAudioSetSound(const char *name, int output)
{
  mach_port_t port = MACH_PORT_NULL;
  NBSHAuthForm form;
  NBSHSoundDevice device;
  kern_return_t kr;
  int status = NBSH_ERR_FAILED;

  if (strlen(name) >= sizeof(device))
    {
      return NBSH_ERR_INVALID;
    }
  /* launchd holds the port from boot and starts the helper on demand */
  if (bootstrap_look_up(bootstrap_port, NBSH_SERVICE_NAME, &port)
      != KERN_SUCCESS)
    {
      return NextBSDAudioHelperUnavailable;
    }
  /* the helper takes an all-zero form for now */
  memset(form, 0, sizeof(form));
  memset(device, 0, sizeof(device));
  strlcpy(device, name, sizeof(device));
  if (output)
    {
      kr = nbsh_set_sound_output(port, form, device, &status);
    }
  else
    {
      kr = nbsh_set_sound_input(port, form, device, &status);
    }
  (void)mach_port_deallocate(mach_task_self(), port);
  if (kr != KERN_SUCCESS)
    {
      return NextBSDAudioHelperUnavailable;
    }
  return status;
}

int
NextBSDAudioSetOutput(const char *name)
{
  return NextBSDAudioSetSound(name, 1);
}

int
NextBSDAudioSetInput(const char *name)
{
  return NextBSDAudioSetSound(name, 0);
}

const char *
NextBSDAudioStatusString(int status)
{
  switch (status)
    {
    case NBSH_OK:
      return "no error";
    case NBSH_ERR_NOT_CONSOLE:
      return "only the user logged in at the computer may change it";
    case NBSH_ERR_DENIED:
    case NBSH_ERR_NOT_ADMIN:
      return "this user may not change it";
    case NBSH_ERR_AUTH_NEEDED:
    case NBSH_ERR_AUTH_FAILED:
      return "the change needs an administrator's authorization";
    case NBSH_ERR_UNKNOWN_RIGHT:
      return "this system's SettingsHelper does not know the sound right";
    case NBSH_ERR_INVALID:
      return "the device name was refused";
    case NBSH_ERR_UNSUPPORTED:
      return "this system's SettingsHelper cannot change sound devices";
    case NextBSDAudioHelperUnavailable:
      return "SettingsHelper (org.nextbsd.SettingsHelper) is not running";
    default:
      return "SettingsHelper could not make the change";
    }
}

/*
 * A virtual_oss's control device lists its devices and their channels;
 * GET_DEV_INFO fails past the last one. Every channel of every device gets
 * the change, or with change NULL the first one is read into *first.
 */
static int
NextBSDAudioEachChannelWork(const char *ctl,
                        void (*change)(struct virtual_oss_io_info *, int,
                                       int),
                        int output, int arg,
                        struct virtual_oss_io_info *first)
{
  struct virtual_oss_io_info info;
  int fd, number, channel, seen = 0;

  if ((fd = open(ctl, O_RDWR | O_CLOEXEC)) < 0)
    {
      return -1;
    }
  for (number = 0; number < 64; number++)
    {
      for (channel = 0; channel < 64; channel++)
        {
          memset(&info, 0, sizeof(info));
          info.number = number;
          info.channel = channel;
          if (ioctl(fd, VIRTUAL_OSS_GET_DEV_INFO, &info) != 0)
            {
              break;
            }
          if (change == NULL)
            {
              *first = info;
              close(fd);
              return 0;
            }
          change(&info, output, arg);
          if (ioctl(fd, VIRTUAL_OSS_SET_DEV_INFO, &info) != 0)
            {
              int saved = errno;

              close(fd);
              errno = saved;
              return -1;
            }
          seen++;
        }
      if (channel == 0)
        {
          break;
        }
    }
  close(fd);
  if (seen == 0)
    {
      errno = ENODEV;
      return -1;
    }
  return 0;
}

/*
 * A virtual_oss answers its control device from the loop that moves its
 * sound. bluetoothd's mixer for a headset that went away sits in connect(2)
 * until the headset is back, and an open or ioctl of its devices waits that
 * long and cannot be interrupted (cuse(3) hands a signal to the server).
 * So the calls are made in a child process that only makes system calls,
 * and waited for NextBSDAudioTimeoutMS at most. A child that does not answer
 * is left to finish when the virtual_oss does; its control device counts as
 * busy until then, so the pane never hangs on it.
 */
#define NextBSDAudioTimeoutMS 400
#define NextBSDAudioMaxStuck 8

static char NextBSDAudioStuckCtl[NextBSDAudioMaxStuck][64];
static pid_t NextBSDAudioStuckPid[NextBSDAudioMaxStuck];

struct NextBSDAudioAnswer
{
  int result;
  int error;
  struct virtual_oss_io_info first;
};

static int
NextBSDAudioIsStuck(const char *ctl)
{
  int i, stuck = 0;

  for (i = 0; i < NextBSDAudioMaxStuck; i++)
    {
      if (NextBSDAudioStuckPid[i] <= 0)
        {
          continue;
        }
      /* gone (or already reaped by someone else's SIGCHLD handler) */
      if (waitpid(NextBSDAudioStuckPid[i], NULL, WNOHANG) != 0)
        {
          NextBSDAudioStuckPid[i] = 0;
          continue;
        }
      if (strcmp(NextBSDAudioStuckCtl[i], ctl) == 0)
        {
          stuck = 1;
        }
    }
  return stuck;
}

static void
NextBSDAudioLeaveStuck(const char *ctl, pid_t pid)
{
  int i;

  for (i = 0; i < NextBSDAudioMaxStuck; i++)
    {
      if (NextBSDAudioStuckPid[i] <= 0)
        {
          strlcpy(NextBSDAudioStuckCtl[i], ctl,
                  sizeof(NextBSDAudioStuckCtl[i]));
          NextBSDAudioStuckPid[i] = pid;
          return;
        }
    }
}

static int
NextBSDAudioEachChannel(const char *ctl,
                        void (*change)(struct virtual_oss_io_info *, int,
                                       int),
                        int output, int arg,
                        struct virtual_oss_io_info *first)
{
  struct NextBSDAudioAnswer answer;
  struct pollfd pfd;
  int fds[2], ready;
  ssize_t n;
  pid_t pid;

  if (NextBSDAudioIsStuck(ctl))
    {
      errno = EBUSY;
      return -1;
    }
  if (pipe2(fds, O_CLOEXEC) != 0)
    {
      return -1;
    }
  pid = fork();
  if (pid < 0)
    {
      int saved = errno;

      close(fds[0]);
      close(fds[1]);
      errno = saved;
      return -1;
    }
  if (pid == 0)
    {
      /* only system calls here: another thread may have held a lock of
         the allocator when the process forked */
      memset(&answer, 0, sizeof(answer));
      answer.result = NextBSDAudioEachChannelWork(ctl, change, output, arg,
                                                  &answer.first);
      answer.error = errno;
      (void)write(fds[1], &answer, sizeof(answer));
      _exit(0);
    }
  close(fds[1]);
  pfd.fd = fds[0];
  pfd.events = POLLIN;
  do
    {
      ready = poll(&pfd, 1, NextBSDAudioTimeoutMS);
    }
  while (ready < 0 && errno == EINTR);
  if (ready <= 0)
    {
      close(fds[0]);
      NextBSDAudioLeaveStuck(ctl, pid);
      errno = EBUSY;
      return -1;
    }
  n = read(fds[0], &answer, sizeof(answer));
  close(fds[0]);
  while (waitpid(pid, NULL, 0) < 0 && errno == EINTR)
    {
    }
  if (n != (ssize_t)sizeof(answer))
    {
      errno = EIO;
      return -1;
    }
  if (answer.result != 0)
    {
      errno = answer.error;
      return -1;
    }
  if (first != NULL)
    {
      *first = answer.first;
    }
  return 0;
}

static void
NextBSDAudioChangeAmp(struct virtual_oss_io_info *info, int output, int shift)
{
  if (output)
    {
      info->tx_amp = shift;
    }
  else
    {
      info->rx_amp = shift;
    }
}

static void
NextBSDAudioChangeMute(struct virtual_oss_io_info *info, int output,
                       int muted)
{
  if (output)
    {
      info->tx_mute = muted;
    }
  else
    {
      info->rx_mute = muted;
    }
}

int
NextBSDAudioVirtualGet(const char *ctl, int output, int *volume, int *muted)
{
  struct virtual_oss_io_info info;

  if (NextBSDAudioEachChannel(ctl, NULL, output, 0, &info) != 0)
    {
      return -1;
    }
  *volume = SoundAudiodVolumeForShift(output ? info.tx_amp : info.rx_amp);
  *muted = (output ? info.tx_mute : info.rx_mute) != 0;
  return 0;
}

int
NextBSDAudioVirtualSetVolume(const char *ctl, int output, int volume)
{
  return NextBSDAudioEachChannel(ctl, NextBSDAudioChangeAmp, output,
                                 SoundAudiodShiftForVolume(volume), NULL);
}

int
NextBSDAudioVirtualSetMuted(const char *ctl, int output, int muted)
{
  return NextBSDAudioEachChannel(ctl, NextBSDAudioChangeMute, output,
                                 muted ? 1 : 0, NULL);
}
