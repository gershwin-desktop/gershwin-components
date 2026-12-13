/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * gershwin-sound-device output|input <name>
 *
 * Asks NextBSD's SettingsHelper (org.nextbsd.SettingsHelper) to make <name>
 * audiod's output or input (SoundAudiod.h names devices as audiod does).
 * The exit status is SettingsHelper's (NextBSDSettingsHelperTypes.h), or
 * NextBSDAudioHelperUnavailable when it cannot be reached, or 64 for a
 * wrong call.
 *
 * This is a process of its own because NextBSD's Mach client libraries
 * (liblaunch) bring NextBSD's libdispatch with them, which must not run
 * next to GNUstep's libdispatch in the settings app: the two fight over
 * the same kqueue registrations ("BUG in libdispatch client: kevent add").
 * SettingsHelper accepts the tool as the console user's, since it descends
 * from the settings app in the console session.
 */

#include "NextBSDAudio.h"
#include "NextBSDSettingsHelperTypes.h"

#include <stdio.h>
#include <string.h>

#include <mach/mach.h>
#include <servers/bootstrap.h>

#include "nbsettingshelperUser.h"

#define NextBSDSoundDeviceUsage 64

static int
NextBSDSoundDeviceSet(const char *name, int output)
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
main(int argc, char **argv)
{
  int output;

  if (argc != 3 || (strcmp(argv[1], "output") != 0
                    && strcmp(argv[1], "input") != 0))
    {
      fprintf(stderr, "usage: %s output|input <audiod device name>\n",
              argv[0]);
      return NextBSDSoundDeviceUsage;
    }
  output = strcmp(argv[1], "output") == 0;
  return NextBSDSoundDeviceSet(argv[2], output);
}
