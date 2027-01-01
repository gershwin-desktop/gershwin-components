/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import <AppKit/AppKit.h>

@class TorrentItem;
@protocol TorrentSession;

/* Where the program connects to. */
@interface TorrentRemote : NSObject
@property (nonatomic, assign) BOOL remote;
@property (nonatomic, copy) NSString *host;
@property (nonatomic, assign) NSInteger port;
@property (nonatomic, assign) BOOL authentication;
@property (nonatomic, copy) NSString *username;
@property (nonatomic, copy) NSString *password;

/* As stored in the defaults. */
+ (TorrentRemote *)storedRemote;
- (void)store;
@end

/* The short questions of Transmission-Qt's dialogs. */
@interface TorrentPrompts : NSObject

/* nil when canceled. */
+ (NSString *)askForURLWithDefault: (NSString *)address;

/* Set Torrent Location; nil when canceled. */
+ (NSString *)askForLocationWithDefault: (NSString *)directory
                                session: (id<TorrentSession>)session
                               moveData: (BOOL *)move;

+ (BOOL)confirmRemovalOf: (NSArray<TorrentItem *> *)items deletingData: (BOOL)deleteData;

/* Change Session; nil when canceled. */
+ (TorrentRemote *)askForSessionStartingWith: (TorrentRemote *)current;

@end
