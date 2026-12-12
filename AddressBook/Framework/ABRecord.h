/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * A card (ABPerson) or a group (ABGroup): a set of named properties.
 */

#import <Foundation/Foundation.h>
#import <AddressBook/ABTypedefs.h>

@class ABAddressBook;

@interface ABRecord : NSObject
{
@protected
	NSMutableDictionary *_values;
	NSString *_uniqueId;
	__weak ABAddressBook *_addressBook;
}

/* A record of no address book yet; -[ABAddressBook addRecord:] takes it in */
- (id)init;
/* A record that is in addressBook at once */
- (id)initWithAddressBook:(ABAddressBook *)addressBook;

- (id)valueForProperty:(NSString *)property;
- (BOOL)setValue:(id)value forProperty:(NSString *)property error:(NSError **)error;
- (BOOL)setValue:(id)value forProperty:(NSString *)property;
- (BOOL)removeValueForProperty:(NSString *)property;
- (BOOL)isReadOnly;

@end

@interface ABRecord (ABRecord_Convenience)
- (NSString *)uniqueId;
@end
