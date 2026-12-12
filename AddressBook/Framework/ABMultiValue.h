/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * A list of labelled values (the email addresses, phone numbers, addresses
 * of a person). Each value has an identifier that stays the same while the
 * list changes, and one of them can be the primary one.
 */

#import <Foundation/Foundation.h>
#import <AddressBook/ABTypedefs.h>

@interface ABMultiValue : NSObject <NSCopying, NSMutableCopying, NSFastEnumeration>
{
@protected
	NSMutableArray *_identifiers;
	NSMutableArray *_values;
	NSMutableArray *_labels;
	NSString *_primaryIdentifier;
}

- (NSUInteger)count;
- (id)valueAtIndex:(NSUInteger)index;
- (NSString *)labelAtIndex:(NSUInteger)index;
- (NSString *)identifierAtIndex:(NSUInteger)index;
- (NSUInteger)indexForIdentifier:(NSString *)identifier;
- (NSString *)primaryIdentifier;
- (ABPropertyType)propertyType;
- (id)valueForIdentifier:(NSString *)identifier;
- (id)labelForIdentifier:(NSString *)identifier;

@end

@interface ABMutableMultiValue : ABMultiValue

- (NSString *)addValue:(id)value withLabel:(NSString *)label;
- (NSString *)insertValue:(id)value withLabel:(NSString *)label atIndex:(NSUInteger)index;
- (BOOL)removeValueAndLabelAtIndex:(NSUInteger)index;
- (BOOL)replaceValueAtIndex:(NSUInteger)index withValue:(id)value;
- (BOOL)replaceLabelAtIndex:(NSUInteger)index withLabel:(NSString *)label;
- (BOOL)setPrimaryIdentifier:(NSString *)identifier;

@end
