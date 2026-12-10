/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#ifndef _KEYBOARD_MANAGER_H_
#define _KEYBOARD_MANAGER_H_
#import <Foundation/Foundation.h>
#include <pwd.h>
@interface KeyboardManager : NSObject
{
    NSString *_layout;
    NSString *_variant;
    NSString *_options;
    NSString *_model;
    NSString *_language;
    NSString *_lastError;
    NSString *_detectionLog;
    BOOL _layoutChosen;
}
@property (readonly, copy) NSString *layout;
@property (readonly, copy) NSString *variant;
@property (readonly, copy) NSString *options;
@property (readonly, copy) NSString *model;
@property (readonly, copy) NSString *language;
@property (readonly, copy) NSString *lastError;
@property (readonly, copy) NSString *detectionLog;
- (id)init;
- (BOOL)detectKeyboardWithPasswd:(const struct passwd *)pwd;
- (BOOL)persistConfiguration;
- (BOOL)persistLanguage;
- (BOOL)applyLanguage;
- (BOOL)applyToXServer;
/* Records a layout the user picked, so that persistConfiguration saves it
 * in place of a detected one, replacing the saved files. */
- (void)chooseLayout:(NSString *)layout variant:(NSString *)variant;
/* Puts the layout on the X server and, when that worked, records it as
 * with chooseLayout:variant:. */
- (BOOL)applyLayout:(NSString *)layout variant:(NSString *)variant;
- (BOOL)applyUserLanguage:(NSString *)localeString;
- (BOOL)setupWithPasswd:(const struct passwd *)pwd;
- (NSDictionary *)suggestedRegionFromLayout:(NSString *)layout;
- (NSString *)suggestedTimezoneFromLayout:(NSString *)layout;
/* Layout code -> locale (such as de_DE.UTF-8) for every layout whose
 * language the login window infers from it. */
+ (NSDictionary *)localesByLayout;
/* The command line that saves a chosen layout for the computer, through
 * sudo unless asRoot.  It runs the application itself again, whose main()
 * must hand its arguments to KeyboardManagerSaveLayoutMain first: the
 * files need root, the assistant usually is not. */
+ (NSArray *)commandSavingLayout:(NSString *)layout
                         variant:(NSString *)variant
                          asRoot:(BOOL)asRoot;
@end

extern NSString *const KeyboardManagerSaveLayoutArgument;

/* Returns -1 unless the arguments are those of commandSavingLayout:...;
 * then saves the layout and returns the exit status, after writing the
 * reason for a failure to stderr. */
int KeyboardManagerSaveLayoutMain(int argc, const char **argv);
#endif
