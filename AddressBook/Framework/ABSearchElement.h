/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * A condition on cards or groups, or several of them joined with and/or.
 * -[ABPerson searchElementForProperty:...] and
 * -[ABGroup searchElementForProperty:...] make the simple ones.
 */

#import <Foundation/Foundation.h>
#import <AddressBook/ABTypedefs.h>

@class ABRecord;

@interface ABSearchElement : NSObject
{
@protected
	Class _recordClass;
	NSString *_property;
	NSString *_label;
	NSString *_key;
	id _value;
	ABSearchComparison _comparison;
	ABSearchConjunction _conjunction;
	NSArray *_children;
}

+ (ABSearchElement *)searchElementForConjunction:(ABSearchConjunction)conjunction children:(NSArray *)children;
- (BOOL)matchesRecord:(ABRecord *)record;

@end
