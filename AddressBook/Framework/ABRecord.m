/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ABPrivate.h"
#import <AddressBook/ABGlobals.h>

BOOL ABValueFitsType(id value, ABPropertyType type)
{
	if (value == nil || type == kABErrorInProperty) {
		return NO;
	}
	if (type & kABMultiValueMask) {
		if (![value isKindOfClass: [ABMultiValue class]]) {
			return NO;
		}
		/* an empty list has no type of its own and fits every list */
		return [value count] == 0 || [value propertyType] == type;
	}
	ABPropertyType t = ABTypeOfValue(value);
	if ((type == kABIntegerProperty || type == kABRealProperty) && [value isKindOfClass: [NSNumber class]]) {
		return YES;
	}
	return t == type;
}

/* Now, in whole seconds: what a saved card can hold, so that reading it back changes nothing */
NSDate *ABNow(void)
{
	return [NSDate dateWithTimeIntervalSinceReferenceDate: floor([NSDate timeIntervalSinceReferenceDate])];
}

static NSError *record_error(NSInteger code, NSString *property)
{
	NSDictionary *info = @{ NSLocalizedDescriptionKey: [NSString stringWithFormat: ABLocalized(@"The value of %@ cannot be set."), property] };
	return [NSError errorWithDomain: ABAddressBookErrorDomain code: code userInfo: info];
}

@implementation ABRecord

+ (NSMutableDictionary *)ab_propertyTable
{
	return nil;
}

- (id)init
{
	if ((self = [super init]) != nil) {
		_values = [NSMutableDictionary dictionary];
		_uniqueId = [NSString stringWithFormat: @"%@:%@", ABNewIdentifier(), NSStringFromClass([self class])];
		NSDate *now = ABNow();
		_values[kABCreationDateProperty] = now;
		_values[kABModificationDateProperty] = now;
	}
	return self;
}

- (id)initWithAddressBook:(ABAddressBook *)addressBook
{
	if ((self = [self init]) != nil && addressBook != nil) {
		[addressBook addRecord: self];
	}
	return self;
}

- (id)initWithStoredUniqueId:(NSString *)uniqueId values:(NSDictionary *)values
{
	if ((self = [super init]) != nil) {
		_values = values != nil ? [values mutableCopy] : [NSMutableDictionary dictionary];
		[_values removeObjectForKey: kABUIDProperty];
		_uniqueId = [uniqueId copy];
		if (_uniqueId == nil) {
			_uniqueId = [NSString stringWithFormat: @"%@:%@", ABNewIdentifier(), NSStringFromClass([self class])];
		}
	}
	return self;
}

- (NSDictionary *)ab_values
{
	return _values;
}

- (void)ab_replaceValues:(NSDictionary *)values
{
	_values = [values mutableCopy];
	[_values removeObjectForKey: kABUIDProperty];
}

- (ABAddressBook *)ab_addressBook
{
	return _addressBook;
}

- (void)ab_setAddressBook:(ABAddressBook *)book
{
	_addressBook = book;
}

- (void)ab_changed
{
	_values[kABModificationDateProperty] = ABNow();
	[_addressBook ab_recordChanged: self];
}

- (id)valueForProperty:(NSString *)property
{
	if (property == nil) {
		return nil;
	}
	if ([property isEqualToString: kABUIDProperty]) {
		return _uniqueId;
	}
	id value = _values[property];
	/* a list handed out must not change under the record */
	if ([value isKindOfClass: [ABMutableMultiValue class]]) {
		return [value copy];
	}
	return value;
}

- (BOOL)setValue:(id)value forProperty:(NSString *)property error:(NSError **)error
{
	if (property == nil || [property isEqualToString: kABUIDProperty]) {
		if (error != NULL) {
			*error = record_error(ABPropertyReadOnlyError, property);
		}
		return NO;
	}
	if (value == nil) {
		return [self removeValueForProperty: property];
	}
	NSNumber *type = [[[self class] ab_propertyTable] objectForKey: property];
	if (type == nil) {
		if (error != NULL) {
			*error = record_error(ABPropertyUnsupportedBySourceError, property);
		}
		return NO;
	}
	if (!ABValueFitsType(value, [type integerValue])) {
		if (error != NULL) {
			*error = record_error(ABPropertyValueValidationError, property);
		}
		return NO;
	}
	_values[property] = [value isKindOfClass: [ABMultiValue class]] ? [value copy] : value;
	[self ab_changed];
	return YES;
}

- (BOOL)setValue:(id)value forProperty:(NSString *)property
{
	return [self setValue: value forProperty: property error: NULL];
}

- (BOOL)removeValueForProperty:(NSString *)property
{
	if (property == nil || [property isEqualToString: kABUIDProperty]) {
		return NO;
	}
	if (_values[property] != nil) {
		[_values removeObjectForKey: property];
		[self ab_changed];
	}
	return YES;
}

- (BOOL)isReadOnly
{
	return NO;
}

- (NSString *)uniqueId
{
	return _uniqueId;
}

- (NSString *)description
{
	return [NSString stringWithFormat: @"<%@ %@ %@>", NSStringFromClass([self class]), _uniqueId, _values];
}

@end

/* Adds and removes properties of a class's table; the shared address book keeps them */
NSInteger ABAddPropertiesToTable(NSMutableDictionary *table, NSDictionary *properties)
{
	NSInteger added = 0;
	for (NSString *name in properties) {
		if (table[name] == nil && [properties[name] respondsToSelector: @selector(integerValue)]) {
			table[name] = @([properties[name] integerValue]);
			added++;
		}
	}
	if (added > 0) {
		[[ABAddressBook sharedAddressBook] ab_propertiesChanged];
	}
	return added;
}

NSInteger ABRemovePropertiesFromTable(NSMutableDictionary *table, NSArray *properties, NSSet *builtIn)
{
	NSInteger removed = 0;
	for (NSString *name in properties) {
		/* the standard properties stay */
		if (table[name] != nil && ![builtIn containsObject: name]) {
			[table removeObjectForKey: name];
			removed++;
		}
	}
	if (removed > 0) {
		[[ABAddressBook sharedAddressBook] ab_propertiesChanged];
	}
	return removed;
}
