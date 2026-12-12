/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Saving the address book to its files and reading it again, and two
 * address books on the same files.
 */

#import "ObjectTesting.h"
#import <AddressBook/AddressBook.h>

@interface Listener : NSObject
@property (strong) NSNotification *last;
@end

@implementation Listener
- (void)heard:(NSNotification *)n
{
	self.last = n;
}
@end

int main(void)
{
	@autoreleasepool {
		NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
			[NSString stringWithFormat: @"ABStore-%d", getpid()]];
		NSFileManager *fm = [NSFileManager defaultManager];
		[fm removeItemAtPath: dir error: NULL];
		setenv("ADDRESSBOOK_DIR", [dir fileSystemRepresentation], 1);

		ABAddressBook *book = [ABAddressBook addressBook];
		ABPerson *jane = nil;
		NSString *second = nil;

		START_SET("saving")
		PASS([[book people] count] == 0, "a new address book is empty");
		jane = [[ABPerson alloc] init];
		[jane setValue: @"Jane" forProperty: kABFirstNameProperty];
		ABMutableMultiValue *m = [[ABMutableMultiValue alloc] init];
		[m addValue: @"jane@example.net" withLabel: kABHomeLabel];
		second = [m addValue: @"jane@example.org" withLabel: kABWorkLabel];
		[jane setValue: m forProperty: kABEmailProperty];
		PASS([book addRecord: jane], "a card goes in");
		PASS(![book addRecord: jane], "but only once");
		ABGroup *friends = [[ABGroup alloc] init];
		[friends setValue: @"Friends" forProperty: kABGroupNameProperty];
		[book addRecord: friends];
		[friends addMember: jane];
		[friends setDistributionIdentifier: second forProperty: kABEmailProperty person: jane];
		[book setMe: jane];
		PASS([book hasUnsavedChanges], "there are changes to save");
		Listener *listener = [Listener new];
		[[NSNotificationCenter defaultCenter] addObserver: listener selector: @selector(heard:)
			name: kABDatabaseChangedNotification object: book];
		PASS([book save], "they are saved");
		PASS(![book hasUnsavedChanges], "and none are left");
		PASS([[[listener.last userInfo] objectForKey: kABInsertedRecords] containsObject: [jane uniqueId]],
			"the book tells which cards came in");
		NSArray *files = [fm contentsOfDirectoryAtPath: [dir stringByAppendingPathComponent: @"People"] error: NULL];
		PASS([files count] == 1 && [[files[0] pathExtension] isEqual: @"vcf"], "a card is a vCard file");
		END_SET("saving")

		START_SET("reading")
		ABAddressBook *again = [ABAddressBook addressBook];
		PASS([[again people] count] == 1, "another book reads the card");
		ABPerson *j = (ABPerson *)[again recordForUniqueId: [jane uniqueId]];
		PASS_EQUAL([j valueForProperty: kABFirstNameProperty], @"Jane", "with its values");
		PASS_EQUAL([again me], j, "the user's own card");
		ABGroup *g = [[again groups] firstObject];
		PASS_EQUAL([g valueForProperty: kABGroupNameProperty], @"Friends", "the group");
		PASS([[g members] containsObject: j], "and its members");
		PASS_EQUAL([g distributionIdentifierForProperty: kABEmailProperty person: j], second,
			"and which address the group mails");
		PASS_EQUAL([again recordClassFromUniqueId: [g uniqueId]], kABGroupRecordType, "a group is a group");
		END_SET("reading")

		START_SET("two books")
		ABAddressBook *other = [ABAddressBook addressBook];
		[other people];
		Listener *outside = [Listener new];
		[[NSNotificationCenter defaultCenter] addObserver: outside selector: @selector(heard:)
			name: kABDatabaseChangedExternallyNotification object: other];
		ABPerson *mine = (ABPerson *)[book recordForUniqueId: [jane uniqueId]];
		[mine setValue: @"Janet" forProperty: kABFirstNameProperty];
		ABPerson *bob = [[ABPerson alloc] initWithAddressBook: book];
		[bob setValue: @"Bob" forProperty: kABFirstNameProperty];
		[book save];
		PASS([[[outside.last userInfo] objectForKey: kABUpdatedRecords] containsObject: [jane uniqueId]],
			"a book hears that another one changed a card");
		PASS([[[outside.last userInfo] objectForKey: kABInsertedRecords] containsObject: [bob uniqueId]],
			"and that it added one");
		ABPerson *seen = (ABPerson *)[other recordForUniqueId: [jane uniqueId]];
		PASS_EQUAL([seen valueForProperty: kABFirstNameProperty], @"Janet", "and has the change");
		[book removeRecord: bob];
		[book save];
		PASS([[[outside.last userInfo] objectForKey: kABDeletedRecords] containsObject: [bob uniqueId]],
			"and that it removed one");
		PASS([other recordForUniqueId: [bob uniqueId]] == nil, "which is gone there too");
		PASS([[fm contentsOfDirectoryAtPath: [dir stringByAppendingPathComponent: @"People"] error: NULL] count] == 1,
			"and its file is gone");

		/* a change not saved yet stays when another book saves */
		ABPerson *o = (ABPerson *)[other recordForUniqueId: [jane uniqueId]];
		[o setValue: @"unsaved" forProperty: kABNoteProperty];
		[mine setValue: @"Doe" forProperty: kABLastNameProperty];
		[book save];
		PASS_EQUAL([o valueForProperty: kABNoteProperty], @"unsaved", "a change not saved is kept");
		END_SET("two books")

		START_SET("files written by hand")
		NSString *card = @"BEGIN:VCARD\r\nVERSION:3.0\r\nFN:Dropped In\r\nEMAIL:in@example.com\r\nEND:VCARD\r\n";
		[card writeToFile: [dir stringByAppendingPathComponent: @"People/dropped.vcf"] atomically: YES
			encoding: NSUTF8StringEncoding error: NULL];
		ABAddressBook *fresh = [ABAddressBook addressBook];
		ABPerson *d = (ABPerson *)[fresh recordForUniqueId: @"dropped:ABPerson"];
		PASS_EQUAL([d valueForProperty: kABLastNameProperty], @"In", "a vCard put in the folder is a card");
		[d setValue: @"Dropped" forProperty: kABNoteProperty];
		PASS([fresh save], "and can be saved");
		PASS([fm fileExistsAtPath: [dir stringByAppendingPathComponent: @"People/dropped.vcf"]],
			"into the same file");
		END_SET("files written by hand")

		[fm removeItemAtPath: dir error: NULL];
	}
	return 0;
}
