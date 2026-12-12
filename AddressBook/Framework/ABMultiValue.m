/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AddressBook/ABMultiValue.h>
#import "ABPrivate.h"

ABPropertyType ABTypeOfValue(id value)
{
	if ([value isKindOfClass: [NSString class]]) {
		return kABStringProperty;
	}
	if ([value isKindOfClass: [NSDate class]]) {
		return kABDateProperty;
	}
	if ([value isKindOfClass: [NSDateComponents class]]) {
		return kABDateComponentsProperty;
	}
	if ([value isKindOfClass: [NSNumber class]]) {
		const char *t = [value objCType];
		/* floats and doubles are reals, every other number an integer */
		return (t[0] == 'f' || t[0] == 'd') ? kABRealProperty : kABIntegerProperty;
	}
	if ([value isKindOfClass: [NSArray class]]) {
		return kABArrayProperty;
	}
	if ([value isKindOfClass: [NSDictionary class]]) {
		return kABDictionaryProperty;
	}
	if ([value isKindOfClass: [NSData class]]) {
		return kABDataProperty;
	}
	if ([value isKindOfClass: [ABMultiValue class]]) {
		ABPropertyType inner = [(ABMultiValue *)value propertyType];
		return inner == kABErrorInProperty ? kABErrorInProperty : (inner | kABMultiValueMask);
	}
	return kABErrorInProperty;
}

NSString *ABNewIdentifier(void)
{
	return [[NSUUID UUID] UUIDString];
}

@implementation ABMultiValue

- (id)init
{
	return [self initWithIdentifiers: nil values: nil labels: nil primaryIdentifier: nil];
}

- (id)initWithIdentifiers:(NSArray *)identifiers values:(NSArray *)values labels:(NSArray *)labels primaryIdentifier:(NSString *)primary
{
	if ((self = [super init]) != nil) {
		_identifiers = identifiers != nil ? [identifiers mutableCopy] : [NSMutableArray array];
		_values = values != nil ? [values mutableCopy] : [NSMutableArray array];
		_labels = labels != nil ? [labels mutableCopy] : [NSMutableArray array];
		/* a list read from a damaged file must still have one identifier per value */
		while ([_identifiers count] < [_values count]) {
			[_identifiers addObject: ABNewIdentifier()];
		}
		while ([_labels count] < [_values count]) {
			[_labels addObject: @""];
		}
		_primaryIdentifier = [primary copy];
	}
	return self;
}

- (id)copyWithZone:(NSZone *)zone
{
	return [[ABMultiValue allocWithZone: zone] initWithIdentifiers: _identifiers values: _values
		labels: _labels primaryIdentifier: _primaryIdentifier];
}

- (id)mutableCopyWithZone:(NSZone *)zone
{
	return [[ABMutableMultiValue allocWithZone: zone] initWithIdentifiers: _identifiers values: _values
		labels: _labels primaryIdentifier: _primaryIdentifier];
}

- (NSUInteger)count
{
	return [_values count];
}

- (id)valueAtIndex:(NSUInteger)index
{
	return index < [_values count] ? _values[index] : nil;
}

- (NSString *)labelAtIndex:(NSUInteger)index
{
	return index < [_labels count] ? _labels[index] : nil;
}

- (NSString *)identifierAtIndex:(NSUInteger)index
{
	return index < [_identifiers count] ? _identifiers[index] : nil;
}

- (NSUInteger)indexForIdentifier:(NSString *)identifier
{
	return identifier != nil ? [_identifiers indexOfObject: identifier] : NSNotFound;
}

- (NSString *)primaryIdentifier
{
	/* with no choice made, the first value counts as the primary one */
	if (_primaryIdentifier != nil && [_identifiers containsObject: _primaryIdentifier]) {
		return _primaryIdentifier;
	}
	return [_identifiers count] > 0 ? _identifiers[0] : nil;
}

- (ABPropertyType)propertyType
{
	ABPropertyType type = kABErrorInProperty;
	for (id v in _values) {
		ABPropertyType t = ABTypeOfValue(v);
		if (type != kABErrorInProperty && t != type) {
			return kABErrorInProperty;
		}
		type = t;
	}
	return type == kABErrorInProperty ? kABErrorInProperty : (type | kABMultiValueMask);
}

- (id)valueForIdentifier:(NSString *)identifier
{
	return [self valueAtIndex: [self indexForIdentifier: identifier]];
}

- (id)labelForIdentifier:(NSString *)identifier
{
	return [self labelAtIndex: [self indexForIdentifier: identifier]];
}

- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(__unsafe_unretained id [])buffer count:(NSUInteger)len
{
	return [_values countByEnumeratingWithState: state objects: buffer count: len];
}

- (BOOL)isEqual:(id)other
{
	if (![other isKindOfClass: [ABMultiValue class]]) {
		return NO;
	}
	ABMultiValue *o = other;
	NSString *p1 = [self primaryIdentifier], *p2 = [o primaryIdentifier];
	return [_values isEqual: o->_values] && [_labels isEqual: o->_labels] && [_identifiers isEqual: o->_identifiers]
		&& ((p1 == nil && p2 == nil) || [p1 isEqual: p2]);
}

- (NSUInteger)hash
{
	return [_values hash];
}

- (NSString *)description
{
	NSMutableString *s = [NSMutableString stringWithString: @"("];
	for (NSUInteger i = 0; i < [_values count]; i++) {
		[s appendFormat: @"%@%@: %@", i > 0 ? @", " : @"", _labels[i], _values[i]];
	}
	[s appendString: @")"];
	return s;
}

@end

@implementation ABMultiValue (ABPrivate)

- (NSArray *)ab_identifiers
{
	return _identifiers;
}

- (NSArray *)ab_values
{
	return _values;
}

- (NSArray *)ab_labels
{
	return _labels;
}

- (NSString *)ab_storedPrimaryIdentifier
{
	return _primaryIdentifier;
}

@end

@implementation ABMutableMultiValue

- (NSString *)addValue:(id)value withLabel:(NSString *)label
{
	return [self insertValue: value withLabel: label atIndex: [_values count]];
}

- (NSString *)insertValue:(id)value withLabel:(NSString *)label atIndex:(NSUInteger)index
{
	if (value == nil || index > [_values count]) {
		return nil;
	}
	NSString *identifier = ABNewIdentifier();
	[_values insertObject: value atIndex: index];
	[_labels insertObject: label != nil ? [label copy] : @"" atIndex: index];
	[_identifiers insertObject: identifier atIndex: index];
	return identifier;
}

- (BOOL)removeValueAndLabelAtIndex:(NSUInteger)index
{
	if (index >= [_values count]) {
		return NO;
	}
	if ([_identifiers[index] isEqual: _primaryIdentifier]) {
		_primaryIdentifier = nil;
	}
	[_values removeObjectAtIndex: index];
	[_labels removeObjectAtIndex: index];
	[_identifiers removeObjectAtIndex: index];
	return YES;
}

- (BOOL)replaceValueAtIndex:(NSUInteger)index withValue:(id)value
{
	if (value == nil || index >= [_values count]) {
		return NO;
	}
	[_values replaceObjectAtIndex: index withObject: value];
	return YES;
}

- (BOOL)replaceLabelAtIndex:(NSUInteger)index withLabel:(NSString *)label
{
	if (index >= [_labels count]) {
		return NO;
	}
	[_labels replaceObjectAtIndex: index withObject: label != nil ? [label copy] : @""];
	return YES;
}

- (BOOL)setPrimaryIdentifier:(NSString *)identifier
{
	if (identifier == nil || ![_identifiers containsObject: identifier]) {
		return NO;
	}
	_primaryIdentifier = [identifier copy];
	return YES;
}

@end
