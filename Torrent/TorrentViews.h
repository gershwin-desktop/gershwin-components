/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <AppKit/AppKit.h>

/* The controls the windows are built from. */

NSTextField *TorrentLabel(NSString *text, NSRect frame);
NSTextField *TorrentField(NSRect frame);
NSButton *TorrentCheckBox(NSString *title, NSRect frame);
NSButton *TorrentRadioButton(NSString *title, NSRect frame);
NSButton *TorrentPushButton(NSString *title, NSRect frame, id target, SEL action);
NSPopUpButton *TorrentPopUp(NSRect frame, NSArray<NSString *> *titles);

/* Asks for a folder, starting at path; nil when canceled. */
NSString *TorrentChooseFolder(NSString *path);

/* A modal window around a content view with a Cancel and an accepting
 * button; YES when accepted. */
BOOL TorrentRunDialog(NSString *title, NSView *content, NSString *acceptTitle);
