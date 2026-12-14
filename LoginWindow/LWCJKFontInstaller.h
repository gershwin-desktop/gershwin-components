/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import <Foundation/Foundation.h>

#include <pwd.h>

/* Body of "LoginWindow --install-cjk-font <locale> [user]": downloads,
 * verifies and installs the Sarasa Gothic font for a Chinese, Japanese or
 * Korean locale unless fontconfig already covers the language, then makes
 * it the user's font (LWRunCJKFontDefaultsHelper). Runs as root, touches
 * no display. licensePath is the font's OFL text, installed next to it.
 * Returns the process exit status. */
int LWInstallCJKFont(NSString *locale, NSString *licensePath, NSString *user);

/* Body of "LoginWindow --set-cjk-font-defaults <locale>", run as the user:
 * once the locale's Sarasa font is installed, writes the font defaults of
 * LWCJKFontDefaultsForLocale() into the user's NSGlobalDomain. Returns the
 * process exit status. */
int LWSetCJKFontDefaults(NSString *locale);

/* Runs "--set-cjk-font-defaults" in a new process and waits for it: as
 * user when given (from root), else as the calling process with its
 * environment (the session's child, already the user). A fresh process,
 * because the caller's NSUserDefaults belong to whoever started it. */
void LWRunCJKFontDefaultsHelper(NSString *locale, const struct passwd *user);
