/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * The user's address book: every card and group, kept as vCard files in
 * ~/Library/Address Book. All programs share it; when one saves, the others
 * get kABDatabaseChangedExternallyNotification.
 */

#import <Foundation/Foundation.h>
#import <AddressBook/ABTypedefs.h>

@class ABPerson, ABRecord, ABSearchElement;

@interface ABAddressBook : NSObject

/* The one address book of this program */
+ (ABAddressBook *)sharedAddressBook;
/* Another view of the same cards, with changes of its own until it saves */
+ (ABAddressBook *)addressBook;

- (NSArray *)recordsMatchingSearchElement:(ABSearchElement *)search;

- (BOOL)save;
- (BOOL)saveAndReturnError:(NSError **)error;
- (BOOL)hasUnsavedChanges;

/* The user's own card */
- (ABPerson *)me;
- (void)setMe:(ABPerson *)moi;

- (ABRecord *)recordForUniqueId:(NSString *)uniqueId;
- (BOOL)addRecord:(ABRecord *)record error:(NSError **)error;
- (BOOL)addRecord:(ABRecord *)record;
- (BOOL)removeRecord:(ABRecord *)record error:(NSError **)error;
- (BOOL)removeRecord:(ABRecord *)record;

- (NSArray *)people;
- (NSArray *)groups;

/* kABPersonRecordType or kABGroupRecordType */
- (NSString *)recordClassFromUniqueId:(NSString *)uniqueId;
/* An address dictionary as lines in the order of its country */
- (NSAttributedString *)formattedAddressFromDictionary:(NSDictionary *)address;
/* The user's country, lowercase ("us", "de") */
- (NSString *)defaultCountryCode;
/* kABFirstNameFirst or kABLastNameFirst */
- (NSInteger)defaultNameOrdering;

@end
