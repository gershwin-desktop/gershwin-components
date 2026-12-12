/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "MailContacts.h"
#import "MailUtil.h"
#import <AddressBook/AddressBook.h>

/* folded up front: GNUstep base finds nothing when case and diacritic insensitive search are combined */
static NSString *
folded(NSString *s)
{
	return [s stringByFoldingWithOptions: NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale: nil];
}

/* the card's addresses, its primary one first */
static NSArray *
addresses_of(ABPerson *p)
{
	ABMultiValue *list = [p valueForProperty: kABEmailProperty];
	NSMutableArray *r = [NSMutableArray array];
	NSString *primary = [list primaryIdentifier];
	NSUInteger first = primary != nil ? [list indexForIdentifier: primary] : NSNotFound;
	if (first != NSNotFound && [[list valueAtIndex: first] length] > 0) {
		[r addObject: [list valueAtIndex: first]];
	}
	NSUInteger i;
	for (i = 0; i < [list count]; i++) {
		NSString *a = [list valueAtIndex: i];
		if (i != first && [a isKindOfClass: [NSString class]] && [a length] > 0) {
			[r addObject: a];
		}
	}
	return r;
}

/* the name a card is written to under: none for a card that only has its address */
static NSString *
name_of(ABPerson *p)
{
	BOOL named = [p valueForProperty: kABFirstNameProperty] != nil || [p valueForProperty: kABLastNameProperty] != nil
	    || [p valueForProperty: kABOrganizationProperty] != nil;
	return named ? ABPersonDisplayName(p) : nil;
}

NSArray *
MailContactCompletions(ABAddressBook *book, NSString *prefix, int limit)
{
	NSMutableArray *names = [NSMutableArray array], *bare = [NSMutableArray array];
	NSString *p = folded([prefix stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]);
	if ([p length] == 0 || limit <= 0) {
		return names;
	}
	NSArray *people = [[book people] sortedArrayUsingComparator: ^NSComparisonResult(id a, id b) {
		return [ABPersonSortName(a) localizedCaseInsensitiveCompare: ABPersonSortName(b)];
	}];
	NSEnumerator *e = [people objectEnumerator];
	ABPerson *person;
	while ((person = [e nextObject]) != nil) {
		NSString *name = name_of(person);
		BOOL byName = name != nil && [folded(name) hasPrefix: p];
		NSEnumerator *ae = [addresses_of(person) objectEnumerator];
		NSString *a;
		while ((a = [ae nextObject]) != nil) {
			if (byName) {
				[names addObject: MailFormatAddress(name, a)];
			} else if ([folded(a) hasPrefix: p]) {
				[bare addObject: a];
			}
		}
	}
	/* names before bare addresses: what was typed was more likely a name */
	[names addObjectsFromArray: bare];
	if ((int)[names count] > limit) {
		[names removeObjectsInRange: NSMakeRange(limit, [names count] - limit)];
	}
	return names;
}

ABPerson *
MailContactForAddress(ABAddressBook *book, NSString *addr)
{
	if ([addr length] == 0) {
		return nil;
	}
	ABSearchElement *s = [ABPerson searchElementForProperty: kABEmailProperty label: nil key: nil value: addr
	    comparison: kABEqualCaseInsensitive];
	NSArray *found = [book recordsMatchingSearchElement: s];
	return [found count] > 0 ? [found objectAtIndex: 0] : nil;
}

ABPerson *
MailContactAdd(ABAddressBook *book, NSString *name, NSString *addr, BOOL *added)
{
	if (added != NULL) {
		*added = NO;
	}
	addr = [addr stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
	if ([addr length] == 0) {
		return nil;
	}
	ABPerson *known = MailContactForAddress(book, addr);
	if (known != nil) {
		return known;
	}
	ABPerson *p = [[[ABPerson alloc] init] autorelease];
	name = [name stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
	NSRange comma = [name rangeOfString: @","];
	NSString *first = nil, *last = nil;
	if (comma.location != NSNotFound) {
		/* "Jones, Carol": last name first */
		last = [[name substringToIndex: comma.location] stringByTrimmingCharactersInSet:
		    [NSCharacterSet whitespaceCharacterSet]];
		first = [[name substringFromIndex: NSMaxRange(comma)] stringByTrimmingCharactersInSet:
		    [NSCharacterSet whitespaceCharacterSet]];
	} else if ([name length] > 0) {
		/* the first word is the first name, the rest ("van der Berg") the last */
		NSRange space = [name rangeOfString: @" "];
		first = space.location == NSNotFound ? name : [name substringToIndex: space.location];
		last = space.location == NSNotFound ? nil : [[name substringFromIndex: NSMaxRange(space)]
		    stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
	}
	if ([first length] > 0) {
		[p setValue: first forProperty: kABFirstNameProperty];
	}
	if ([last length] > 0) {
		[p setValue: last forProperty: kABLastNameProperty];
	}
	ABMutableMultiValue *list = [[[ABMutableMultiValue alloc] init] autorelease];
	[list addValue: addr withLabel: kABEmailWorkLabel];
	[p setValue: list forProperty: kABEmailProperty];
	if (![book addRecord: p] || ![book save]) {
		return nil;
	}
	if (added != NULL) {
		*added = YES;
	}
	return p;
}

/* one person at one address, unless the address came already */
static void
add_address(NSMutableArray *r, NSMutableSet *seen, ABPerson *p, NSString *a)
{
	if ([a length] == 0 || [seen containsObject: [a lowercaseString]]) {
		return;
	}
	[seen addObject: [a lowercaseString]];
	[r addObject: MailFormatAddress(name_of(p), a)];
}

NSArray *
MailContactAddresses(NSArray *people, NSArray *groups)
{
	NSMutableArray *r = [NSMutableArray array];
	NSMutableSet *seen = [NSMutableSet set];
	NSEnumerator *e = [people objectEnumerator];
	ABPerson *p;
	while ((p = [e nextObject]) != nil) {
		if ([p isKindOfClass: [ABPerson class]]) {
			NSArray *all = addresses_of(p);
			add_address(r, seen, p, [all count] > 0 ? [all objectAtIndex: 0] : nil);
		}
	}
	NSEnumerator *ge = [groups objectEnumerator];
	ABGroup *g;
	while ((g = [ge nextObject]) != nil) {
		NSEnumerator *me = [[g members] objectEnumerator];
		while ((p = [me nextObject]) != nil) {
			ABMultiValue *list = [p valueForProperty: kABEmailProperty];
			NSString *ident = [g distributionIdentifierForProperty: kABEmailProperty person: p];
			NSUInteger i = ident != nil ? [list indexForIdentifier: ident] : NSNotFound;
			add_address(r, seen, p, i != NSNotFound ? [list valueAtIndex: i] : nil);
		}
	}
	return r;
}
