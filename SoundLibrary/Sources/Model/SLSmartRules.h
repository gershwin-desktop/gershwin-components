/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef SLSmartRules_h
#define SLSmartRules_h

#import <Foundation/Foundation.h>

@class SLTrack;

/// What a field holds decides the operators it offers.
typedef NS_ENUM(NSInteger, SLRuleFieldType) {
    SLRuleFieldText,
    SLRuleFieldNumber,
    SLRuleFieldDate,
    SLRuleFieldRating
};

// Fields, by the names the rule editor shows and the library file keeps
extern NSString *const SLRuleFieldName;
extern NSString *const SLRuleFieldArtist;
extern NSString *const SLRuleFieldAlbumArtist;
extern NSString *const SLRuleFieldAlbum;
extern NSString *const SLRuleFieldGenre;
extern NSString *const SLRuleFieldComposer;
extern NSString *const SLRuleFieldComments;
extern NSString *const SLRuleFieldKind;
extern NSString *const SLRuleFieldYear;
extern NSString *const SLRuleFieldRatingName;
extern NSString *const SLRuleFieldPlayCount;
extern NSString *const SLRuleFieldTrackNumber;
extern NSString *const SLRuleFieldBitRate;
extern NSString *const SLRuleFieldTime;          // seconds
extern NSString *const SLRuleFieldLastPlayed;
extern NSString *const SLRuleFieldDateAdded;

// Operators
extern NSString *const SLRuleOpContains;
extern NSString *const SLRuleOpDoesNotContain;
extern NSString *const SLRuleOpIs;
extern NSString *const SLRuleOpIsNot;
extern NSString *const SLRuleOpStartsWith;
extern NSString *const SLRuleOpEndsWith;
extern NSString *const SLRuleOpGreaterThan;
extern NSString *const SLRuleOpLessThan;
extern NSString *const SLRuleOpInRange;         // value .. value2, inclusive
extern NSString *const SLRuleOpInLastDays;
extern NSString *const SLRuleOpNotInLastDays;
extern NSString *const SLRuleOpBefore;          // value: a date
extern NSString *const SLRuleOpAfter;

// Limit units and orders
extern NSString *const SLLimitSongs;
extern NSString *const SLLimitMinutes;
extern NSString *const SLLimitHours;
extern NSString *const SLLimitMB;
extern NSString *const SLLimitGB;

extern NSString *const SLSelectRandom;
extern NSString *const SLSelectName;
extern NSString *const SLSelectAlbum;
extern NSString *const SLSelectArtist;
extern NSString *const SLSelectHighestRating;
extern NSString *const SLSelectLowestRating;
extern NSString *const SLSelectMostPlayed;
extern NSString *const SLSelectLeastPlayed;
extern NSString *const SLSelectMostRecentlyPlayed;
extern NSString *const SLSelectLeastRecentlyPlayed;
extern NSString *const SLSelectMostRecentlyAdded;
extern NSString *const SLSelectLeastRecentlyAdded;

/// One condition: field, operator, value (and a second value for ranges).
/// Numbers are kept as strings, the way the user typed them; ratings in
/// stars (0-5); dates for before/after as NSDate.
@interface SLSmartRule : NSObject <NSCopying>
@property (nonatomic, copy) NSString *field;
@property (nonatomic, copy) NSString *op;
@property (nonatomic, copy) id value;
@property (nonatomic, copy) id value2;

+ (instancetype)ruleWithField:(NSString *)field op:(NSString *)op value:(id)value;
- (BOOL)matchesTrack:(SLTrack *)track now:(NSDate *)now;
- (NSDictionary *)propertyList;
+ (instancetype)ruleWithPropertyList:(NSDictionary *)plist;
@end

/**
 * The rules of a smart playlist: which songs it holds, how many at most
 * and which of them, and whether it follows the library as it changes.
 */
@interface SLSmartRules : NSObject <NSCopying>
/// YES: every rule must match; NO: any one.
@property (nonatomic, assign) BOOL matchAll;
@property (nonatomic, strong) NSMutableArray *rules;   // SLSmartRule
@property (nonatomic, assign) BOOL limited;
@property (nonatomic, assign) double limitAmount;
@property (nonatomic, copy) NSString *limitUnit;
@property (nonatomic, copy) NSString *limitSelectedBy;
@property (nonatomic, assign) BOOL liveUpdating;

/// The songs among the tracks that match, then limited.  Random picks are
/// stable for a seed, so a live list does not reshuffle at every change.
- (NSArray *)tracksMatchingTracks:(NSArray *)tracks now:(NSDate *)now seed:(NSString *)seed;

- (NSDictionary *)propertyList;
/// nil for anything unreadable.
+ (instancetype)rulesWithPropertyList:(NSDictionary *)plist;

+ (NSArray *)fields;
+ (SLRuleFieldType)typeOfField:(NSString *)field;
+ (NSArray *)operatorsForField:(NSString *)field;
+ (NSArray *)limitUnits;
+ (NSArray *)selectionOrders;
@end

#endif /* SLSmartRules_h */
