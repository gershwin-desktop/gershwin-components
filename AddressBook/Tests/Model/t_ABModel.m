/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Lists of values, cards, groups and searches, in memory.
 */

#import "ObjectTesting.h"
#import <AddressBook/AddressBook.h>

int main(void)
{
	@autoreleasepool {
		NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
			[NSString stringWithFormat: @"ABModel-%d", getpid()]];
		setenv("ADDRESSBOOK_DIR", [dir fileSystemRepresentation], 1);
		ABAddressBook *book = [ABAddressBook addressBook];
		ABMutableMultiValue *mails = nil;
		ABGroup *friends = nil;

		START_SET("multi-values")
		mails = [[ABMutableMultiValue alloc] init];
		NSString *home = [mails addValue: @"jane@example.net" withLabel: kABEmailHomeLabel];
		NSString *work = [mails addValue: @"jane@example.org" withLabel: kABEmailWorkLabel];
		PASS([mails count] == 2, "two values");
		PASS(home != nil && work != nil && ![home isEqual: work], "each value has an identifier of its own");
		PASS_EQUAL([mails primaryIdentifier], home, "with no choice the first value is the primary one");
		PASS([mails setPrimaryIdentifier: work], "a value can be made primary");
		PASS_EQUAL([mails primaryIdentifier], work, "and is");
		PASS([mails propertyType] == kABMultiStringProperty, "a list of strings has the multi-string type");
		NSString *inserted = [mails insertValue: @"jd@example.com" withLabel: kABOtherLabel atIndex: 0];
		PASS([mails indexForIdentifier: work] == 2, "identifiers stay with their values when the list changes");
		PASS_EQUAL([mails valueForIdentifier: inserted], @"jd@example.com", "a value is found by its identifier");
		PASS([mails removeValueAndLabelAtIndex: 2], "a value can be removed");
		PASS([mails primaryIdentifier] != work, "the primary value removed, another takes its place");
		PASS(![mails setPrimaryIdentifier: @"no such"], "only an identifier of the list can be primary");
		ABMultiValue *copy = [mails copy];
		PASS(![copy isKindOfClass: [ABMutableMultiValue class]], "a copy cannot be changed");
		PASS_EQUAL(copy, mails, "and is equal to the list");
		NSUInteger n = 0;
		for (id v in copy) {
			n += [v isKindOfClass: [NSString class]] ? 1 : 0;
		}
		PASS(n == 2, "a list can be gone through value by value");
		ABMutableMultiValue *mixed = [[ABMutableMultiValue alloc] init];
		[mixed addValue: @"x" withLabel: @"a"];
		[mixed addValue: [NSDate date] withLabel: @"b"];
		PASS([mixed propertyType] == kABErrorInProperty, "a list of mixed types has no type");
		END_SET("multi-values")

		START_SET("cards")
		ABPerson *p = [[ABPerson alloc] init];
		PASS([[p uniqueId] length] > 0, "a new card has an identifier");
		PASS_EQUAL([p valueForProperty: kABUIDProperty], [p uniqueId], "which is also its UID property");
		PASS([p setValue: @"Jane" forProperty: kABFirstNameProperty], "a string property takes a string");
		PASS(![p setValue: @42 forProperty: kABFirstNameProperty], "but not a number");
		PASS(![p setValue: @"x" forProperty: kABEmailProperty], "a list property takes only a list");
		PASS([p setValue: mails forProperty: kABEmailProperty], "and does take one");
		[mails addValue: @"late@example.net" withLabel: kABOtherLabel];
		PASS([[p valueForProperty: kABEmailProperty] count] == 2, "a list changed after setting leaves the card alone");
		PASS(![p setValue: @"x" forProperty: @"NoSuchProperty"], "an unknown property cannot be set");
		PASS(![p setValue: @"x" forProperty: kABUIDProperty], "the identifier cannot be set");
		NSError *err = nil;
		PASS(![p setValue: @3 forProperty: kABLastNameProperty error: &err] && [[err domain] isEqual: ABAddressBookErrorDomain],
			"a refused value says why in the address book's error domain");
		PASS([[p valueForProperty: kABModificationDateProperty] isKindOfClass: [NSDate class]], "a card knows when it changed");
		PASS([p removeValueForProperty: kABFirstNameProperty] && [p valueForProperty: kABFirstNameProperty] == nil,
			"a value can be removed");
		PASS([ABPerson typeOfProperty: kABAddressProperty] == kABMultiDictionaryProperty, "addresses are a list of dictionaries");
		PASS([ABPerson addPropertiesAndTypes: @{ @"ShoeSize": @(kABIntegerProperty) }] == 1, "a program can add a property");
		PASS([ABPerson addPropertiesAndTypes: @{ @"ShoeSize": @(kABIntegerProperty) }] == 0, "only once");
		PASS([p setValue: @44 forProperty: @"ShoeSize"], "and set it");
		PASS([ABPerson removeProperties: @[kABFirstNameProperty]] == 0, "the standard properties stay");
		END_SET("cards")

		START_SET("names")
		ABPerson *q = [[ABPerson alloc] init];
		[q setValue: @"Jane" forProperty: kABFirstNameProperty];
		[q setValue: @"Doe" forProperty: kABLastNameProperty];
		[q setValue: @"Example Inc." forProperty: kABOrganizationProperty];
		PASS_EQUAL(ABPersonDisplayName(q), @"Jane Doe", "a person goes by first and last name");
		PASS_EQUAL(ABPersonSortName(q), @"Doe Jane", "and sorts by last name");
		[[NSUserDefaults standardUserDefaults] setBool: YES forKey: @"ABSortByFirstName"];
		PASS_EQUAL(ABPersonSortName(q), @"Jane Doe", "or by first name, when the user chose so");
		[[NSUserDefaults standardUserDefaults] removeObjectForKey: @"ABSortByFirstName"];
		[q setValue: @(kABShowAsCompany) forProperty: kABPersonFlags];
		PASS_EQUAL(ABPersonDisplayName(q), @"Example Inc.", "a company card goes by the company");
		[q setValue: @(kABLastNameFirst) forProperty: kABPersonFlags];
		PASS_EQUAL(ABPersonDisplayName(q), @"Doe Jane", "a card can put the last name first");
		ABPerson *anon = [[ABPerson alloc] init];
		ABMutableMultiValue *m = [[ABMutableMultiValue alloc] init];
		[m addValue: @"nobody@example.com" withLabel: kABOtherLabel];
		[anon setValue: m forProperty: kABEmailProperty];
		PASS_EQUAL(ABPersonDisplayName(anon), @"nobody@example.com", "a card of no name goes by its email address");

		ABPerson *jd = [[ABPerson alloc] init];
		[jd setValue: @"jane" forProperty: kABFirstNameProperty];
		[jd setValue: @"DOE" forProperty: kABLastNameProperty];
		ABPerson *other = [[ABPerson alloc] init];
		[other setValue: @"Max" forProperty: kABFirstNameProperty];
		ABMutableMultiValue *om = [[ABMutableMultiValue alloc] init];
		[om addValue: @"Nobody@Example.com" withLabel: kABWorkLabel];
		[other setValue: om forProperty: kABEmailProperty];
		ABPerson *blank = [[ABPerson alloc] init];
		NSArray *known = [NSArray arrayWithObjects: q, anon, nil];
		[q setValue: @0 forProperty: kABPersonFlags];
		PASS(ABPersonFindDuplicate(known, jd) == q, "a card of the same name, whatever the case, is a duplicate");
		PASS(ABPersonFindDuplicate(known, other) == anon, "so is one with the same email address");
		PASS(ABPersonFindDuplicate(known, blank) == nil, "an empty card is nobody's duplicate");
		PASS(ABPersonFindDuplicate([NSArray arrayWithObject: other], jd) == nil, "other names and addresses are not");
		END_SET("names")

		START_SET("groups")
		ABPerson *a = [[ABPerson alloc] initWithAddressBook: book];
		ABPerson *b = [[ABPerson alloc] initWithAddressBook: book];
		friends = [[ABGroup alloc] initWithAddressBook: book];
		ABGroup *close = [[ABGroup alloc] initWithAddressBook: book];
		[friends setValue: @"Friends" forProperty: kABGroupNameProperty];
		PASS([friends addMember: a] && [friends addMember: b], "people can be added to a group");
		PASS(![friends addMember: a], "but only once");
		PASS([[friends members] count] == 2, "the group has them");
		PASS([[a parentGroups] containsObject: friends], "a person knows the groups it is in");
		PASS([friends addSubgroup: close], "a group can hold a group");
		PASS(![close addSubgroup: friends], "but not one that holds it");
		PASS(![friends addSubgroup: friends], "nor itself");
		PASS([[close parentGroups] containsObject: friends], "a group knows the groups it is in");
		ABMutableMultiValue *am = [[ABMutableMultiValue alloc] init];
		[am addValue: @"a@example.net" withLabel: kABHomeLabel];
		NSString *second = [am addValue: @"a@example.org" withLabel: kABWorkLabel];
		[a setValue: am forProperty: kABEmailProperty];
		PASS_EQUAL([friends distributionIdentifierForProperty: kABEmailProperty person: a],
			[[a valueForProperty: kABEmailProperty] primaryIdentifier], "a group mails the primary address unless told");
		PASS([friends setDistributionIdentifier: second forProperty: kABEmailProperty person: a], "a group can use another");
		PASS_EQUAL([friends distributionIdentifierForProperty: kABEmailProperty person: a], second, "and does");
		PASS(![friends setDistributionIdentifier: @"none" forProperty: kABEmailProperty person: a],
			"only a value the person has");
		PASS([book removeRecord: b], "a person can be removed from the book");
		PASS(![[friends members] containsObject: b], "and is no longer in its groups");
		PASS([friends removeMember: a] && [[friends members] count] == 0, "a member can be removed");
		END_SET("groups")

		START_SET("searching")
		ABPerson *s = [[ABPerson alloc] initWithAddressBook: book];
		[s setValue: @"Zoe" forProperty: kABFirstNameProperty];
		[s setValue: @"Smith" forProperty: kABLastNameProperty];
		ABMutableMultiValue *sm = [[ABMutableMultiValue alloc] init];
		[sm addValue: @"zoe@example.net" withLabel: kABHomeLabel];
		[s setValue: sm forProperty: kABEmailProperty];
		ABMutableMultiValue *addr = [[ABMutableMultiValue alloc] init];
		[addr addValue: @{ kABAddressCityKey: @"Springfield", kABAddressCountryCodeKey: @"us" } withLabel: kABWorkLabel];
		[s setValue: addr forProperty: kABAddressProperty];

		ABSearchElement *e = [ABPerson searchElementForProperty: kABFirstNameProperty label: nil key: nil value: @"zo"
			comparison: kABPrefixMatchCaseInsensitive];
		PASS([e matchesRecord: s], "a prefix of any case matches");
		e = [ABPerson searchElementForProperty: kABEmailProperty label: nil key: nil value: @"example.net"
			comparison: kABSuffixMatch];
		PASS([e matchesRecord: s], "any value of a list can match");
		e = [ABPerson searchElementForProperty: kABEmailProperty label: kABWorkLabel key: nil value: @"zoe"
			comparison: kABContainsSubString];
		PASS(![e matchesRecord: s], "a label narrows the values that can match");
		e = [ABPerson searchElementForProperty: kABAddressProperty label: nil key: kABAddressCityKey value: @"springfield"
			comparison: kABEqualCaseInsensitive];
		PASS([e matchesRecord: s], "a key looks into addresses");
		ABSearchElement *noNote = [ABPerson searchElementForProperty: kABNoteProperty label: nil key: nil value: @"x"
			comparison: kABDoesNotContainSubString];
		PASS([noNote matchesRecord: s], "a missing value does not contain anything");
		ABSearchElement *jones = [ABPerson searchElementForProperty: kABLastNameProperty label: nil key: nil value: @"Jones"
			comparison: kABEqual];
		NSArray *both = [NSArray arrayWithObjects: e, jones, nil];
		PASS(![[ABSearchElement searchElementForConjunction: kABSearchAnd children: both] matchesRecord: s],
			"and needs every condition");
		PASS([[ABSearchElement searchElementForConjunction: kABSearchOr children: both] matchesRecord: s],
			"or needs one");
		ABSearchElement *groupName = [ABGroup searchElementForProperty: kABGroupNameProperty label: nil key: nil
			value: @"Friends" comparison: kABEqual];
		PASS(![groupName matchesRecord: s], "a search for groups finds no people");
		NSArray *found = [book recordsMatchingSearchElement: groupName];
		PASS([found count] == 1 && [found containsObject: friends], "the book finds the group");
		NSDate *soon = [NSDate dateWithTimeIntervalSinceNow: 3 * 86400];
		[s setValue: [soon dateByAddingTimeInterval: -30.0 * 365.25 * 86400] forProperty: kABBirthdayProperty];
		e = [ABPerson searchElementForProperty: kABBirthdayProperty label: nil key: nil value: @(7 * 86400)
			comparison: kABWithinIntervalFromTodayYearless];
		PASS([e matchesRecord: s], "a birthday next week is found whatever the year");
		[s setValue: @"Met at Caf\u00e9 M\u00fcller" forProperty: kABNoteProperty];
		e = [ABPerson searchElementForProperty: kABNoteProperty label: nil key: nil value: @"cafe MULL"
			comparison: kABContainsSubStringCaseInsensitive];
		PASS([e matchesRecord: s], "a search that ignores case also ignores accents");
		e = [ABPerson searchElementForProperty: kABNoteProperty label: nil key: nil value: @"MULLER"
			comparison: kABSuffixMatchCaseInsensitive];
		PASS([e matchesRecord: s], "so does a suffix search");
		END_SET("searching")

		START_SET("addresses")
		NSDictionary *de = @{ kABAddressStreetKey: @"Hauptstr. 1", kABAddressCityKey: @"Berlin", kABAddressZIPKey: @"10115",
			kABAddressCountryKey: @"Germany", kABAddressCountryCodeKey: @"de" };
		NSString *text = [[book formattedAddressFromDictionary: de] string];
		PASS([text hasPrefix: @"Hauptstr. 1\n10115 Berlin"], "a German address puts the postal code first");
		NSDictionary *us = @{ kABAddressStreetKey: @"1 Main St", kABAddressCityKey: @"Springfield", kABAddressStateKey: @"IL",
			kABAddressZIPKey: @"62701", kABAddressCountryCodeKey: @"us" };
		text = [[book formattedAddressFromDictionary: us] string];
		PASS([text hasPrefix: @"1 Main St\nSpringfield, IL 62701"], "a US address ends with state and ZIP");
		END_SET("addresses")

		[[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
	}
	return 0;
}
