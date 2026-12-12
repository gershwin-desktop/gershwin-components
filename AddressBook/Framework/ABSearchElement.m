/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ABPrivate.h"
#import <AddressBook/ABSearchElement.h>

@implementation ABSearchElement

- (id)initWithRecordClass:(Class)c property:(NSString *)property label:(NSString *)label key:(NSString *)key
	value:(id)value comparison:(ABSearchComparison)comparison
{
	if ((self = [super init]) != nil) {
		_recordClass = c;
		_property = [property copy];
		_label = [label copy];
		_key = [key copy];
		_value = value;
		_comparison = comparison;
	}
	return self;
}

+ (ABSearchElement *)searchElementForConjunction:(ABSearchConjunction)conjunction children:(NSArray *)children
{
	ABSearchElement *e = [[ABSearchElement alloc] init];
	e->_conjunction = conjunction;
	e->_children = [children copy];
	return e;
}

static BOOL is_negative(ABSearchComparison c)
{
	return c == kABNotEqual || c == kABNotEqualCaseInsensitive || c == kABDoesNotContainSubString
		|| c == kABDoesNotContainSubStringCaseInsensitive || c == kABNotWithinIntervalAroundToday
		|| c == kABNotWithinIntervalAroundTodayYearless || c == kABNotWithinIntervalFromToday
		|| c == kABNotWithinIntervalFromTodayYearless;
}

/* The positive comparison of a negative one ("does not contain" -> "contains") */
static ABSearchComparison positive(ABSearchComparison c)
{
	switch (c) {
	case kABNotEqual: return kABEqual;
	case kABNotEqualCaseInsensitive: return kABEqualCaseInsensitive;
	case kABDoesNotContainSubString: return kABContainsSubString;
	case kABDoesNotContainSubStringCaseInsensitive: return kABContainsSubStringCaseInsensitive;
	case kABNotWithinIntervalAroundToday: return kABWithinIntervalAroundToday;
	case kABNotWithinIntervalAroundTodayYearless: return kABWithinIntervalAroundTodayYearless;
	case kABNotWithinIntervalFromToday: return kABWithinIntervalFromToday;
	case kABNotWithinIntervalFromTodayYearless: return kABWithinIntervalFromTodayYearless;
	default: return c;
	}
}

static NSDate *date_of(id v)
{
	if ([v isKindOfClass: [NSDate class]]) {
		return v;
	}
	if ([v isKindOfClass: [NSDateComponents class]]) {
		NSDateComponents *c = [v copy];
		if ([c year] == NSDateComponentUndefined || [c year] == 0) {
			[c setYear: 2000];
		}
		return [[NSCalendar currentCalendar] dateFromComponents: c];
	}
	return nil;
}

/* The date moved into the year around now, for birthdays and the like */
static NSDate *this_years(NSDate *date, NSDate *now)
{
	NSCalendar *cal = [NSCalendar currentCalendar];
	NSDateComponents *d = [cal components: NSCalendarUnitMonth | NSCalendarUnitDay fromDate: date];
	NSDateComponents *n = [cal components: NSCalendarUnitYear fromDate: now];
	[d setYear: [n year]];
	NSDate *candidate = [cal dateFromComponents: d];
	/* nearest occurrence: a day in January is near when it is late December */
	NSTimeInterval half = 183 * 86400.0;
	if ([candidate timeIntervalSinceDate: now] < -half) {
		[d setYear: [n year] + 1];
		candidate = [cal dateFromComponents: d];
	} else if ([candidate timeIntervalSinceDate: now] > half) {
		[d setYear: [n year] - 1];
		candidate = [cal dateFromComponents: d];
	}
	return candidate;
}

static BOOL compare_one(id v, id target, ABSearchComparison c)
{
	if (v == nil) {
		return NO;
	}
	if (c >= kABWithinIntervalAroundToday) {
		NSDate *date = date_of(v);
		if (date == nil || ![target respondsToSelector: @selector(doubleValue)]) {
			return NO;
		}
		NSTimeInterval interval = [target doubleValue];
		NSDate *now = [NSDate date];
		if (c == kABWithinIntervalAroundTodayYearless || c == kABWithinIntervalFromTodayYearless) {
			date = this_years(date, now);
		}
		NSTimeInterval since = [date timeIntervalSinceDate: now];
		if (c == kABWithinIntervalAroundToday || c == kABWithinIntervalAroundTodayYearless) {
			return fabs(since) <= interval;
		}
		/* from today on: today itself counts */
		return since >= -86400.0 && since <= interval;
	}
	if (c == kABBitsInBitFieldMatch) {
		if (![v respondsToSelector: @selector(integerValue)] || ![target respondsToSelector: @selector(integerValue)]) {
			return NO;
		}
		NSInteger bits = [target integerValue];
		return ([v integerValue] & bits) == bits;
	}
	if ([v isKindOfClass: [NSString class]] && [target isKindOfClass: [NSString class]]) {
		NSStringCompareOptions insensitive = NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch;
		switch (c) {
		case kABEqual: return [v isEqualToString: target];
		case kABEqualCaseInsensitive: return [v compare: target options: insensitive] == NSOrderedSame;
		case kABContainsSubString: return [target length] == 0 || [v rangeOfString: target].location != NSNotFound;
		case kABContainsSubStringCaseInsensitive:
			return [target length] == 0 || [v rangeOfString: target options: insensitive].location != NSNotFound;
		/* compared as substrings: anchored searches with these options are unreliable */
		case kABPrefixMatch: return [v hasPrefix: target];
		case kABPrefixMatchCaseInsensitive:
			return [v length] >= [target length]
				&& [[v substringToIndex: [target length]] compare: target options: insensitive] == NSOrderedSame;
		case kABSuffixMatch: return [v hasSuffix: target];
		case kABSuffixMatchCaseInsensitive:
			return [v length] >= [target length]
				&& [[v substringFromIndex: [v length] - [target length]] compare: target options: insensitive] == NSOrderedSame;
		default: break;
		}
	}
	BOOL comparable = ([v isKindOfClass: [NSNumber class]] && [target isKindOfClass: [NSNumber class]])
		|| ([v isKindOfClass: [NSDate class]] && [target isKindOfClass: [NSDate class]])
		|| ([v isKindOfClass: [NSString class]] && [target isKindOfClass: [NSString class]]);
	if (!comparable) {
		return c == kABEqual ? [v isEqual: target] : NO;
	}
	NSComparisonResult r = [v compare: target];
	switch (c) {
	case kABEqual: case kABEqualCaseInsensitive: return r == NSOrderedSame;
	case kABLessThan: return r == NSOrderedAscending;
	case kABLessThanOrEqual: return r != NSOrderedDescending;
	case kABGreaterThan: return r == NSOrderedDescending;
	case kABGreaterThanOrEqual: return r != NSOrderedAscending;
	default: return NO;
	}
}

- (BOOL)matchesValue:(id)value comparison:(ABSearchComparison)c
{
	if ([value isKindOfClass: [ABMultiValue class]]) {
		ABMultiValue *list = value;
		for (NSUInteger i = 0; i < [list count]; i++) {
			if (_label != nil && ![[list labelAtIndex: i] isEqualToString: _label]) {
				continue;
			}
			if ([self matchesValue: [list valueAtIndex: i] comparison: c]) {
				return YES;
			}
		}
		return NO;
	}
	if (_key != nil && [value isKindOfClass: [NSDictionary class]]) {
		return compare_one(value[_key], _value, c);
	}
	if (_key == nil && [value isKindOfClass: [NSDictionary class]]) {
		/* without a key, any part of an address or a profile may match */
		for (id part in [value allValues]) {
			if (compare_one(part, _value, c)) {
				return YES;
			}
		}
		return NO;
	}
	return compare_one(value, _value, c);
}

- (BOOL)matchesRecord:(ABRecord *)record
{
	if (record == nil) {
		return NO;
	}
	if (_children != nil) {
		for (ABSearchElement *child in _children) {
			BOOL m = [child matchesRecord: record];
			if (_conjunction == kABSearchOr && m) {
				return YES;
			}
			if (_conjunction == kABSearchAnd && !m) {
				return NO;
			}
		}
		return _conjunction == kABSearchAnd;
	}
	if (_recordClass != Nil && ![record isKindOfClass: _recordClass]) {
		return NO;
	}
	id value = [record valueForProperty: _property];
	/* "does not contain" holds when no value contains it, a missing one included */
	if (is_negative(_comparison)) {
		return ![self matchesValue: value comparison: positive(_comparison)];
	}
	return [self matchesValue: value comparison: _comparison];
}

@end
