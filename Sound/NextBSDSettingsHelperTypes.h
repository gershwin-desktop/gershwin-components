/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * The C types of the SettingsHelper routines NextBSDSettingsHelper.defs
 * declares. Their sizes are the wire format of NextBSD's settingshelper.defs
 * (nextbsd/apps-settings Frameworks/NBSettings/mig) and must not change.
 */
#ifndef NEXTBSD_SETTINGS_HELPER_TYPES_H
#define NEXTBSD_SETTINGS_HELPER_TYPES_H

#define NBSH_SERVICE_NAME "org.nextbsd.SettingsHelper"
#define NBSH_SOUND_RIGHT "org.nextbsd.settings.sound"

typedef char NBSHRightName[128];
typedef char NBSHUserName[256];
typedef char NBSHAuthForm[32];
typedef char NBSHSoundDevice[256];

/* the statuses the routines answer, settingshelper_types.h's SH_* */
enum
{
  NBSH_OK = 0,
  NBSH_ERR_NOT_CONSOLE = 1,
  NBSH_ERR_DENIED = 2,
  NBSH_ERR_AUTH_NEEDED = 3,
  NBSH_ERR_AUTH_FAILED = 4,
  NBSH_ERR_NOT_ADMIN = 5,
  NBSH_ERR_UNKNOWN_RIGHT = 6,
  NBSH_ERR_INVALID = 7,
  NBSH_ERR_UNSUPPORTED = 8,
  NBSH_ERR_FAILED = 9
};

#endif
