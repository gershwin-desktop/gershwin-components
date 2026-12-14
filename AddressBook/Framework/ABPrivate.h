/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * What the framework's classes tell each other; not installed.
 */

#import <AddressBook/ABTypedefs.h>
#import <AddressBook/ABMultiValue.h>
#import <AddressBook/ABRecord.h>
#import <AddressBook/ABPerson.h>
#import <AddressBook/ABGroup.h>
#import <AddressBook/ABAddressBook.h>

/* Text of the framework, from its own table: it shows in other programs too */
#define ABLocalized(s) NSLocalizedStringFromTableInBundle(s, nil, [NSBundle bundleForClass: [ABAddressBook class]], nil)

ABPropertyType ABTypeOfValue(id value);
NSString *ABNewIdentifier(void);
/* lower case without accents, for searches that ignore both */
NSString *ABFoldedString(NSString *s);
/* Whether value may be stored in a property of type */
BOOL ABValueFitsType(id value, ABPropertyType type);
NSDate *ABNow(void);

@interface ABMultiValue ()
- (id)initWithIdentifiers:(NSArray *)identifiers values:(NSArray *)values labels:(NSArray *)labels primaryIdentifier:(NSString *)primary;
@end

@interface ABMultiValue (ABPrivate)
- (NSArray *)ab_identifiers;
- (NSArray *)ab_values;
- (NSArray *)ab_labels;
- (NSString *)ab_storedPrimaryIdentifier;
@end

@interface ABRecord (ABPrivate)
/* A record read from the store, with the identifier it was saved with */
- (id)initWithStoredUniqueId:(NSString *)uniqueId values:(NSDictionary *)values;
- (NSDictionary *)ab_values;
- (ABAddressBook *)ab_addressBook;
- (void)ab_setAddressBook:(ABAddressBook *)book;
/* The table of properties and their types of the record's class */
+ (NSMutableDictionary *)ab_propertyTable;
- (void)ab_changed;
/* The record as another program saved it */
- (void)ab_replaceValues:(NSDictionary *)values;
@end

@interface ABPerson (ABPrivate)
- (NSData *)ab_imageData;
- (void)ab_setImageDataQuietly:(NSData *)data;
@end

@interface ABGroup (ABPrivate)
- (NSArray *)ab_memberIds;
- (NSArray *)ab_subgroupIds;
- (NSDictionary *)ab_distribution;
- (void)ab_setMemberIds:(NSArray *)members subgroupIds:(NSArray *)subgroups distribution:(NSDictionary *)distribution;
- (void)ab_forgetRecordWithId:(NSString *)uniqueId;
@end

@interface ABAddressBook (ABPrivate)
/* Called by a record of this book whenever it changes */
- (void)ab_recordChanged:(ABRecord *)record;
/* The custom properties changed (addPropertiesAndTypes:) */
- (void)ab_propertiesChanged;
@end

/* The vCard codec: a card's values and picture from one vCard and back */
@interface ABVCard : NSObject
/* Each vCard in data as a dictionary: @"UID", @"Values" (property -> value), @"Image" */
+ (NSArray *)cardsFromData:(NSData *)data;
+ (NSString *)stringFromUniqueId:(NSString *)uniqueId values:(NSDictionary *)values image:(NSData *)image;
@end
