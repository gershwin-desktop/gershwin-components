/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLSmartRules.h"
#import "PLPhoto.h"
#import "PLEdits.h"

static NSCalendar *gregorian(void)
{
    NSCalendar *c = [[NSCalendar alloc] initWithCalendarIdentifier:NSGregorianCalendar];
    [c setTimeZone:[NSTimeZone defaultTimeZone]];
    return c;
}

/// "YYYY-MM-DD" as the start of that day, local time.
static NSDate *dayFromString(NSString *s)
{
    int y, m, d;
    if (s == nil || sscanf([s UTF8String], "%d-%d-%d", &y, &m, &d) != 3 || m < 1 || m > 12 || d < 1 || d > 31) {
        return nil;
    }
    NSDateComponents *c = [[NSDateComponents alloc] init];
    [c setYear:y];
    [c setMonth:m];
    [c setDay:d];
    return [gregorian() dateFromComponents:c];
}

static NSDate *startOfDay(NSDate *date)
{
    NSCalendar *cal = gregorian();
    NSDateComponents *c = [cal components:NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit
                                 fromDate:date];
    return [cal dateFromComponents:c];
}

@implementation PLSmartRule

+ (instancetype)ruleWithField:(PLRuleField)field op:(PLRuleOperator)op value:(NSString *)value
{
    PLSmartRule *r = [[self alloc] init];
    r.field = field;
    r.op = op;
    r.value = value;
    return r;
}

- (id)copyWithZone:(NSZone *)zone
{
    PLSmartRule *r = [PLSmartRule ruleWithField:_field op:_op value:_value];
    r.unit = _unit;
    return r;
}

+ (NSArray *)fields
{
    return @[@(PLRuleFieldRating), @(PLRuleFieldKeyword), @(PLRuleFieldTitle), @(PLRuleFieldDescription),
             @(PLRuleFieldEvent), @(PLRuleFieldDateTaken), @(PLRuleFieldCamera), @(PLRuleFieldEdited)];
}

+ (NSArray *)operatorsForField:(PLRuleField)field
{
    switch (field) {
    case PLRuleFieldRating:
        return @[@(PLRuleIsGreaterThan), @(PLRuleIs), @(PLRuleIsNot), @(PLRuleIsLessThan)];
    case PLRuleFieldKeyword:
        return @[@(PLRuleIs), @(PLRuleIsNot), @(PLRuleContains)];
    case PLRuleFieldDateTaken:
        return @[@(PLRuleIsInTheLast), @(PLRuleIsNotInTheLast), @(PLRuleIsBefore), @(PLRuleIsAfter), @(PLRuleIs)];
    case PLRuleFieldEdited:
        return @[@(PLRuleIs), @(PLRuleIsNot)];
    default:
        return @[@(PLRuleContains), @(PLRuleDoesNotContain), @(PLRuleIs), @(PLRuleIsNot), @(PLRuleStartsWith)];
    }
}

+ (NSString *)nameOfField:(PLRuleField)field
{
    switch (field) {
    case PLRuleFieldRating: return NSLocalizedString(@"Rating", nil);
    case PLRuleFieldKeyword: return NSLocalizedString(@"Keyword", nil);
    case PLRuleFieldTitle: return NSLocalizedString(@"Title", nil);
    case PLRuleFieldDescription: return NSLocalizedString(@"Description", nil);
    case PLRuleFieldEvent: return NSLocalizedString(@"Event", nil);
    case PLRuleFieldDateTaken: return NSLocalizedString(@"Date Taken", nil);
    case PLRuleFieldCamera: return NSLocalizedString(@"Camera", nil);
    case PLRuleFieldEdited: return NSLocalizedString(@"Photo", nil);
    }
    return @"";
}

+ (NSString *)nameOfOperator:(PLRuleOperator)op
{
    switch (op) {
    case PLRuleIs: return NSLocalizedString(@"is", nil);
    case PLRuleIsNot: return NSLocalizedString(@"is not", nil);
    case PLRuleContains: return NSLocalizedString(@"contains", nil);
    case PLRuleDoesNotContain: return NSLocalizedString(@"does not contain", nil);
    case PLRuleStartsWith: return NSLocalizedString(@"starts with", nil);
    case PLRuleIsGreaterThan: return NSLocalizedString(@"is more than", nil);
    case PLRuleIsLessThan: return NSLocalizedString(@"is less than", nil);
    case PLRuleIsInTheLast: return NSLocalizedString(@"is in the last", nil);
    case PLRuleIsNotInTheLast: return NSLocalizedString(@"is not in the last", nil);
    case PLRuleIsBefore: return NSLocalizedString(@"is before", nil);
    case PLRuleIsAfter: return NSLocalizedString(@"is after", nil);
    }
    return @"";
}

+ (NSString *)nameOfUnit:(PLRuleUnit)unit
{
    switch (unit) {
    case PLRuleUnitDays: return NSLocalizedString(@"days", nil);
    case PLRuleUnitWeeks: return NSLocalizedString(@"weeks", nil);
    case PLRuleUnitMonths: return NSLocalizedString(@"months", nil);
    case PLRuleUnitYears: return NSLocalizedString(@"years", nil);
    }
    return @"";
}

static BOOL matchText(NSString *text, PLRuleOperator op, NSString *value)
{
    NSString *t = [text lowercaseString] ?: @"";
    NSString *v = [value lowercaseString] ?: @"";
    switch (op) {
    case PLRuleIs:
        return [t isEqual:v];
    case PLRuleIsNot:
        return ![t isEqual:v];
    case PLRuleContains:
        return [v length] == 0 || [t rangeOfString:v].location != NSNotFound;
    case PLRuleDoesNotContain:
        return [v length] == 0 || [t rangeOfString:v].location == NSNotFound;
    case PLRuleStartsWith:
        return [t hasPrefix:v];
    default:
        return NO;
    }
}

- (NSDate *)startOfPeriodBefore:(NSDate *)now
{
    NSDateComponents *c = [[NSDateComponents alloc] init];
    NSInteger n = MAX(0, [_value integerValue]);
    switch (_unit) {
    case PLRuleUnitDays: [c setDay:-n]; break;
    case PLRuleUnitWeeks: [c setDay:-7 * n]; break;
    case PLRuleUnitMonths: [c setMonth:-n]; break;
    case PLRuleUnitYears: [c setYear:-n]; break;
    }
    return [gregorian() dateByAddingComponents:c toDate:now options:0];
}

- (BOOL)matchesPhoto:(PLPhoto *)photo eventName:(NSString *)eventName now:(NSDate *)now
{
    switch (_field) {
    case PLRuleFieldRating: {
        NSInteger v = [_value integerValue];
        switch (_op) {
        case PLRuleIs: return photo.rating == v;
        case PLRuleIsNot: return photo.rating != v;
        case PLRuleIsGreaterThan: return photo.rating > v;
        case PLRuleIsLessThan: return photo.rating < v;
        default: return NO;
        }
    }
    case PLRuleFieldKeyword: {
        NSString *v = [_value lowercaseString] ?: @"";
        BOOL has = NO;
        for (NSString *k in photo.keywords) {
            NSString *l = [k lowercaseString];
            if (_op == PLRuleContains ? ([v length] == 0 || [l rangeOfString:v].location != NSNotFound)
                                      : [l isEqual:v]) {
                has = YES;
                break;
            }
        }
        return _op == PLRuleIsNot ? !has : has;
    }
    case PLRuleFieldTitle:
        return matchText([photo displayTitle], _op, _value);
    case PLRuleFieldDescription:
        return matchText(photo.photoDescription, _op, _value);
    case PLRuleFieldEvent:
        return matchText(eventName, _op, _value);
    case PLRuleFieldCamera:
        return matchText([photo cameraName], _op, _value);
    case PLRuleFieldEdited:
        return _op == PLRuleIsNot ? [photo.edits isOriginal] : ![photo.edits isOriginal];
    case PLRuleFieldDateTaken: {
        NSDate *taken = photo.dateTaken;
        if (taken == nil) {
            return _op == PLRuleIsNotInTheLast;
        }
        switch (_op) {
        case PLRuleIsInTheLast:
            return [taken compare:[self startOfPeriodBefore:now]] != NSOrderedAscending;
        case PLRuleIsNotInTheLast:
            return [taken compare:[self startOfPeriodBefore:now]] == NSOrderedAscending;
        case PLRuleIsBefore: {
            NSDate *day = dayFromString(_value);
            return day != nil && [taken compare:day] == NSOrderedAscending;
        }
        case PLRuleIsAfter: {
            // After the whole of that day
            NSDate *day = dayFromString(_value);
            NSDate *next = [day dateByAddingTimeInterval:36 * 3600];
            return day != nil && [taken compare:startOfDay(next)] != NSOrderedAscending;
        }
        case PLRuleIs: {
            NSDate *day = dayFromString(_value);
            return day != nil && [startOfDay(taken) isEqual:day];
        }
        default:
            return NO;
        }
    }
    }
    return NO;
}

- (NSDictionary *)propertyList
{
    return @{@"field": @(_field), @"op": @(_op), @"value": _value ?: @"", @"unit": @(_unit)};
}

@end

@implementation PLSmartRules

- (instancetype)init
{
    self = [super init];
    if (self) {
        _matchAll = YES;
        _rules = @[];
    }
    return self;
}

- (id)copyWithZone:(NSZone *)zone
{
    PLSmartRules *r = [[PLSmartRules alloc] init];
    r.matchAll = _matchAll;
    NSMutableArray *rules = [NSMutableArray array];
    for (PLSmartRule *rule in _rules) {
        [rules addObject:[rule copy]];
    }
    r.rules = rules;
    return r;
}

+ (instancetype)rulesWithPropertyList:(id)plist
{
    PLSmartRules *r = [[self alloc] init];
    if (![plist isKindOfClass:[NSDictionary class]]) {
        return r;
    }
    r.matchAll = ![plist[@"match"] isEqual:@"any"];
    NSMutableArray *rules = [NSMutableArray array];
    for (NSDictionary *d in plist[@"rules"]) {
        if (![d isKindOfClass:[NSDictionary class]]) {
            continue;
        }
        PLSmartRule *rule = [PLSmartRule ruleWithField:[d[@"field"] integerValue] op:[d[@"op"] integerValue]
                                                 value:[d[@"value"] description]];
        rule.unit = [d[@"unit"] integerValue];
        [rules addObject:rule];
    }
    r.rules = rules;
    return r;
}

- (NSDictionary *)propertyList
{
    NSMutableArray *rules = [NSMutableArray array];
    for (PLSmartRule *rule in _rules) {
        [rules addObject:[rule propertyList]];
    }
    return @{@"match": _matchAll ? @"all" : @"any", @"rules": rules};
}

- (BOOL)matchesPhoto:(PLPhoto *)photo eventName:(NSString *)eventName now:(NSDate *)now
{
    if ([_rules count] == 0) {
        return YES;
    }
    for (PLSmartRule *rule in _rules) {
        BOOL m = [rule matchesPhoto:photo eventName:eventName now:now];
        if (_matchAll && !m) {
            return NO;
        }
        if (!_matchAll && m) {
            return YES;
        }
    }
    return _matchAll;
}

@end
