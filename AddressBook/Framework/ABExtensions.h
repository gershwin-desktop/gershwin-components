/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * What the desktop's programs need beyond the common address book API.
 */

#import <Foundation/Foundation.h>

@class ABPerson, ABGroup;

/* Where the address book keeps its files; ADDRESSBOOK_DIR in the environment wins */
NSString *ABAddressBookDirectory(void);

/* The name a card goes by: company or person, in the chosen name order */
NSString *ABPersonDisplayName(ABPerson *person);

/* The key the card list sorts by: last name first (first name first when the
 * ABSortByFirstName default is set), or the company */
NSString *ABPersonSortName(ABPerson *person);

/* The card of people that card is most likely a copy of: one with the same
 * name (case ignored), or sharing an email address; nil if none */
ABPerson *ABPersonFindDuplicate(NSArray *people, ABPerson *card);

/* Every card of the vCards in data, none of them in an address book */
NSArray *ABPeopleFromVCardData(NSData *data);

/* The cards as one vCard file */
NSData *ABVCardDataFromPeople(NSArray *people);

/* An ABPersonView changed its card while editing (object: the view) */
extern NSString * const ABPersonViewDidChangePersonNotification;

/* Asks the Address Book application to show (and maybe edit) records: the
 * application reads this when it starts and listens for it while it runs */
extern NSString * const ABShowRecordsNotification;
void ABShowRecordsInAddressBook(NSArray *uniqueIds, BOOL edit);
