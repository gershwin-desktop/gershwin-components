/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AudiobookLibrary.h"
#import "Audiobook.h"
#import "PlayerResumeStore.h"

@implementation AudiobookLibrary

@synthesize store = _store;

+ (NSString *)defaultPath
{
    return [[[PlayerResumeStore defaultPath] stringByDeletingLastPathComponent]
        stringByAppendingPathComponent:@"Audiobooks.plist"];
}

+ (instancetype)sharedLibrary
{
    static AudiobookLibrary *shared = nil;
    if (shared == nil) {
        shared = [[self alloc] initWithPath:[self defaultPath] store:[PlayerResumeStore sharedStore]];
    }
    return shared;
}

- (instancetype)initWithPath:(NSString *)path store:(PlayerResumeStore *)store
{
    self = [super init];
    if (self) {
        _path = [path copy];
        _store = [store retain] ?: [[PlayerResumeStore alloc] initWithPath:nil];
        _books = [[NSMutableArray alloc] init];
        NSArray *plists = path ? [NSArray arrayWithContentsOfFile:path] : nil;
        for (id plist in plists) {
            Audiobook *book = [Audiobook audiobookWithPropertyList:plist];
            if (book && ![self bookWithIdentifier:[book identifier]]) {
                [_books addObject:book];
            }
        }
    }
    return self;
}

- (void)dealloc
{
    [_path release];
    [_books release];
    [_store release];
    [super dealloc];
}

- (NSArray *)books
{
    return [[_books copy] autorelease];
}

- (Audiobook *)bookWithIdentifier:(NSString *)identifier
{
    for (Audiobook *book in _books) {
        if ([[book identifier] isEqualToString:identifier]) {
            return book;
        }
    }
    return nil;
}

- (BOOL)addBook:(Audiobook *)book
{
    if (!book) {
        return NO;
    }
    Audiobook *existing = [self bookWithIdentifier:[book identifier]];
    if (existing) {
        [_books replaceObjectAtIndex:[_books indexOfObject:existing] withObject:book];
        _listUnsaved = YES;
        [self writeList];
        return NO;
    }
    [_books insertObject:book atIndex:0];
    _listUnsaved = YES;
    [self writeList];
    return YES;
}

- (void)removeBook:(Audiobook *)book
{
    Audiobook *existing = [self bookWithIdentifier:[book identifier]];
    if (!existing) {
        return;
    }
    [_store forgetKey:[book identifier]];
    [_books removeObject:existing];
    _listUnsaved = YES;
    [self writeList];
    [_store save];
}

- (BOOL)writeList
{
    if (!_path) {
        _listUnsaved = NO;
        return YES;
    }
    NSMutableArray *plists = [NSMutableArray arrayWithCapacity:[_books count]];
    for (Audiobook *book in _books) {
        [plists addObject:[book propertyList]];
    }
    [[NSFileManager defaultManager] createDirectoryAtPath:[_path stringByDeletingLastPathComponent]
                              withIntermediateDirectories:YES attributes:nil error:NULL];
    if (![plists writeToFile:_path atomically:YES]) {
        NSLog(@"Player: cannot keep the audiobooks in %@", _path);
        return NO;
    }
    _listUnsaved = NO;
    return YES;
}

- (NSTimeInterval)positionOfBook:(Audiobook *)book
{
    return MIN([_store positionForKey:[book identifier]], [book duration]);
}

- (void)setPosition:(NSTimeInterval)position ofBook:(Audiobook *)book
{
    [_store setPosition:MIN(position, [book duration]) forKey:[book identifier]];
}

- (NSTimeInterval)resumePositionOfBook:(Audiobook *)book
{
    NSTimeInterval position = [_store resumePositionForKey:[book identifier] atDate:[NSDate date]];
    // A book heard to its end starts over
    if (position >= [book duration] - 1.0) {
        return 0;
    }
    return position;
}

- (float)speedOfBook:(Audiobook *)book
{
    return [_store speedForKey:[book identifier]];
}

- (void)setSpeed:(float)speed ofBook:(Audiobook *)book
{
    [_store setSpeed:speed forKey:[book identifier]];
}

- (double)progressOfBook:(Audiobook *)book
{
    NSTimeInterval duration = [book duration];
    return duration > 0 ? MIN(1.0, [self positionOfBook:book] / duration) : 0;
}

- (NSTimeInterval)remainingTimeOfBook:(Audiobook *)book
{
    return MAX(0, [book duration] - [self positionOfBook:book]) / [self speedOfBook:book];
}

- (NSString *)progressTextOfBook:(Audiobook *)book
{
    if (![_store hasPositionForKey:[book identifier]]) {
        return AudiobookLengthText([book duration]);
    }
    return AudiobookRemainingText([self remainingTimeOfBook:book]);
}

- (BOOL)save
{
    // Saved every little while as a book plays: the list, which changes
    // only when books come and go, is written again only if that failed
    BOOL list = _listUnsaved ? [self writeList] : YES;
    return [_store save] && list;
}

@end
