/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The reasons a notification goes away, as the Desktop Notifications
   specification numbers them: the client that sent it is told which. */
enum {
    GWNotificationClosedExpired = 1,
    GWNotificationClosedDismissed = 2,
    GWNotificationClosedByCall = 3,
    GWNotificationClosedUndefined = 4
};

enum {
    GWNotificationUrgencyLow = 0,
    GWNotificationUrgencyNormal = 1,
    GWNotificationUrgencyCritical = 2
};

/** One notification as a client sent it. */
@interface GWNotification : NSObject

@property (nonatomic, assign) uint32_t identifier;
@property (nonatomic, copy) NSString *appName;
@property (nonatomic, copy) NSString *appIcon;
@property (nonatomic, copy) NSString *summary;
@property (nonatomic, copy) NSString *body;
/** Alternating action key and label, as on the wire. */
@property (nonatomic, copy) NSArray<NSString *> *actions;
@property (nonatomic, assign) NSInteger urgency;
/** Milliseconds; -1 leaves the choice to the server, 0 never expires. */
@property (nonatomic, assign) NSInteger timeoutMs;
/** The raw image-data hint: width, height, rowstride, hasAlpha, bitsPerSample,
    channels (numbers) and data (NSData); nil when the client sent none. */
@property (nonatomic, copy) NSDictionary *imageData;
@property (nonatomic, copy) NSString *imagePath;
@property (nonatomic, strong) NSDate *date;
/** The process that sent it, 0 when the bus did not say. */
@property (nonatomic, assign) int senderPid;
/** The desktop-entry hint: the name of the sender's .desktop file. */
@property (nonatomic, copy) NSString *desktopEntry;
/** What the presenter made of the icon hints, an NSImage; nil when the
    sender gave none that could be found. */
@property (nonatomic, strong) id icon;

/** YES when the client offered an action keyed "default", which is what a
    click on the notification itself should invoke. */
- (BOOL)hasDefaultAction;

@end

@class GWNotificationCenter;

@protocol GWNotificationCenterDelegate <NSObject>
/** Called when a notification becomes visible, or changes while visible. */
- (void)notificationCenter:(GWNotificationCenter *)center didShow:(GWNotification *)notification;
/** Called once a notification is gone, whether it was visible, waiting or
    suppressed. */
- (void)notificationCenter:(GWNotificationCenter *)center
                  didClose:(GWNotification *)notification
                    reason:(uint32_t)reason;
- (void)notificationCenter:(GWNotificationCenter *)center
           didInvokeAction:(NSString *)actionKey
           forNotification:(GWNotification *)notification;
@end

/**
 * What is on screen, what waits for room, and what was shown lately.  No
 * windows and no bus in here, so that the rules can be tested alone.
 *
 * Everything except -allocateIdentifierReplacing: belongs to the main
 * thread; that one is called by the thread that answers the bus, because
 * the reply to a Notify call carries the identifier.
 */
@interface GWNotificationCenter : NSObject

@property (nonatomic, weak) id<GWNotificationCenterDelegate> delegate;
/** While on, notifications go to the history without being shown, except
    critical ones. */
@property (nonatomic, assign) BOOL doNotDisturb;
/** While off, which is the default, a notification stays until the user
    clicks it, whatever timeout its sender gave; while on, it goes away on
    its own after that timeout. */
@property (nonatomic, assign) BOOL hidesAutomatically;
/** How many are shown at once; the rest wait their turn. */
@property (nonatomic, assign) NSUInteger maxVisible;
@property (nonatomic, assign) NSUInteger historyLimit;

/** The identifier a Notify call is answered with: replacesId when it is
    not 0, otherwise a fresh one.  Safe to call from any thread. */
- (uint32_t)allocateIdentifierReplacing:(uint32_t)replacesId;

- (void)post:(GWNotification *)notification;
- (BOOL)closeIdentifier:(uint32_t)identifier reason:(uint32_t)reason;
/** Tells the client, then closes the notification as dismissed. */
- (BOOL)invokeAction:(NSString *)actionKey identifier:(uint32_t)identifier;

/** Oldest first. */
- (NSArray<GWNotification *> *)visible;
/** Newest first, closed ones included. */
- (NSArray<GWNotification *> *)history;
- (void)clearHistory;

/** Seconds until the notification should expire, 0 when it stays until it
    is dismissed: all of them do unless hidesAutomatically is on, and a
    critical one always does.  A client's own timeout is honored over the
    default. */
- (NSTimeInterval)expiryIntervalForNotification:(GWNotification *)notification;

/** The timeout alone, ignoring hidesAutomatically. */
+ (NSTimeInterval)expiryIntervalForNotification:(GWNotification *)notification;

@end
