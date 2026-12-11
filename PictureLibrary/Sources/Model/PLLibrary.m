/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLLibrary.h"
#import "PLEdits.h"
#import "PLSmartRules.h"

NSString *const PLLibraryDidChangeNotification = @"PLLibraryDidChange";

static NSString *const kLastImportKey = @"last_import_id";

@implementation PLLibraryChanges

- (instancetype)initWithInserted:(NSArray *)inserted updated:(NSArray *)updated keywords:(NSSet *)keywords
                   deletedPhotos:(NSSet *)deletedPhotos events:(NSArray *)events
                   deletedEvents:(NSSet *)deletedEvents albums:(NSArray *)albums
                         members:(NSSet *)members deletedAlbums:(NSSet *)deletedAlbums
                          values:(NSDictionary *)values
{
    self = [super init];
    if (self) {
        _insertedPhotos = inserted;
        _updatedPhotos = updated;
        _keywordPhotoIDs = keywords;
        _deletedPhotoIDs = deletedPhotos;
        _events = events;
        _deletedEventIDs = deletedEvents;
        _albums = albums;
        _albumMemberIDs = members;
        _deletedAlbumIDs = deletedAlbums;
        _values = values;
    }
    return self;
}

- (BOOL)isEmpty
{
    return [_insertedPhotos count] == 0 && [_updatedPhotos count] == 0 && [_keywordPhotoIDs count] == 0
        && [_deletedPhotoIDs count] == 0 && [_events count] == 0 && [_deletedEventIDs count] == 0
        && [_albums count] == 0 && [_albumMemberIDs count] == 0 && [_deletedAlbumIDs count] == 0
        && [_values count] == 0;
}

@end

static NSComparisonResult compareByDateTaken(PLPhoto *a, PLPhoto *b)
{
    NSDate *da = a.dateTaken ?: a.dateImported;
    NSDate *db = b.dateTaken ?: b.dateImported;
    if (da && db) {
        NSComparisonResult r = [da compare:db];
        if (r != NSOrderedSame) {
            return r;
        }
    }
    if (a.photoID == b.photoID) {
        return NSOrderedSame;
    }
    return a.photoID < b.photoID ? NSOrderedAscending : NSOrderedDescending;
}

@implementation PLLibrary
{
    NSMutableDictionary *_photosByID;
    NSMutableDictionary *_eventsByID;
    NSMutableDictionary *_albumsByID;
    int64_t _nextPhotoID;
    int64_t _nextEventID;
    int64_t _nextAlbumID;

    // Worked out from the above when first asked for after a change
    NSArray *_sortedPhotos;
    NSArray *_sortedTrash;
    NSArray *_sortedEvents;
    NSDictionary *_photosByEvent;

    // What changed since the last -takeChanges
    NSMutableSet *_newPhotoIDs;
    NSMutableSet *_changedPhotoIDs;
    NSMutableSet *_keywordPhotoIDs;
    NSMutableSet *_deletedPhotoIDs;
    NSMutableSet *_changedEventIDs;
    NSMutableSet *_deletedEventIDs;
    NSMutableSet *_changedAlbumIDs;
    NSMutableSet *_memberAlbumIDs;
    NSMutableSet *_deletedAlbumIDs;
    NSMutableDictionary *_changedValues;
}

- (instancetype)init
{
    return [self initWithPhotos:@[] events:@[] albums:@[] values:@{}];
}

- (instancetype)initWithPhotos:(NSArray *)photos events:(NSArray *)events albums:(NSArray *)albums
                        values:(NSDictionary *)values
{
    self = [super init];
    if (self) {
        _photosByID = [NSMutableDictionary dictionary];
        _eventsByID = [NSMutableDictionary dictionary];
        _albumsByID = [NSMutableDictionary dictionary];
        _nextPhotoID = 1;
        _nextEventID = 1;
        _nextAlbumID = 1;
        for (PLPhoto *p in photos) {
            _photosByID[@(p.photoID)] = p;
            _nextPhotoID = MAX(_nextPhotoID, p.photoID + 1);
        }
        for (PLEvent *e in events) {
            _eventsByID[@(e.eventID)] = e;
            _nextEventID = MAX(_nextEventID, e.eventID + 1);
        }
        for (PLAlbum *a in albums) {
            _albumsByID[@(a.albumID)] = a;
            _nextAlbumID = MAX(_nextAlbumID, a.albumID + 1);
        }
        _lastImportID = [values[kLastImportKey] longLongValue];
        [self resetChanges];
    }
    return self;
}

- (void)resetChanges
{
    _newPhotoIDs = [NSMutableSet set];
    _changedPhotoIDs = [NSMutableSet set];
    _keywordPhotoIDs = [NSMutableSet set];
    _deletedPhotoIDs = [NSMutableSet set];
    _changedEventIDs = [NSMutableSet set];
    _deletedEventIDs = [NSMutableSet set];
    _changedAlbumIDs = [NSMutableSet set];
    _memberAlbumIDs = [NSMutableSet set];
    _deletedAlbumIDs = [NSMutableSet set];
    _changedValues = [NSMutableDictionary dictionary];
}

- (void)changed
{
    _sortedPhotos = nil;
    _sortedTrash = nil;
    _sortedEvents = nil;
    _photosByEvent = nil;
    [[NSNotificationCenter defaultCenter] postNotificationName:PLLibraryDidChangeNotification object:self];
}

#pragma mark - Reading

- (PLPhoto *)photoWithID:(int64_t)photoID
{
    return _photosByID[@(photoID)];
}

- (PLEvent *)eventWithID:(int64_t)eventID
{
    return _eventsByID[@(eventID)];
}

- (PLAlbum *)albumWithID:(int64_t)albumID
{
    return _albumsByID[@(albumID)];
}

- (NSArray *)allPhotos
{
    return [_photosByID allValues];
}

- (void)sortIfNeeded
{
    if (_sortedPhotos != nil) {
        return;
    }
    NSMutableArray *live = [NSMutableArray array];
    NSMutableArray *trash = [NSMutableArray array];
    for (PLPhoto *p in [_photosByID objectEnumerator]) {
        [(p.trashed ? trash : live) addObject:p];
    }
    _sortedPhotos = [live sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
        return compareByDateTaken(a, b);
    }];
    _sortedTrash = [trash sortedArrayUsingComparator:^NSComparisonResult(PLPhoto *a, PLPhoto *b) {
        NSComparisonResult r = [b.trashedDate ?: [NSDate distantPast] compare:a.trashedDate ?: [NSDate distantPast]];
        return r != NSOrderedSame ? r : compareByDateTaken(a, b);
    }];
    NSMutableDictionary *byEvent = [NSMutableDictionary dictionary];
    for (PLPhoto *p in _sortedPhotos) {
        NSMutableArray *list = byEvent[@(p.eventID)];
        if (list == nil) {
            list = [NSMutableArray array];
            byEvent[@(p.eventID)] = list;
        }
        [list addObject:p];
    }
    _photosByEvent = byEvent;
    NSMutableArray *events = [NSMutableArray array];
    for (PLEvent *e in [_eventsByID objectEnumerator]) {
        if ([byEvent[@(e.eventID)] count] > 0) {
            [events addObject:e];
        }
    }
    _sortedEvents = [events sortedArrayUsingComparator:^NSComparisonResult(PLEvent *a, PLEvent *b) {
        NSComparisonResult r = compareByDateTaken([byEvent[@(a.eventID)] firstObject],
                                                  [byEvent[@(b.eventID)] firstObject]);
        if (r != NSOrderedSame) {
            return r;
        }
        return a.eventID < b.eventID ? NSOrderedAscending : NSOrderedDescending;
    }];
}

- (NSArray *)photos
{
    [self sortIfNeeded];
    return _sortedPhotos;
}

- (NSArray *)trashedPhotos
{
    [self sortIfNeeded];
    return _sortedTrash;
}

- (NSArray *)events
{
    [self sortIfNeeded];
    return _sortedEvents;
}

- (NSArray *)photosInEvent:(PLEvent *)event
{
    [self sortIfNeeded];
    return _photosByEvent[@(event.eventID)] ?: @[];
}

- (PLPhoto *)keyPhotoOfEvent:(PLEvent *)event
{
    PLPhoto *key = [self photoWithID:event.keyPhotoID];
    if (key && !key.trashed && key.eventID == event.eventID) {
        return key;
    }
    return [[self photosInEvent:event] firstObject];
}

- (NSDate *)startOfEvent:(PLEvent *)event
{
    for (PLPhoto *p in [self photosInEvent:event]) {
        if (p.dateTaken) {
            return p.dateTaken;
        }
    }
    return nil;
}

- (NSDate *)endOfEvent:(PLEvent *)event
{
    for (PLPhoto *p in [[self photosInEvent:event] reverseObjectEnumerator]) {
        if (p.dateTaken) {
            return p.dateTaken;
        }
    }
    return nil;
}

- (NSString *)eventNameOfPhoto:(PLPhoto *)photo
{
    return [self eventWithID:photo.eventID].name;
}

- (NSArray *)albumsInFolder:(int64_t)folderID
{
    NSMutableArray *list = [NSMutableArray array];
    for (PLAlbum *a in [_albumsByID objectEnumerator]) {
        if (a.parentID == folderID) {
            [list addObject:a];
        }
    }
    return [list sortedArrayUsingComparator:^NSComparisonResult(PLAlbum *a, PLAlbum *b) {
        if (a.position != b.position) {
            return a.position < b.position ? NSOrderedAscending : NSOrderedDescending;
        }
        return a.albumID < b.albumID ? NSOrderedAscending : NSOrderedDescending;
    }];
}

- (NSArray *)allAlbums
{
    return [_albumsByID allValues];
}

- (NSArray *)photosInAlbum:(PLAlbum *)album now:(NSDate *)now
{
    NSMutableArray *list = [NSMutableArray array];
    if (album.kind == PLAlbumKindSmart) {
        for (PLPhoto *p in [self photos]) {
            if ([album.rules matchesPhoto:p eventName:[self eventNameOfPhoto:p] now:now]) {
                [list addObject:p];
            }
        }
        return list;
    }
    for (NSNumber *n in album.photoIDs) {
        PLPhoto *p = _photosByID[n];
        if (p && !p.trashed) {
            [list addObject:p];
        }
    }
    return list;
}

- (NSArray *)lastImportPhotos
{
    NSMutableArray *list = [NSMutableArray array];
    if (_lastImportID == 0) {
        return list;
    }
    for (PLPhoto *p in [self photos]) {
        if (p.importID == _lastImportID) {
            [list addObject:p];
        }
    }
    return list;
}

- (NSArray *)photosTakenSince:(NSDate *)date
{
    NSMutableArray *list = [NSMutableArray array];
    for (PLPhoto *p in [self photos]) {
        if (p.dateTaken && [p.dateTaken compare:date] != NSOrderedAscending) {
            [list addObject:p];
        }
    }
    return list;
}

- (NSArray *)allKeywords
{
    NSMutableDictionary *seen = [NSMutableDictionary dictionary];
    for (PLPhoto *p in [_photosByID objectEnumerator]) {
        for (NSString *k in p.keywords) {
            if (seen[[k lowercaseString]] == nil) {
                seen[[k lowercaseString]] = k;
            }
        }
    }
    return [[seen allValues] sortedArrayUsingSelector:@selector(caseInsensitiveCompare:)];
}

#pragma mark - Changing photos

- (void)markPhoto:(PLPhoto *)photo
{
    if (![_newPhotoIDs containsObject:@(photo.photoID)]) {
        [_changedPhotoIDs addObject:@(photo.photoID)];
    }
}

- (NSArray *)importPhotos:(NSArray *)photos date:(NSDate *)date split:(PLEventSplit)split
{
    if ([photos count] == 0) {
        return @[];
    }
    _lastImportID++;
    _changedValues[kLastImportKey] = @(_lastImportID);
    for (PLPhoto *p in photos) {
        p.photoID = _nextPhotoID++;
        p.importID = _lastImportID;
        p.dateImported = date;
        _photosByID[@(p.photoID)] = p;
        [_newPhotoIDs addObject:@(p.photoID)];
        if ([p.keywords count] > 0) {
            [_keywordPhotoIDs addObject:@(p.photoID)];
        }
    }
    NSMutableArray *events = [NSMutableArray array];
    for (NSArray *group in PLGroupPhotosIntoEvents(photos, split)) {
        PLEvent *e = [[PLEvent alloc] init];
        e.eventID = _nextEventID++;
        e.importID = _lastImportID;
        e.name = PLEventNameForPhotos(group);
        _eventsByID[@(e.eventID)] = e;
        [_changedEventIDs addObject:@(e.eventID)];
        for (PLPhoto *p in group) {
            p.eventID = e.eventID;
        }
        [events addObject:e];
    }
    [self changed];
    return events;
}

- (void)photoDidChange:(PLPhoto *)photo
{
    [self markPhoto:photo];
    [self changed];
}

- (void)setRating:(NSInteger)rating ofPhotos:(NSArray *)photos
{
    rating = MAX(0, MIN(5, rating));
    for (PLPhoto *p in photos) {
        if (p.rating != rating) {
            p.rating = rating;
            [self markPhoto:p];
        }
    }
    [self changed];
}

- (void)setKeywords:(NSArray *)keywords ofPhoto:(PLPhoto *)photo
{
    NSArray *before = photo.keywords;
    photo.keywords = keywords;
    if (![before isEqual:photo.keywords]) {
        [_keywordPhotoIDs addObject:@(photo.photoID)];
        [self changed];
    }
}

- (void)addKeyword:(NSString *)keyword toPhotos:(NSArray *)photos
{
    for (PLPhoto *p in photos) {
        NSArray *before = p.keywords;
        p.keywords = [before arrayByAddingObject:keyword];
        if (![before isEqual:p.keywords]) {
            [_keywordPhotoIDs addObject:@(p.photoID)];
        }
    }
    [self changed];
}

- (void)removeKeyword:(NSString *)keyword fromPhotos:(NSArray *)photos
{
    for (PLPhoto *p in photos) {
        NSMutableArray *list = [NSMutableArray array];
        for (NSString *k in p.keywords) {
            if ([k caseInsensitiveCompare:keyword] != NSOrderedSame) {
                [list addObject:k];
            }
        }
        if ([list count] != [p.keywords count]) {
            p.keywords = list;
            [_keywordPhotoIDs addObject:@(p.photoID)];
        }
    }
    [self changed];
}

- (void)setEdits:(PLEdits *)edits ofPhoto:(PLPhoto *)photo
{
    if ([photo.edits isEqual:edits]) {
        return;
    }
    photo.edits = edits;
    photo.editRevision++;
    [self markPhoto:photo];
    [self changed];
}

- (void)moveToTrash:(NSArray *)photos
{
    NSDate *now = [NSDate date];
    for (PLPhoto *p in photos) {
        if (!p.trashed) {
            p.trashed = YES;
            p.trashedDate = now;
            [self markPhoto:p];
        }
    }
    [self changed];
}

- (void)putBackFromTrash:(NSArray *)photos
{
    for (PLPhoto *p in photos) {
        if (p.trashed) {
            p.trashed = NO;
            p.trashedDate = nil;
            [self markPhoto:p];
        }
    }
    [self changed];
}

- (void)removePhotos:(NSArray *)photos
{
    NSMutableSet *ids = [NSMutableSet set];
    for (PLPhoto *p in photos) {
        NSNumber *n = @(p.photoID);
        [ids addObject:n];
        [_photosByID removeObjectForKey:n];
        [_changedPhotoIDs removeObject:n];
        [_keywordPhotoIDs removeObject:n];
        // One never written needs no deleting
        if ([_newPhotoIDs containsObject:n]) {
            [_newPhotoIDs removeObject:n];
        } else {
            [_deletedPhotoIDs addObject:n];
        }
    }
    for (PLAlbum *a in [_albumsByID objectEnumerator]) {
        NSUInteger before = [a.photoIDs count];
        NSIndexSet *gone = [a.photoIDs indexesOfObjectsPassingTest:^BOOL(id obj, NSUInteger idx, BOOL *stop) {
            return [ids containsObject:obj];
        }];
        [a.photoIDs removeObjectsAtIndexes:gone];
        if ([a.photoIDs count] != before) {
            [_memberAlbumIDs addObject:@(a.albumID)];
        }
    }
    // Events left without photos go too
    NSMutableSet *used = [NSMutableSet set];
    for (PLPhoto *p in [_photosByID objectEnumerator]) {
        [used addObject:@(p.eventID)];
    }
    for (NSNumber *e in [_eventsByID allKeys]) {
        if (![used containsObject:e]) {
            [_eventsByID removeObjectForKey:e];
            [_changedEventIDs removeObject:e];
            [_deletedEventIDs addObject:e];
        }
    }
    [self changed];
}

#pragma mark - Events

- (void)renameEvent:(PLEvent *)event to:(NSString *)name
{
    if ([name length] == 0 || [name isEqual:event.name]) {
        return;
    }
    event.name = name;
    [_changedEventIDs addObject:@(event.eventID)];
    [self changed];
}

- (void)setKeyPhoto:(PLPhoto *)photo ofEvent:(PLEvent *)event
{
    if (photo.eventID != event.eventID || event.keyPhotoID == photo.photoID) {
        return;
    }
    event.keyPhotoID = photo.photoID;
    [_changedEventIDs addObject:@(event.eventID)];
    [self changed];
}

- (void)mergeEvents:(NSArray *)events
{
    if ([events count] < 2) {
        return;
    }
    PLEvent *into = events[0];
    NSMutableArray *moved = [NSMutableArray arrayWithArray:[self photosInEvent:into]];
    for (PLEvent *e in [events subarrayWithRange:NSMakeRange(1, [events count] - 1)]) {
        for (PLPhoto *p in [_photosByID objectEnumerator]) {
            if (p.eventID == e.eventID) {
                p.eventID = into.eventID;
                [self markPhoto:p];
                if (!p.trashed) {
                    [moved addObject:p];
                }
            }
        }
        [_eventsByID removeObjectForKey:@(e.eventID)];
        [_changedEventIDs removeObject:@(e.eventID)];
        [_deletedEventIDs addObject:@(e.eventID)];
    }
    // A name that only said the dates says the new ones
    [self sortIfNeeded];
    into.name = into.name ?: PLEventNameForPhotos(moved);
    [_changedEventIDs addObject:@(into.eventID)];
    [self changed];
}

#pragma mark - Albums

- (PLAlbum *)addAlbumNamed:(NSString *)name kind:(PLAlbumKind)kind inFolder:(int64_t)folderID
{
    PLAlbum *a = [[PLAlbum alloc] init];
    a.albumID = _nextAlbumID++;
    a.name = name;
    a.kind = kind;
    a.parentID = folderID;
    NSInteger last = -1;
    for (PLAlbum *other in [self albumsInFolder:folderID]) {
        last = MAX(last, other.position);
    }
    a.position = last + 1;
    if (kind == PLAlbumKindSmart) {
        a.rules = [[PLSmartRules alloc] init];
    }
    _albumsByID[@(a.albumID)] = a;
    [_changedAlbumIDs addObject:@(a.albumID)];
    [self changed];
    return a;
}

- (void)renameAlbum:(PLAlbum *)album to:(NSString *)name
{
    if ([name length] == 0 || [name isEqual:album.name]) {
        return;
    }
    album.name = name;
    [_changedAlbumIDs addObject:@(album.albumID)];
    [self changed];
}

- (void)deleteAlbum:(PLAlbum *)album
{
    for (PLAlbum *child in [self albumsInFolder:album.albumID]) {
        [self deleteAlbum:child];
    }
    NSNumber *n = @(album.albumID);
    [_albumsByID removeObjectForKey:n];
    [_changedAlbumIDs removeObject:n];
    [_memberAlbumIDs removeObject:n];
    [_deletedAlbumIDs addObject:n];
    [self changed];
}

- (void)addPhotos:(NSArray *)photos toAlbum:(PLAlbum *)album
{
    if (album.kind != PLAlbumKindAlbum) {
        return;
    }
    NSSet *there = [NSSet setWithArray:album.photoIDs];
    BOOL added = NO;
    for (PLPhoto *p in photos) {
        if (![there containsObject:@(p.photoID)]) {
            [album.photoIDs addObject:@(p.photoID)];
            added = YES;
        }
    }
    if (added) {
        [_memberAlbumIDs addObject:@(album.albumID)];
        [self changed];
    }
}

- (void)removePhotos:(NSArray *)photos fromAlbum:(PLAlbum *)album
{
    NSUInteger before = [album.photoIDs count];
    for (PLPhoto *p in photos) {
        [album.photoIDs removeObject:@(p.photoID)];
    }
    if ([album.photoIDs count] != before) {
        [_memberAlbumIDs addObject:@(album.albumID)];
        [self changed];
    }
}

- (void)setRules:(PLSmartRules *)rules ofAlbum:(PLAlbum *)album
{
    album.rules = [rules copy];
    [_changedAlbumIDs addObject:@(album.albumID)];
    [self changed];
}

#pragma mark - Storing

- (PLLibraryChanges *)takeChanges
{
    NSMutableArray *inserted = [NSMutableArray array];
    NSMutableArray *updated = [NSMutableArray array];
    for (NSNumber *n in _newPhotoIDs) {
        [inserted addObject:[_photosByID[n] copy]];
    }
    for (NSNumber *n in _changedPhotoIDs) {
        PLPhoto *p = _photosByID[n];
        if (p) {
            [updated addObject:[p copy]];
        }
    }
    // Keyword lists go along as copies too: the writer reads them from
    // the photo copies it is given, or these
    NSMutableSet *keywordIDs = [NSMutableSet set];
    for (NSNumber *n in _keywordPhotoIDs) {
        if (_photosByID[n]) {
            [keywordIDs addObject:n];
            if (![_newPhotoIDs containsObject:n] && ![_changedPhotoIDs containsObject:n]) {
                [updated addObject:[_photosByID[n] copy]];
            }
        }
    }
    NSMutableArray *events = [NSMutableArray array];
    for (NSNumber *n in _changedEventIDs) {
        PLEvent *e = _eventsByID[n];
        if (e) {
            [events addObject:[e copy]];
        }
    }
    NSMutableArray *albums = [NSMutableArray array];
    NSMutableSet *albumIDs = [_changedAlbumIDs mutableCopy];
    [albumIDs unionSet:_memberAlbumIDs];
    for (NSNumber *n in albumIDs) {
        PLAlbum *a = _albumsByID[n];
        if (a) {
            [albums addObject:[a copy]];
        }
    }
    PLLibraryChanges *c = [[PLLibraryChanges alloc] initWithInserted:inserted updated:updated keywords:keywordIDs
                                                       deletedPhotos:[_deletedPhotoIDs copy] events:events
                                                       deletedEvents:[_deletedEventIDs copy] albums:albums
                                                             members:[_memberAlbumIDs copy]
                                                       deletedAlbums:[_deletedAlbumIDs copy]
                                                              values:[_changedValues copy]];
    [self resetChanges];
    return [c isEmpty] ? nil : c;
}

- (void)takeBackChanges:(PLLibraryChanges *)changes
{
    // Rows are written as inserts or updates alike, so writing all of
    // them again cannot fail where the first write half succeeded
    [_deletedPhotoIDs unionSet:changes.deletedPhotoIDs ?: [NSSet set]];
    [_deletedEventIDs unionSet:changes.deletedEventIDs ?: [NSSet set]];
    [_deletedAlbumIDs unionSet:changes.deletedAlbumIDs ?: [NSSet set]];
    [_changedPhotoIDs addObjectsFromArray:[_photosByID allKeys]];
    [_changedPhotoIDs minusSet:_newPhotoIDs];
    [_keywordPhotoIDs addObjectsFromArray:[_photosByID allKeys]];
    [_changedEventIDs addObjectsFromArray:[_eventsByID allKeys]];
    [_changedAlbumIDs addObjectsFromArray:[_albumsByID allKeys]];
    [_memberAlbumIDs addObjectsFromArray:[_albumsByID allKeys]];
    _changedValues[kLastImportKey] = @(_lastImportID);
}

@end
