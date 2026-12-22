/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PlayerResumeStore.h"

#include <math.h>

const float PlayerResumeMinimumSpeed = 0.5f;
const float PlayerResumeMaximumSpeed = 3.0f;
const NSTimeInterval PlayerResumeDefaultRewind = 5.0;
const NSTimeInterval PlayerResumeDefaultRewindAfterPause = 60.0;

static NSString *const kVersionKey = @"version";
static NSString *const kItemsKey = @"items";
static NSString *const kPositionKey = @"position";
static NSString *const kDateKey = @"date";
static NSString *const kSpeedKey = @"speed";
static NSString *const kBookmarksKey = @"bookmarks";
static NSString *const kTimeKey = @"time";
static NSString *const kNoteKey = @"note";
static NSString *const kCreatedKey = @"created";
static NSString *const kIdentifierKey = @"identifier";

NSTimeInterval PlayerResumeTimeAfterPause(NSTimeInterval position, NSTimeInterval paused,
                                          NSTimeInterval rewind, NSTimeInterval threshold)
{
    if (!(position > 0)) {
        return 0;
    }
    if (paused > threshold && rewind > 0) {
        position -= rewind;
    }
    return position > 0 ? position : 0;
}

static BOOL isNumber(id value)
{
    return [value isKindOfClass:[NSNumber class]];
}

@interface PlayerBookmark ()
- (instancetype)initWithTime:(NSTimeInterval)time note:(NSString *)note
                     created:(NSDate *)created identifier:(NSString *)identifier;
@end

@implementation PlayerBookmark

@synthesize time = _time;
@synthesize note = _note;
@synthesize created = _created;
@synthesize identifier = _identifier;

- (instancetype)initWithTime:(NSTimeInterval)time note:(NSString *)note
                     created:(NSDate *)created identifier:(NSString *)identifier
{
    self = [super init];
    if (self) {
        _time = time > 0 ? time : 0;
        _note = [note copy] ?: @"";
        _created = [created retain];
        _identifier = [identifier copy];
    }
    return self;
}

- (void)dealloc
{
    [_note release];
    [_created release];
    [_identifier release];
    [super dealloc];
}

- (NSDictionary *)propertyList
{
    NSMutableDictionary *plist = [NSMutableDictionary dictionary];
    [plist setObject:@(_time) forKey:kTimeKey];
    [plist setObject:_note forKey:kNoteKey];
    [plist setObject:_identifier forKey:kIdentifierKey];
    if (_created) {
        [plist setObject:_created forKey:kCreatedKey];
    }
    return plist;
}

// A file written by hand or by an older Player may hold anything
+ (instancetype)bookmarkWithPropertyList:(id)plist
{
    if (![plist isKindOfClass:[NSDictionary class]] || !isNumber([plist objectForKey:kTimeKey])) {
        return nil;
    }
    id note = [plist objectForKey:kNoteKey];
    id created = [plist objectForKey:kCreatedKey];
    id identifier = [plist objectForKey:kIdentifierKey];
    return [[[self alloc] initWithTime:[[plist objectForKey:kTimeKey] doubleValue]
                                  note:[note isKindOfClass:[NSString class]] ? note : nil
                               created:[created isKindOfClass:[NSDate class]] ? created : nil
                            identifier:[identifier isKindOfClass:[NSString class]] ? identifier : nil]
        autorelease];
}

@end

@implementation PlayerResumeStore

@synthesize path = _path;
@synthesize rewindSeconds = _rewindSeconds;
@synthesize rewindAfterPause = _rewindAfterPause;

+ (NSString *)defaultPath
{
    NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,
                                                        NSUserDomainMask, YES);
    NSString *base = [dirs count] > 0 ? [dirs objectAtIndex:0]
        : [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support"];
    return [[base stringByAppendingPathComponent:@"Player"]
        stringByAppendingPathComponent:@"Playback Memory.plist"];
}

+ (instancetype)sharedStore
{
    static PlayerResumeStore *shared = nil;
    if (shared == nil) {
        shared = [[self alloc] initWithPath:[self defaultPath]];
    }
    return shared;
}

+ (float)clampedSpeed:(float)speed
{
    if (isnan(speed)) {
        return 1.0f;
    }
    return MAX(PlayerResumeMinimumSpeed, MIN(PlayerResumeMaximumSpeed, speed));
}

- (instancetype)initWithPath:(NSString *)path
{
    self = [super init];
    if (self) {
        _path = [path copy];
        _items = [[NSMutableDictionary alloc] init];
        _rewindSeconds = PlayerResumeDefaultRewind;
        _rewindAfterPause = PlayerResumeDefaultRewindAfterPause;
        [self readFile];
    }
    return self;
}

- (void)dealloc
{
    [_path release];
    [_items release];
    [super dealloc];
}

- (void)readFile
{
    if (!_path) {
        return;
    }
    NSData *data = [NSData dataWithContentsOfFile:_path];
    if (!data) {
        return;
    }
    id plist = [NSPropertyListSerialization propertyListWithData:data options:0
                                                          format:NULL error:NULL];
    NSDictionary *items = [plist isKindOfClass:[NSDictionary class]] ? [plist objectForKey:kItemsKey] : nil;
    if (![items isKindOfClass:[NSDictionary class]]) {
        return;
    }
    for (NSString *key in items) {
        NSDictionary *entry = [items objectForKey:key];
        if (![key isKindOfClass:[NSString class]] || ![entry isKindOfClass:[NSDictionary class]]) {
            continue;
        }
        NSMutableDictionary *kept = [NSMutableDictionary dictionary];
        id position = [entry objectForKey:kPositionKey];
        id date = [entry objectForKey:kDateKey];
        id speed = [entry objectForKey:kSpeedKey];
        id bookmarks = [entry objectForKey:kBookmarksKey];
        if (isNumber(position)) {
            [kept setObject:position forKey:kPositionKey];
            if ([date isKindOfClass:[NSDate class]]) {
                [kept setObject:date forKey:kDateKey];
            }
        }
        if (isNumber(speed)) {
            [kept setObject:@([PlayerResumeStore clampedSpeed:[speed floatValue]]) forKey:kSpeedKey];
        }
        if ([bookmarks isKindOfClass:[NSArray class]]) {
            NSMutableArray *marks = [NSMutableArray array];
            for (id mark in bookmarks) {
                PlayerBookmark *bookmark = [PlayerBookmark bookmarkWithPropertyList:mark];
                if (bookmark) {
                    if ([bookmark identifier] == nil) {
                        bookmark = [self bookmarkAtTime:[bookmark time] note:[bookmark note]
                                                created:[bookmark created]];
                    }
                    [marks addObject:bookmark];
                }
            }
            if ([marks count] > 0) {
                [kept setObject:marks forKey:kBookmarksKey];
            }
        }
        if ([kept count] > 0) {
            [_items setObject:kept forKey:key];
        }
    }
}

- (NSArray *)keys
{
    return [_items allKeys];
}

- (NSMutableDictionary *)entryForKey:(NSString *)key create:(BOOL)create
{
    if (!key) {
        return nil;
    }
    NSMutableDictionary *entry = [_items objectForKey:key];
    if (!entry && create) {
        entry = [NSMutableDictionary dictionary];
        [_items setObject:entry forKey:key];
    }
    return entry;
}

- (void)forgetKey:(NSString *)key
{
    if (key && [_items objectForKey:key]) {
        [_items removeObjectForKey:key];
        _dirty = YES;
    }
}

#pragma mark - Position

- (BOOL)hasPositionForKey:(NSString *)key
{
    return [[self entryForKey:key create:NO] objectForKey:kPositionKey] != nil;
}

- (NSTimeInterval)positionForKey:(NSString *)key
{
    return [[[self entryForKey:key create:NO] objectForKey:kPositionKey] doubleValue];
}

- (NSDate *)dateOfPositionForKey:(NSString *)key
{
    return [[self entryForKey:key create:NO] objectForKey:kDateKey];
}

- (void)setPosition:(NSTimeInterval)position forKey:(NSString *)key
{
    [self setPosition:position forKey:key atDate:[NSDate date]];
}

- (void)setPosition:(NSTimeInterval)position forKey:(NSString *)key atDate:(NSDate *)date
{
    NSMutableDictionary *entry = [self entryForKey:key create:YES];
    if (!entry) {
        return;
    }
    [entry setObject:@(position > 0 && !isinf(position) ? position : 0) forKey:kPositionKey];
    if (date) {
        [entry setObject:date forKey:kDateKey];
    }
    _dirty = YES;
}

- (NSTimeInterval)resumePositionForKey:(NSString *)key atDate:(NSDate *)now
{
    NSDate *kept = [self dateOfPositionForKey:key];
    NSTimeInterval paused = (kept && now) ? [now timeIntervalSinceDate:kept] : 0;
    return PlayerResumeTimeAfterPause([self positionForKey:key], paused,
                                      _rewindSeconds, _rewindAfterPause);
}

#pragma mark - Speed

- (float)speedForKey:(NSString *)key
{
    NSNumber *speed = [[self entryForKey:key create:NO] objectForKey:kSpeedKey];
    return speed ? [speed floatValue] : 1.0f;
}

- (void)setSpeed:(float)speed forKey:(NSString *)key
{
    NSMutableDictionary *entry = [self entryForKey:key create:YES];
    if (!entry) {
        return;
    }
    [entry setObject:@([PlayerResumeStore clampedSpeed:speed]) forKey:kSpeedKey];
    _dirty = YES;
}

#pragma mark - Bookmarks

- (PlayerBookmark *)bookmarkAtTime:(NSTimeInterval)time note:(NSString *)note created:(NSDate *)created
{
    // Time and a serial: unique within the store even for bookmarks
    // made in the same second
    NSString *identifier = [NSString stringWithFormat:@"%.0f-%lu",
        [NSDate timeIntervalSinceReferenceDate] * 1000.0, ++_bookmarkSerial];
    return [[[PlayerBookmark alloc] initWithTime:time note:note created:created
                                      identifier:identifier] autorelease];
}

- (NSArray *)bookmarksForKey:(NSString *)key
{
    NSArray *marks = [[self entryForKey:key create:NO] objectForKey:kBookmarksKey] ?: @[];
    return [marks sortedArrayUsingComparator:^NSComparisonResult(PlayerBookmark *a, PlayerBookmark *b) {
        if ([a time] < [b time]) {
            return NSOrderedAscending;
        }
        return [a time] > [b time] ? NSOrderedDescending : NSOrderedSame;
    }];
}

- (PlayerBookmark *)addBookmarkAtTime:(NSTimeInterval)time note:(NSString *)note
                               forKey:(NSString *)key
{
    NSMutableDictionary *entry = [self entryForKey:key create:YES];
    if (!entry) {
        return nil;
    }
    PlayerBookmark *bookmark = [self bookmarkAtTime:time note:note created:[NSDate date]];
    NSMutableArray *marks = [entry objectForKey:kBookmarksKey];
    if (!marks) {
        marks = [NSMutableArray array];
        [entry setObject:marks forKey:kBookmarksKey];
    }
    [marks addObject:bookmark];
    _dirty = YES;
    return bookmark;
}

- (BOOL)removeBookmark:(PlayerBookmark *)bookmark forKey:(NSString *)key
{
    NSMutableArray *marks = [[self entryForKey:key create:NO] objectForKey:kBookmarksKey];
    for (NSUInteger i = 0; i < [marks count]; i++) {
        if ([[[marks objectAtIndex:i] identifier] isEqual:[bookmark identifier]]) {
            [marks removeObjectAtIndex:i];
            _dirty = YES;
            return YES;
        }
    }
    return NO;
}

#pragma mark - File

- (BOOL)isDirty
{
    return _dirty;
}

- (NSDictionary *)propertyList
{
    NSMutableDictionary *items = [NSMutableDictionary dictionary];
    for (NSString *key in _items) {
        NSDictionary *entry = [_items objectForKey:key];
        NSMutableDictionary *plist = [NSMutableDictionary dictionaryWithDictionary:entry];
        NSArray *marks = [entry objectForKey:kBookmarksKey];
        if (marks) {
            NSMutableArray *plists = [NSMutableArray array];
            for (PlayerBookmark *bookmark in marks) {
                [plists addObject:[bookmark propertyList]];
            }
            [plist setObject:plists forKey:kBookmarksKey];
        }
        [items setObject:plist forKey:key];
    }
    return @{kVersionKey: @1, kItemsKey: items};
}

- (BOOL)save
{
    if (!_dirty || !_path) {
        _dirty = _dirty && _path;
        return YES;
    }
    NSError *error = nil;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:[self propertyList]
                                                              format:NSPropertyListXMLFormat_v1_0
                                                             options:0
                                                               error:&error];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = [_path stringByDeletingLastPathComponent];
    if (!data || ![fm createDirectoryAtPath:dir withIntermediateDirectories:YES
                                 attributes:nil error:&error]
        || ![data writeToFile:_path atomically:YES]) {
        NSLog(@"Player: cannot keep the playback memory in %@: %@", _path,
              [error localizedDescription] ?: @"write failed");
        return NO;
    }
    _dirty = NO;
    return YES;
}

@end
