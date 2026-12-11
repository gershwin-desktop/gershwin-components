/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLSmartRules.h"
#import "SLTrack.h"

NSString *const SLRuleFieldName = @"Name";
NSString *const SLRuleFieldArtist = @"Artist";
NSString *const SLRuleFieldAlbumArtist = @"Album Artist";
NSString *const SLRuleFieldAlbum = @"Album";
NSString *const SLRuleFieldGenre = @"Genre";
NSString *const SLRuleFieldComposer = @"Composer";
NSString *const SLRuleFieldComments = @"Comments";
NSString *const SLRuleFieldKind = @"Kind";
NSString *const SLRuleFieldYear = @"Year";
NSString *const SLRuleFieldRatingName = @"Rating";
NSString *const SLRuleFieldPlayCount = @"Play Count";
NSString *const SLRuleFieldTrackNumber = @"Track Number";
NSString *const SLRuleFieldBitRate = @"Bit Rate";
NSString *const SLRuleFieldTime = @"Time";
NSString *const SLRuleFieldLastPlayed = @"Last Played";
NSString *const SLRuleFieldDateAdded = @"Date Added";

NSString *const SLRuleOpContains = @"contains";
NSString *const SLRuleOpDoesNotContain = @"does not contain";
NSString *const SLRuleOpIs = @"is";
NSString *const SLRuleOpIsNot = @"is not";
NSString *const SLRuleOpStartsWith = @"starts with";
NSString *const SLRuleOpEndsWith = @"ends with";
NSString *const SLRuleOpGreaterThan = @"is greater than";
NSString *const SLRuleOpLessThan = @"is less than";
NSString *const SLRuleOpInRange = @"is in the range";
NSString *const SLRuleOpInLastDays = @"is in the last days";
NSString *const SLRuleOpNotInLastDays = @"is not in the last days";
NSString *const SLRuleOpBefore = @"is before";
NSString *const SLRuleOpAfter = @"is after";

NSString *const SLLimitSongs = @"songs";
NSString *const SLLimitMinutes = @"minutes";
NSString *const SLLimitHours = @"hours";
NSString *const SLLimitMB = @"MB";
NSString *const SLLimitGB = @"GB";

NSString *const SLSelectRandom = @"random";
NSString *const SLSelectName = @"name";
NSString *const SLSelectAlbum = @"album";
NSString *const SLSelectArtist = @"artist";
NSString *const SLSelectHighestRating = @"highest rating";
NSString *const SLSelectLowestRating = @"lowest rating";
NSString *const SLSelectMostPlayed = @"most often played";
NSString *const SLSelectLeastPlayed = @"least often played";
NSString *const SLSelectMostRecentlyPlayed = @"most recently played";
NSString *const SLSelectLeastRecentlyPlayed = @"least recently played";
NSString *const SLSelectMostRecentlyAdded = @"most recently added";
NSString *const SLSelectLeastRecentlyAdded = @"least recently added";

static NSString *textOfField(SLTrack *t, NSString *field)
{
    NSString *s = nil;
    if ([field isEqual:SLRuleFieldName]) {
        s = [t displayName];
    } else if ([field isEqual:SLRuleFieldArtist]) {
        s = t.artist;
    } else if ([field isEqual:SLRuleFieldAlbumArtist]) {
        s = t.albumArtist;
    } else if ([field isEqual:SLRuleFieldAlbum]) {
        s = t.album;
    } else if ([field isEqual:SLRuleFieldGenre]) {
        s = t.genre;
    } else if ([field isEqual:SLRuleFieldComposer]) {
        s = t.composer;
    } else if ([field isEqual:SLRuleFieldComments]) {
        s = t.comments;
    } else if ([field isEqual:SLRuleFieldKind]) {
        s = t.kind;
    }
    return s ?: @"";
}

static double numberOfField(SLTrack *t, NSString *field)
{
    if ([field isEqual:SLRuleFieldYear]) {
        return t.year;
    } else if ([field isEqual:SLRuleFieldRatingName]) {
        return [t stars];
    } else if ([field isEqual:SLRuleFieldPlayCount]) {
        return t.playCount;
    } else if ([field isEqual:SLRuleFieldTrackNumber]) {
        return t.trackNumber;
    } else if ([field isEqual:SLRuleFieldBitRate]) {
        return t.bitRate;
    } else if ([field isEqual:SLRuleFieldTime]) {
        return t.totalTime / 1000.0;
    }
    return 0;
}

static NSDate *dateOfField(SLTrack *t, NSString *field)
{
    if ([field isEqual:SLRuleFieldLastPlayed]) {
        return t.playDate;
    }
    if ([field isEqual:SLRuleFieldDateAdded]) {
        return t.dateAdded;
    }
    return nil;
}

static double numberOfValue(id value)
{
    return [value respondsToSelector:@selector(doubleValue)] ? [value doubleValue] : 0;
}

@implementation SLSmartRule

+ (instancetype)ruleWithField:(NSString *)field op:(NSString *)op value:(id)value
{
    SLSmartRule *rule = [[self alloc] init];
    rule.field = field;
    rule.op = op;
    rule.value = value;
    return rule;
}

- (id)copyWithZone:(NSZone *)zone
{
    SLSmartRule *copy = [SLSmartRule ruleWithField:_field op:_op value:_value];
    copy.value2 = _value2;
    return copy;
}

- (BOOL)matchesText:(NSString *)text
{
    NSString *value = [_value isKindOfClass:[NSString class]] ? _value : [_value description];
    value = value ?: @"";
    NSStringCompareOptions opts = NSCaseInsensitiveSearch;
    if ([_op isEqual:SLRuleOpContains]) {
        return [value length] == 0 || [text rangeOfString:value options:opts].location != NSNotFound;
    }
    if ([_op isEqual:SLRuleOpDoesNotContain]) {
        return [value length] > 0 && [text rangeOfString:value options:opts].location == NSNotFound;
    }
    if ([_op isEqual:SLRuleOpIs]) {
        return [text caseInsensitiveCompare:value] == NSOrderedSame;
    }
    if ([_op isEqual:SLRuleOpIsNot]) {
        return [text caseInsensitiveCompare:value] != NSOrderedSame;
    }
    if ([_op isEqual:SLRuleOpStartsWith]) {
        return [text rangeOfString:value options:opts | NSAnchoredSearch].location != NSNotFound;
    }
    if ([_op isEqual:SLRuleOpEndsWith]) {
        return [text rangeOfString:value
                           options:opts | NSAnchoredSearch | NSBackwardsSearch].location != NSNotFound;
    }
    return NO;
}

- (BOOL)matchesNumber:(double)n
{
    double v = numberOfValue(_value);
    if ([_op isEqual:SLRuleOpIs]) {
        return n == v;
    }
    if ([_op isEqual:SLRuleOpIsNot]) {
        return n != v;
    }
    if ([_op isEqual:SLRuleOpGreaterThan]) {
        return n > v;
    }
    if ([_op isEqual:SLRuleOpLessThan]) {
        return n < v;
    }
    if ([_op isEqual:SLRuleOpInRange]) {
        double v2 = numberOfValue(_value2);
        return n >= MIN(v, v2) && n <= MAX(v, v2);
    }
    return NO;
}

- (BOOL)matchesDate:(NSDate *)date now:(NSDate *)now
{
    if ([_op isEqual:SLRuleOpInLastDays] || [_op isEqual:SLRuleOpNotInLastDays]) {
        NSDate *since = [now dateByAddingTimeInterval:-numberOfValue(_value) * 86400.0];
        BOOL within = date != nil && [date compare:since] != NSOrderedAscending;
        return [_op isEqual:SLRuleOpInLastDays] ? within : !within;
    }
    if (date == nil || ![_value isKindOfClass:[NSDate class]]) {
        return NO;
    }
    if ([_op isEqual:SLRuleOpBefore]) {
        return [date compare:_value] == NSOrderedAscending;
    }
    if ([_op isEqual:SLRuleOpAfter]) {
        return [date compare:_value] == NSOrderedDescending;
    }
    return NO;
}

- (BOOL)matchesTrack:(SLTrack *)track now:(NSDate *)now
{
    switch ([SLSmartRules typeOfField:_field]) {
    case SLRuleFieldText:
        return [self matchesText:textOfField(track, _field)];
    case SLRuleFieldNumber:
    case SLRuleFieldRating:
        return [self matchesNumber:numberOfField(track, _field)];
    case SLRuleFieldDate:
        return [self matchesDate:dateOfField(track, _field) now:now];
    }
    return NO;
}

- (NSDictionary *)propertyList
{
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[@"Field"] = _field ?: @"";
    d[@"Operator"] = _op ?: @"";
    if (_value) {
        d[@"Value"] = _value;
    }
    if (_value2) {
        d[@"Value 2"] = _value2;
    }
    return d;
}

+ (instancetype)ruleWithPropertyList:(NSDictionary *)plist
{
    if (![plist isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    NSString *field = plist[@"Field"];
    NSString *op = plist[@"Operator"];
    if (![[SLSmartRules fields] containsObject:field]
        || ![[SLSmartRules operatorsForField:field] containsObject:op]) {
        return nil;
    }
    SLSmartRule *rule = [self ruleWithField:field op:op value:plist[@"Value"]];
    rule.value2 = plist[@"Value 2"];
    return rule;
}

@end

@implementation SLSmartRules

- (instancetype)init
{
    self = [super init];
    if (self) {
        _matchAll = YES;
        _rules = [NSMutableArray array];
        _limitAmount = 25;
        _limitUnit = SLLimitSongs;
        _limitSelectedBy = SLSelectRandom;
        _liveUpdating = YES;
    }
    return self;
}

- (id)copyWithZone:(NSZone *)zone
{
    SLSmartRules *copy = [[SLSmartRules alloc] init];
    copy.matchAll = _matchAll;
    for (SLSmartRule *rule in _rules) {
        [copy.rules addObject:[rule copy]];
    }
    copy.limited = _limited;
    copy.limitAmount = _limitAmount;
    copy.limitUnit = _limitUnit;
    copy.limitSelectedBy = _limitSelectedBy;
    copy.liveUpdating = _liveUpdating;
    return copy;
}

+ (NSArray *)fields
{
    return @[SLRuleFieldName, SLRuleFieldArtist, SLRuleFieldAlbumArtist, SLRuleFieldAlbum,
             SLRuleFieldGenre, SLRuleFieldComposer, SLRuleFieldComments, SLRuleFieldKind,
             SLRuleFieldYear, SLRuleFieldRatingName, SLRuleFieldPlayCount, SLRuleFieldTrackNumber,
             SLRuleFieldBitRate, SLRuleFieldTime, SLRuleFieldLastPlayed, SLRuleFieldDateAdded];
}

+ (SLRuleFieldType)typeOfField:(NSString *)field
{
    if ([field isEqual:SLRuleFieldRatingName]) {
        return SLRuleFieldRating;
    }
    if ([field isEqual:SLRuleFieldLastPlayed] || [field isEqual:SLRuleFieldDateAdded]) {
        return SLRuleFieldDate;
    }
    if ([@[SLRuleFieldYear, SLRuleFieldPlayCount, SLRuleFieldTrackNumber, SLRuleFieldBitRate,
           SLRuleFieldTime] containsObject:field]) {
        return SLRuleFieldNumber;
    }
    return SLRuleFieldText;
}

+ (NSArray *)operatorsForField:(NSString *)field
{
    switch ([self typeOfField:field]) {
    case SLRuleFieldText:
        return @[SLRuleOpContains, SLRuleOpDoesNotContain, SLRuleOpIs, SLRuleOpIsNot,
                 SLRuleOpStartsWith, SLRuleOpEndsWith];
    case SLRuleFieldNumber:
        return @[SLRuleOpIs, SLRuleOpIsNot, SLRuleOpGreaterThan, SLRuleOpLessThan, SLRuleOpInRange];
    case SLRuleFieldRating:
        return @[SLRuleOpIs, SLRuleOpIsNot, SLRuleOpGreaterThan, SLRuleOpLessThan];
    case SLRuleFieldDate:
        return @[SLRuleOpInLastDays, SLRuleOpNotInLastDays, SLRuleOpBefore, SLRuleOpAfter];
    }
    return @[];
}

+ (NSArray *)limitUnits
{
    return @[SLLimitSongs, SLLimitMinutes, SLLimitHours, SLLimitMB, SLLimitGB];
}

+ (NSArray *)selectionOrders
{
    return @[SLSelectRandom, SLSelectName, SLSelectAlbum, SLSelectArtist,
             SLSelectHighestRating, SLSelectLowestRating, SLSelectMostPlayed, SLSelectLeastPlayed,
             SLSelectMostRecentlyPlayed, SLSelectLeastRecentlyPlayed,
             SLSelectMostRecentlyAdded, SLSelectLeastRecentlyAdded];
}

- (BOOL)trackMatches:(SLTrack *)track now:(NSDate *)now
{
    if ([_rules count] == 0) {
        return YES;
    }
    for (SLSmartRule *rule in _rules) {
        BOOL match = [rule matchesTrack:track now:now];
        if (_matchAll && !match) {
            return NO;
        }
        if (!_matchAll && match) {
            return YES;
        }
    }
    return _matchAll;
}

// FNV-1a: the same picks for the same seed on every platform and launch
static uint64_t stableHash(NSString *seed, NSString *key)
{
    uint64_t h = 1469598103934665603ULL;
    NSString *s = [NSString stringWithFormat:@"%@/%@", seed ?: @"", key ?: @""];
    const char *c = [s UTF8String];
    while (*c) {
        h ^= (unsigned char)*c++;
        h *= 1099511628211ULL;
    }
    return h;
}

static NSComparisonResult compareDates(NSDate *a, NSDate *b)
{
    // Never played or added sorts as the distant past
    return [(a ?: [NSDate distantPast]) compare:(b ?: [NSDate distantPast])];
}

- (NSArray *)orderForLimit:(NSArray *)tracks seed:(NSString *)seed
{
    NSString *by = _limitSelectedBy ?: SLSelectRandom;
    return [tracks sortedArrayUsingComparator:^NSComparisonResult(SLTrack *a, SLTrack *b) {
        NSComparisonResult r = NSOrderedSame;
        if ([by isEqual:SLSelectName]) {
            r = [[a displayName] caseInsensitiveCompare:[b displayName]];
        } else if ([by isEqual:SLSelectAlbum]) {
            r = [(a.album ?: @"") caseInsensitiveCompare:(b.album ?: @"")];
        } else if ([by isEqual:SLSelectArtist]) {
            r = [(a.artist ?: @"") caseInsensitiveCompare:(b.artist ?: @"")];
        } else if ([by isEqual:SLSelectHighestRating] || [by isEqual:SLSelectLowestRating]) {
            r = a.rating < b.rating ? NSOrderedAscending
                : a.rating > b.rating ? NSOrderedDescending : NSOrderedSame;
            if ([by isEqual:SLSelectHighestRating]) {
                r = (NSComparisonResult)-r;
            }
        } else if ([by isEqual:SLSelectMostPlayed] || [by isEqual:SLSelectLeastPlayed]) {
            r = a.playCount < b.playCount ? NSOrderedAscending
                : a.playCount > b.playCount ? NSOrderedDescending : NSOrderedSame;
            if ([by isEqual:SLSelectMostPlayed]) {
                r = (NSComparisonResult)-r;
            }
        } else if ([by isEqual:SLSelectMostRecentlyPlayed] || [by isEqual:SLSelectLeastRecentlyPlayed]) {
            r = compareDates(a.playDate, b.playDate);
            if ([by isEqual:SLSelectMostRecentlyPlayed]) {
                r = (NSComparisonResult)-r;
            }
        } else if ([by isEqual:SLSelectMostRecentlyAdded] || [by isEqual:SLSelectLeastRecentlyAdded]) {
            r = compareDates(a.dateAdded, b.dateAdded);
            if ([by isEqual:SLSelectMostRecentlyAdded]) {
                r = (NSComparisonResult)-r;
            }
        }
        if (r == NSOrderedSame) {
            uint64_t ha = stableHash(seed, a.persistentID);
            uint64_t hb = stableHash(seed, b.persistentID);
            r = ha < hb ? NSOrderedAscending : ha > hb ? NSOrderedDescending : NSOrderedSame;
        }
        return r;
    }];
}

- (double)measureOfTrack:(SLTrack *)track
{
    if ([_limitUnit isEqual:SLLimitMinutes]) {
        return track.totalTime / 60000.0;
    }
    if ([_limitUnit isEqual:SLLimitHours]) {
        return track.totalTime / 3600000.0;
    }
    if ([_limitUnit isEqual:SLLimitMB]) {
        return track.size / (1024.0 * 1024.0);
    }
    if ([_limitUnit isEqual:SLLimitGB]) {
        return track.size / (1024.0 * 1024.0 * 1024.0);
    }
    return 1;
}

- (NSArray *)tracksMatchingTracks:(NSArray *)tracks now:(NSDate *)now seed:(NSString *)seed
{
    NSMutableArray *matching = [NSMutableArray array];
    for (SLTrack *track in tracks) {
        if ([self trackMatches:track now:now]) {
            [matching addObject:track];
        }
    }
    if (!_limited) {
        return matching;
    }
    NSMutableArray *chosen = [NSMutableArray array];
    double total = 0;
    for (SLTrack *track in [self orderForLimit:matching seed:seed]) {
        double measure = [self measureOfTrack:track];
        // A song that does not fit is skipped; a shorter one later may
        if (total + measure > _limitAmount + 1e-9) {
            continue;
        }
        total += measure;
        [chosen addObject:track];
    }
    return chosen;
}

- (NSDictionary *)propertyList
{
    NSMutableArray *rules = [NSMutableArray array];
    for (SLSmartRule *rule in _rules) {
        [rules addObject:[rule propertyList]];
    }
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[@"Match"] = _matchAll ? @"all" : @"any";
    d[@"Rules"] = rules;
    d[@"Live Updating"] = @(_liveUpdating);
    if (_limited) {
        d[@"Limit"] = @{@"Amount": @(_limitAmount), @"Unit": _limitUnit ?: SLLimitSongs,
                        @"Selected By": _limitSelectedBy ?: SLSelectRandom};
    }
    return d;
}

+ (instancetype)rulesWithPropertyList:(NSDictionary *)plist
{
    if (![plist isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    SLSmartRules *rules = [[self alloc] init];
    rules.matchAll = ![@"any" isEqual:plist[@"Match"]];
    NSArray *list = plist[@"Rules"];
    if ([list isKindOfClass:[NSArray class]]) {
        for (NSDictionary *d in list) {
            SLSmartRule *rule = [SLSmartRule ruleWithPropertyList:d];
            // A rule this version does not know is left out rather than
            // matching everything or nothing in its place
            if (rule) {
                [rules.rules addObject:rule];
            }
        }
    }
    id live = plist[@"Live Updating"];
    rules.liveUpdating = [live respondsToSelector:@selector(boolValue)] ? [live boolValue] : YES;
    NSDictionary *limit = plist[@"Limit"];
    if ([limit isKindOfClass:[NSDictionary class]]) {
        rules.limited = YES;
        rules.limitAmount = numberOfValue(limit[@"Amount"]);
        if ([[self limitUnits] containsObject:limit[@"Unit"]]) {
            rules.limitUnit = limit[@"Unit"];
        }
        if ([[self selectionOrders] containsObject:limit[@"Selected By"]]) {
            rules.limitSelectedBy = limit[@"Selected By"];
        }
    }
    return rules;
}

@end
