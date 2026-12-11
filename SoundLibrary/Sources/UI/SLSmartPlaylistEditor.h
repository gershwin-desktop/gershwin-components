/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLSmartPlaylistEditor_h
#define SLSmartPlaylistEditor_h

#import <AppKit/AppKit.h>

@class SLSmartRules;

typedef void (^SLSmartPlaylistCompletion)(SLSmartRules *rules, NSString *name);

/**
 * The window that makes or changes the rules of a smart playlist: rules
 * that each pick a field, a comparison and a value, all or any of which
 * must match, an optional limit, and live updating.
 */
@interface SLSmartPlaylistEditor : NSObject

/// Shows the editor in front of the window; completion receives the new
/// rules and name, or nil when the user cancels.  rules nil starts afresh.
- (void)editRules:(SLSmartRules *)rules name:(NSString *)name
         inWindow:(NSWindow *)window completion:(SLSmartPlaylistCompletion)completion;

@end

#endif /* SLSmartPlaylistEditor_h */
