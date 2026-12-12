/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Cards to vCards and back, and the vCards other programs write.
 */

#import "ObjectTesting.h"
#import <AddressBook/AddressBook.h>

static NSData *data(NSString *s)
{
	return [s dataUsingEncoding: NSUTF8StringEncoding];
}

int main(void)
{
	@autoreleasepool {
		START_SET("a card and back")
		ABPerson *p = [[ABPerson alloc] init];
		[p setValue: @"Jane" forProperty: kABFirstNameProperty];
		[p setValue: @"Doe; Smith" forProperty: kABLastNameProperty];
		[p setValue: @"Dr." forProperty: kABTitleProperty];
		[p setValue: @"Example, Inc." forProperty: kABOrganizationProperty];
		[p setValue: @"Research" forProperty: kABDepartmentProperty];
		[p setValue: @"Two lines\nof notes" forProperty: kABNoteProperty];
		ABMutableMultiValue *mails = [[ABMutableMultiValue alloc] init];
		[mails addValue: @"jane@example.net" withLabel: kABEmailHomeLabel];
		NSString *work = [mails addValue: @"jane@example.org" withLabel: kABEmailWorkLabel];
		[mails addValue: @"jd@example.com" withLabel: @"club"];
		[mails setPrimaryIdentifier: work];
		[p setValue: mails forProperty: kABEmailProperty];
		ABMutableMultiValue *phones = [[ABMutableMultiValue alloc] init];
		[phones addValue: @"+1 555 0100" withLabel: kABPhoneMobileLabel];
		[phones addValue: @"+1 555 0101" withLabel: kABPhoneWorkFAXLabel];
		[p setValue: phones forProperty: kABPhoneProperty];
		ABMutableMultiValue *addr = [[ABMutableMultiValue alloc] init];
		[addr addValue: @{ kABAddressStreetKey: @"1 Main St\nSuite 2", kABAddressCityKey: @"Springfield",
			kABAddressZIPKey: @"62701", kABAddressCountryCodeKey: @"us" } withLabel: kABHomeLabel];
		[p setValue: addr forProperty: kABAddressProperty];
		ABMutableMultiValue *im = [[ABMutableMultiValue alloc] init];
		[im addValue: @{ kABInstantMessageServiceKey: kABInstantMessageServiceJabber,
			kABInstantMessageUsernameKey: @"jane@example.net" } withLabel: kABHomeLabel];
		[p setValue: im forProperty: kABInstantMessageProperty];
		NSDate *bday = [NSDate dateWithString: @"1980-04-02 12:00:00 +0000"];
		[p setValue: bday forProperty: kABBirthdayProperty];
		[ABPerson addPropertiesAndTypes: @{ @"FavoriteColor": @(kABStringProperty) }];
		[p setValue: @"green" forProperty: @"FavoriteColor"];
		unsigned char png[] = { 0x89, 'P', 'N', 'G', 1, 2, 3 };
		[p setImageData: [NSData dataWithBytes: png length: sizeof png]];

		NSData *card = [p vCardRepresentation];
		NSString *text = [[NSString alloc] initWithData: card encoding: NSUTF8StringEncoding];
		PASS([text hasPrefix: @"BEGIN:VCARD\r\nVERSION:3.0\r\n"], "a vCard 3.0 with CRLF lines");
		PASS([text rangeOfString: @"N:Doe\\; Smith;Jane;;Dr.;"].location != NSNotFound, "the name, its semicolon escaped");
		PASS([text rangeOfString: @"ORG:Example\\, Inc.;Research"].location != NSNotFound, "company and department");
		PASS([text rangeOfString: @"TEL;TYPE=CELL"].location != NSNotFound, "a mobile number is a cell phone");
		PASS([text rangeOfString: @"TEL;TYPE=WORK,FAX"].location != NSNotFound, "a work fax");
		PASS([text rangeOfString: @"X-ABLabel:club"].location != NSNotFound, "a label of its own goes in an item");
		PASS([text rangeOfString: @"BDAY:1980-04-02"].location != NSNotFound, "the birthday");
		PASS([text rangeOfString: @"X-AB-PROPERTY;X-NAME=FavoriteColor;VALUE=text:green"].location != NSNotFound,
			"a text of a program's own is written as text");
		PASS([text rangeOfString: @"X-AB-PROPERTY;X-NAME=CreationDate;VALUE=date-time:"].location != NSNotFound,
			"a date as a date");

		ABPerson *back = [[ABPerson alloc] initWithVCardRepresentation: card];
		PASS(back != nil, "the vCard reads back");
		PASS(![[back uniqueId] isEqual: [p uniqueId]], "as a new card");
		PASS_EQUAL([back valueForProperty: kABLastNameProperty], @"Doe; Smith", "the last name");
		PASS_EQUAL([back valueForProperty: kABTitleProperty], @"Dr.", "the title");
		PASS_EQUAL([back valueForProperty: kABNoteProperty], @"Two lines\nof notes", "the note");
		PASS_EQUAL([back valueForProperty: kABDepartmentProperty], @"Research", "the department");
		ABMultiValue *bm = [back valueForProperty: kABEmailProperty];
		PASS([bm count] == 3, "the addresses");
		PASS_EQUAL([bm labelAtIndex: 2], @"club", "with their labels");
		PASS_EQUAL([bm valueForIdentifier: [bm primaryIdentifier]], @"jane@example.org", "and the primary one");
		PASS_EQUAL([bm identifierAtIndex: 1], [mails identifierAtIndex: 1], "and their identifiers");
		ABMultiValue *bp = [back valueForProperty: kABPhoneProperty];
		PASS_EQUAL([bp labelAtIndex: 0], kABPhoneMobileLabel, "a mobile number");
		PASS_EQUAL([bp labelAtIndex: 1], kABPhoneWorkFAXLabel, "a work fax");
		NSDictionary *ba = [[back valueForProperty: kABAddressProperty] valueAtIndex: 0];
		PASS_EQUAL(ba[kABAddressStreetKey], @"1 Main St\nSuite 2", "a street of two lines");
		PASS_EQUAL(ba[kABAddressCountryCodeKey], @"us", "the country code");
		NSDictionary *bi = [[back valueForProperty: kABInstantMessageProperty] valueAtIndex: 0];
		PASS_EQUAL(bi[kABInstantMessageServiceKey], kABInstantMessageServiceJabber, "the chat service");
		PASS_EQUAL(bi[kABInstantMessageUsernameKey], @"jane@example.net", "and name");
		PASS_EQUAL([back valueForProperty: kABBirthdayProperty], bday, "the birthday");
		PASS_EQUAL([back valueForProperty: @"FavoriteColor"], @"green", "a property of a program's own");
		PASS_EQUAL([back valueForProperty: kABCreationDateProperty], [p valueForProperty: kABCreationDateProperty],
			"the date the card was made");
		PASS_EQUAL([back imageData], [p imageData], "the picture");
		END_SET("a card and back")

		START_SET("vCards of other programs")
		NSString *v21 = @"BEGIN:VCARD\r\nVERSION:2.1\r\nN:M\xc3\xbcller;J\xc3\xbcrgen\r\n"
			"TEL;HOME;VOICE:030 1234\r\nTEL;CELL:0170 1234\r\n"
			"NOTE;ENCODING=QUOTED-PRINTABLE;CHARSET=ISO-8859-1:Gr=FC=DFe=0D=0A=\r\naus Berlin\r\n"
			"EMAIL;PREF;INTERNET:juergen@example.de\r\nEND:VCARD\r\n";
		ABPerson *old = [[ABPerson alloc] initWithVCardRepresentation: data(v21)];
		PASS_EQUAL([old valueForProperty: kABLastNameProperty], @"Müller", "vCard 2.1 in UTF-8");
		PASS_EQUAL([[old valueForProperty: kABPhoneProperty] labelAtIndex: 0], kABHomeLabel, "bare types of vCard 2.1");
		PASS_EQUAL([[old valueForProperty: kABPhoneProperty] labelAtIndex: 1], kABPhoneMobileLabel, "a cell phone");
		PASS_EQUAL([old valueForProperty: kABNoteProperty], @"Grüße\r\naus Berlin",
			"quoted-printable in Latin 1 over two lines");

		NSString *v30 = @"BEGIN:VCARD\nVERSION:3.0\nFN:Max Mustermann\nORG:Muster AG\n"
			"item1.EMAIL;type=INTERNET;type=pref:max@example.com\nitem1.X-ABLabel:_$!<Other>!$_\n"
			"item2.ADR;type=WORK:;;Musterweg 2;K\xc3\xb6ln;;50667;Deutschland\nitem2.X-ABADR:de\n"
			"URL;type=WORK:https://example.com/\nNOTE:A long note that was folded by the program that wr\n"
			" ote it.\nX-ABShowAs:COMPANY\nPHOTO;ENCODING=b;TYPE=JPEG:/9j/4AA=\nEND:VCARD\n"
			"BEGIN:VCARD\nVERSION:4.0\nFN:Erika\nBDAY:--0412\nTEL;VALUE=uri;TYPE=work:tel:+49-221-1234\n"
			"IMPP:xmpp:erika@example.org\nEND:VCARD\n";
		NSArray *people = ABPeopleFromVCardData(data(v30));
		PASS([people count] == 2, "two vCards in one file");
		ABPerson *max = people[0];
		PASS_EQUAL([max valueForProperty: kABFirstNameProperty], @"Max", "a formatted name only gives first");
		PASS_EQUAL([max valueForProperty: kABLastNameProperty], @"Mustermann", "and last name");
		PASS_EQUAL([[max valueForProperty: kABEmailProperty] labelAtIndex: 0], @"other", "a label in an item");
		NSDictionary *ma = [[max valueForProperty: kABAddressProperty] valueAtIndex: 0];
		PASS_EQUAL(ma[kABAddressCityKey], @"Köln", "the city of an address");
		PASS_EQUAL(ma[kABAddressCountryCodeKey], @"de", "the country code of an item");
		PASS_EQUAL([max valueForProperty: kABNoteProperty], @"A long note that was folded by the program that wrote it.",
			"a folded line");
		PASS([[max valueForProperty: kABPersonFlags] integerValue] == kABShowAsCompany, "a company card");
		PASS([[max imageData] length] == 5, "the picture");
		ABPerson *erika = people[1];
		NSDateComponents *c = [erika valueForProperty: kABBirthdayComponentsProperty];
		PASS([c month] == 4 && [c day] == 12, "a birthday of no year");
		PASS_EQUAL([[erika valueForProperty: kABPhoneProperty] valueAtIndex: 0], @"+49-221-1234", "a tel: number");
		NSDictionary *ei = [[erika valueForProperty: kABInstantMessageProperty] valueAtIndex: 0];
		PASS_EQUAL(ei[kABInstantMessageServiceKey], kABInstantMessageServiceJabber, "an xmpp chat name");
		PASS([[ABPerson alloc] initWithVCardRepresentation: data(@"not a card")] == nil, "no vCard, no card");
		END_SET("vCards of other programs")

		START_SET("long lines")
		ABPerson *l = [[ABPerson alloc] init];
		NSMutableString *note = [NSMutableString string];
		for (int i = 0; i < 40; i++) {
			[note appendString: @"äbc "];
		}
		[l setValue: note forProperty: kABNoteProperty];
		NSString *t = [[NSString alloc] initWithData: [l vCardRepresentation] encoding: NSUTF8StringEncoding];
		BOOL folded = YES;
		for (NSString *line in [t componentsSeparatedByString: @"\r\n"]) {
			if ([line length] > 75) {
				folded = NO;
			}
		}
		PASS(folded, "no line is longer than 75 characters");
		PASS_EQUAL([[[ABPerson alloc] initWithVCardRepresentation: [l vCardRepresentation]] valueForProperty: kABNoteProperty],
			note, "and the folded text reads back the same");
		END_SET("long lines")
	}
	return 0;
}
