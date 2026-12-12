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

/* The key the card list sorts by (last name first, or the company) */
NSString *ABPersonSortName(ABPerson *person);

/* Every card of the vCards in data, none of them in an address book */
NSArray *ABPeopleFromVCardData(NSData *data);

/* The cards as one vCard file */
NSData *ABVCardDataFromPeople(NSArray *people);
