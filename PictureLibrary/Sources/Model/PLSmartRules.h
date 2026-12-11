/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLSmartRules_h
#define PLSmartRules_h

#import <Foundation/Foundation.h>

@class PLPhoto;

/// What a rule looks at.  The raw values are stored.
typedef NS_ENUM(NSInteger, PLRuleField) {
    PLRuleFieldRating,
    PLRuleFieldKeyword,
    PLRuleFieldTitle,
    PLRuleFieldDescription,
    PLRuleFieldEvent,
    PLRuleFieldDateTaken,
    PLRuleFieldCamera,
    PLRuleFieldEdited
};

/// How it compares.  The raw values are stored.
typedef NS_ENUM(NSInteger, PLRuleOperator) {
    PLRuleIs,
    PLRuleIsNot,
    PLRuleContains,
    PLRuleDoesNotContain,
    PLRuleStartsWith,
    /// Numbers: more than, less than
    PLRuleIsGreaterThan,
    PLRuleIsLessThan,
    /// Dates
    PLRuleIsInTheLast,
    PLRuleIsNotInTheLast,
    PLRuleIsBefore,
    PLRuleIsAfter
};

/// For "is in the last": the value counts these.
typedef NS_ENUM(NSInteger, PLRuleUnit) {
    PLRuleUnitDays,
    PLRuleUnitWeeks,
    PLRuleUnitMonths,
    PLRuleUnitYears
};

/**
 * One condition: a field, how it compares and the value.  Text values
 * compare without regard to case; dates are given as "YYYY-MM-DD".
 */
@interface PLSmartRule : NSObject <NSCopying>
@property (nonatomic, assign) PLRuleField field;
@property (nonatomic, assign) PLRuleOperator op;
@property (nonatomic, copy) NSString *value;
@property (nonatomic, assign) PLRuleUnit unit;
+ (instancetype)ruleWithField:(PLRuleField)field op:(PLRuleOperator)op value:(NSString *)value;
/// The operators that make sense for FIELD, the first the default.
+ (NSArray *)operatorsForField:(PLRuleField)field;
/// Names for the menus.
+ (NSString *)nameOfField:(PLRuleField)field;
+ (NSString *)nameOfOperator:(PLRuleOperator)op;
+ (NSString *)nameOfUnit:(PLRuleUnit)unit;
/// All fields, in menu order (NSNumber).
+ (NSArray *)fields;
/// Whether PHOTO meets this condition (see PLSmartRules).
- (BOOL)matchesPhoto:(PLPhoto *)photo eventName:(NSString *)eventName now:(NSDate *)now;
@end

/**
 * The rules of a smart album: photos that match all of them (or any).
 */
@interface PLSmartRules : NSObject <NSCopying>
@property (nonatomic, assign) BOOL matchAll;
/// PLSmartRule objects.
@property (nonatomic, copy) NSArray *rules;

+ (instancetype)rulesWithPropertyList:(id)plist;
- (NSDictionary *)propertyList;

/// Whether PHOTO matches.  EVENTNAME is the name of its event, NOW the
/// moment "in the last" counts back from.  No rules match every photo.
- (BOOL)matchesPhoto:(PLPhoto *)photo eventName:(NSString *)eventName now:(NSDate *)now;

@end

#endif /* PLSmartRules_h */
