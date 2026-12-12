/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_MailContacts.m - what Mail takes from the address book: completing an
 * address, the card of a sender, Add Sender to Address Book and the
 * addresses of the Address Panel. Headless, in an address book of its own. */

#import <Foundation/Foundation.h>
#import <AddressBook/AddressBook.h>
#import "Testing.h"
#import "MailContacts.h"

static ABPerson *
card(ABAddressBook *book, NSString *first, NSString *last, NSArray *emails)
{
	ABPerson *p = [[[ABPerson alloc] init] autorelease];
	[p setValue: first forProperty: kABFirstNameProperty];
	[p setValue: last forProperty: kABLastNameProperty];
	if ([emails count] > 0) {
		ABMutableMultiValue *list = [[[ABMutableMultiValue alloc] init] autorelease];
		NSUInteger i;
		for (i = 0; i < [emails count]; i++) {
			[list addValue: [emails objectAtIndex: i] withLabel: i == 0 ? kABEmailWorkLabel : kABEmailHomeLabel];
		}
		[p setValue: list forProperty: kABEmailProperty];
	}
	[book addRecord: p];
	return p;
}

int
main(void)
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
	    [NSString stringWithFormat: @"t_MailContacts-%d", getpid()]];
	setenv("ADDRESSBOOK_DIR", [dir fileSystemRepresentation], 1);
	ABAddressBook *book = [ABAddressBook sharedAddressBook];

	ABPerson *jane = card(book, @"Jane", @"Appleby",
	    [NSArray arrayWithObjects: @"jane@example.net", @"jane.home@example.org", nil]);
	ABPerson *jo = card(book, @"Jo", @"Smith, Jr.", [NSArray arrayWithObject: @"jo@example.com"]);
	ABPerson *none = card(book, @"Nora", @"Nobody", nil);
	[book save];

	NSArray *c = MailContactCompletions(book, @"ja", 10);
	PASS([c count] == 2, "every address of a card whose name starts with the text");
	PASS_EQUAL([c objectAtIndex: 0], @"Jane Appleby <jane@example.net>", "the primary address first, with the name");
	PASS_EQUAL([c objectAtIndex: 1], @"Jane Appleby <jane.home@example.org>", "then the others");
	c = MailContactCompletions(book, @"JANE.H", 10);
	PASS([c count] == 1 && [[c objectAtIndex: 0] isEqualToString: @"jane.home@example.org"],
	    "an address starting with the text completes to the address, whatever the case");
	PASS_EQUAL([MailContactCompletions(book, @"jo", 10) objectAtIndex: 0], @"\"Jo Smith, Jr.\" <jo@example.com>",
	    "a name with a comma is quoted");
	PASS([MailContactCompletions(book, @"no", 10) count] == 0, "a card without an address completes to nothing");
	PASS([MailContactCompletions(book, @"j", 1) count] == 1, "no more than asked for");
	PASS([MailContactCompletions(book, @"", 10) count] == 0, "no text, no completions");

	PASS(MailContactForAddress(book, @"Jane.Home@Example.org") == jane, "a card is found by any of its addresses");
	PASS(MailContactForAddress(book, @"someone@example.net") == nil, "an unknown address has no card");

	BOOL added = YES;
	PASS(MailContactAdd(book, @"Jane A.", @"JANE@example.net", &added) == jane && !added,
	    "a sender with a card already is not added again");
	ABPerson *bob = MailContactAdd(book, @"Bob van der Berg", @"bob@example.org", &added);
	PASS(bob != nil && added, "a new sender becomes a card");
	PASS_EQUAL([bob valueForProperty: kABFirstNameProperty], @"Bob", "the first word is the first name");
	PASS_EQUAL([bob valueForProperty: kABLastNameProperty], @"van der Berg", "the rest is the last name");
	PASS_EQUAL([[bob valueForProperty: kABEmailProperty] valueAtIndex: 0], @"bob@example.org", "with the address");
	ABPerson *carol = MailContactAdd(book, @"Jones, Carol", @"carol@example.net", &added);
	PASS_EQUAL([carol valueForProperty: kABFirstNameProperty], @"Carol", "a name written last name first");
	PASS_EQUAL([carol valueForProperty: kABLastNameProperty], @"Jones", "is turned around");
	ABPerson *bare = MailContactAdd(book, nil, @"news@example.com", &added);
	PASS(bare != nil && [bare valueForProperty: kABFirstNameProperty] == nil, "a sender without a name gets a card too");
	PASS(MailContactAdd(book, @"Nobody", @"", &added) == nil, "no address, no card");
	PASS(![book hasUnsavedChanges], "the address book is saved");

	ABGroup *friends = [[[ABGroup alloc] init] autorelease];
	[friends setValue: @"Friends" forProperty: kABGroupNameProperty];
	[book addRecord: friends];
	[friends addMember: jane];
	[friends addMember: none];
	[friends addMember: bob];
	[friends setDistributionIdentifier: [[jane valueForProperty: kABEmailProperty] identifierAtIndex: 1]
	    forProperty: kABEmailProperty person: jane];
	NSArray *a = MailContactAddresses([NSArray arrayWithObjects: jo, none, bob, nil], [NSArray arrayWithObject: friends]);
	PASS([a count] == 3, "people without an address are left out, and nobody comes twice");
	PASS_EQUAL([a objectAtIndex: 0], @"\"Jo Smith, Jr.\" <jo@example.com>", "people at their primary address");
	PASS_EQUAL([a objectAtIndex: 2], @"Jane Appleby <jane.home@example.org>", "a group's member at the address it mails");

	[[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
	[pool release];
	return 0;
}
