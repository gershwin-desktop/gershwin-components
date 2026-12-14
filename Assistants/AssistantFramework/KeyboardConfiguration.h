/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
/* The keyboard layout and language detection and the system files they are
 * saved to, shared by LoginWindow and the assistant framework so that both
 * detect the same layout on every system.  LoginWindow compiles this source
 * itself, without ARC; the framework compiles it with ARC. */
#ifndef _KEYBOARD_CONFIGURATION_H_
#define _KEYBOARD_CONFIGURATION_H_
#import <Foundation/Foundation.h>
#include <pwd.h>

/* The strings point into static storage or the environment and stay valid
 * until the next KeyboardConfigurationDetect(). */
typedef struct {
    const char *layout;   /* never NULL, "us" when no source names one */
    const char *variant;  /* "" for none */
    const char *options;  /* "" for none */
    const char *language; /* a locale such as de_DE.UTF-8, or NULL */
} KeyboardDetection;

/* Receives each piece of text the functions below log, as context says. */
typedef void (*KeyboardConfigurationLogFunction)(NSString *text, void *context);

/* NULL discards the log, which is the default. */
void KeyboardConfigurationSetLogFunction(KeyboardConfigurationLogFunction function,
                                         void *context);

/* A log function that appends to the NSMutableString passed as context. */
void KeyboardConfigurationLogToString(NSString *text, void *string);

/* Tries every source in turn (keyboard files, EFI, the Raspberry Pi keyboard
 * and device tree, login.conf, XKB_DEFAULT_*, rc.conf); model only appears
 * in the log. */
void KeyboardConfigurationDetect(const struct passwd *pwd,
                                 NSString *model,
                                 KeyboardDetection *result);

/* nil on success, else why a file could not be written.  Without replace an
 * existing file is left alone, so a configured system keeps its layout. */
NSString *KeyboardConfigurationWrite(const char *layout,
                                     const char *variant,
                                     const char *options,
                                     BOOL replace);

void KeyboardConfigurationWriteLocale(const char *lang);

BOOL KeyboardConfigurationApplyToXServer(const char *layout,
                                         const char *variant,
                                         const char *options);

/* Layout code -> locale for every layout whose language is inferred. */
NSDictionary *KeyboardConfigurationLocalesByLayout(void);

#endif
