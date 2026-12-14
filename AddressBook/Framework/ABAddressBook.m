/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * The store: one vCard file per card in People, one property list per group
 * in Groups, and AddressBook.plist with the user's own card and the
 * properties programs added. A save writes only what changed, under a lock,
 * then rewrites .changed; every address book open on the same directory, in
 * this program or another, sees the new .changed and reads the files again.
 */

#import "ABPrivate.h"
#import <AddressBook/ABGlobals.h>
#import <AddressBook/ABSearchElement.h>
#import <AddressBook/ABExtensions.h>
#include <sys/file.h>
#include <fcntl.h>
#include <unistd.h>

static NSString * const ABStoreDidSaveNotification = @"ABAddressBookStoreDidSave";

NSString *ABAddressBookDirectory(void)
{
	/* read each time: a test sets it after the program started */
	const char *env = getenv("ADDRESSBOOK_DIR");
	if (env != NULL && env[0] != '\0') {
		return [[NSFileManager defaultManager] stringWithFileSystemRepresentation: env length: strlen(env)];
	}
	NSArray *libs = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES);
	NSString *lib = [libs count] > 0 ? libs[0] : [NSHomeDirectory() stringByAppendingPathComponent: @"Library"];
	return [lib stringByAppendingPathComponent: @"Address Book"];
}

/* The file name of a record: its identifier without the record type, safe for a path */
static NSString *file_stem(NSString *uniqueId)
{
	NSString *stem = uniqueId;
	NSRange colon = [stem rangeOfString: @":"];
	if (colon.location != NSNotFound) {
		stem = [stem substringToIndex: colon.location];
	}
	stem = [stem stringByReplacingOccurrencesOfString: @"/" withString: @"_"];
	if ([stem hasPrefix: @"."] || [stem length] == 0) {
		stem = [@"_" stringByAppendingString: stem];
	}
	return stem;
}

@implementation ABAddressBook
{
	NSString *_dir;
	NSMutableDictionary *_people;
	NSMutableDictionary *_groups;
	NSString *_meId;
	NSMutableSet *_inserted;
	NSMutableSet *_updated;
	NSMutableSet *_deleted;
	BOOL _metaChanged;
	BOOL _loaded;
	NSString *_seenStamp;
	BOOL _reloading;
}

static ABAddressBook *shared_book;

+ (ABAddressBook *)sharedAddressBook
{
	if (shared_book == nil) {
		shared_book = [[ABAddressBook alloc] initWithDirectory: ABAddressBookDirectory()];
	}
	return shared_book;
}

+ (ABAddressBook *)addressBook
{
	return [[ABAddressBook alloc] initWithDirectory: ABAddressBookDirectory()];
}

- (id)init
{
	return [self initWithDirectory: ABAddressBookDirectory()];
}

- (id)initWithDirectory:(NSString *)dir
{
	if ((self = [super init]) != nil) {
		_dir = [dir copy];
		_people = [NSMutableDictionary dictionary];
		_groups = [NSMutableDictionary dictionary];
		_inserted = [NSMutableSet set];
		_updated = [NSMutableSet set];
		_deleted = [NSMutableSet set];
		[[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(storeDidSave:)
			name: ABStoreDidSaveNotification object: nil];
		@try {
			[[NSDistributedNotificationCenter defaultCenter] addObserver: self selector: @selector(storeDidSave:)
				name: ABStoreDidSaveNotification object: _dir];
		} @catch (NSException *e) {
			/* without the notification server, changes of others show at the next look at the book */
		}
	}
	return self;
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver: self];
	@try {
		[[NSDistributedNotificationCenter defaultCenter] removeObserver: self];
	} @catch (NSException *e) {
	}
}

#pragma mark Reading the files

- (NSString *)pathOf:(NSString *)name
{
	return [_dir stringByAppendingPathComponent: name];
}

- (NSString *)currentStamp
{
	NSString *s = [NSString stringWithContentsOfFile: [self pathOf: @".changed"] encoding: NSUTF8StringEncoding error: NULL];
	return s != nil ? s : @"";
}

/* Every card and group as the files have them: uniqueId -> {Values, Image} or group dictionary */
- (void)readPeople:(NSMutableDictionary *)people groups:(NSMutableDictionary *)groups meta:(NSDictionary **)meta
{
	NSFileManager *fm = [NSFileManager defaultManager];
	NSString *peopleDir = [self pathOf: @"People"];
	for (NSString *name in [fm contentsOfDirectoryAtPath: peopleDir error: NULL]) {
		if (![[name pathExtension] isEqualToString: @"vcf"]) {
			continue;
		}
		NSData *data = [NSData dataWithContentsOfFile: [peopleDir stringByAppendingPathComponent: name]];
		NSArray *cards = [ABVCard cardsFromData: data];
		if ([cards count] == 0) {
			continue;
		}
		NSDictionary *card = cards[0];
		NSString *uid = card[@"UID"];
		if (uid == nil) {
			uid = [NSString stringWithFormat: @"%@:ABPerson", [name stringByDeletingPathExtension]];
		}
		people[uid] = card;
	}
	NSString *groupsDir = [self pathOf: @"Groups"];
	for (NSString *name in [fm contentsOfDirectoryAtPath: groupsDir error: NULL]) {
		if (![[name pathExtension] isEqualToString: @"plist"]) {
			continue;
		}
		NSDictionary *g = [NSDictionary dictionaryWithContentsOfFile: [groupsDir stringByAppendingPathComponent: name]];
		if ([g[@"UID"] isKindOfClass: [NSString class]]) {
			groups[g[@"UID"]] = g;
		}
	}
	*meta = [NSDictionary dictionaryWithContentsOfFile: [self pathOf: @"AddressBook.plist"]];
}

static NSDictionary *group_values(NSDictionary *g)
{
	NSMutableDictionary *values = [NSMutableDictionary dictionary];
	if ([g[@"Name"] isKindOfClass: [NSString class]]) {
		values[kABGroupNameProperty] = g[@"Name"];
	}
	if ([g[@"Created"] isKindOfClass: [NSDate class]]) {
		values[kABCreationDateProperty] = g[@"Created"];
	}
	if ([g[@"Modified"] isKindOfClass: [NSDate class]]) {
		values[kABModificationDateProperty] = g[@"Modified"];
	}
	if ([g[@"Values"] isKindOfClass: [NSDictionary class]]) {
		[values addEntriesFromDictionary: g[@"Values"]];
	}
	return values;
}

- (void)applyMeta:(NSDictionary *)meta
{
	_meId = [meta[@"Me"] isKindOfClass: [NSString class]] ? meta[@"Me"] : nil;
	/* properties other programs added: known to this one from now on */
	NSDictionary *pp = meta[@"PersonProperties"], *gp = meta[@"GroupProperties"];
	if ([pp isKindOfClass: [NSDictionary class]]) {
		for (NSString *k in pp) {
			if ([ABPerson ab_propertyTable][k] == nil) {
				[ABPerson ab_propertyTable][k] = pp[k];
			}
		}
	}
	if ([gp isKindOfClass: [NSDictionary class]]) {
		for (NSString *k in gp) {
			if ([ABGroup ab_propertyTable][k] == nil) {
				[ABGroup ab_propertyTable][k] = gp[k];
			}
		}
	}
}

- (void)load
{
	NSMutableDictionary *people = [NSMutableDictionary dictionary], *groups = [NSMutableDictionary dictionary];
	NSDictionary *meta = nil;
	_seenStamp = [self currentStamp];
	[self readPeople: people groups: groups meta: &meta];
	[self applyMeta: meta];
	for (NSString *uid in people) {
		ABPerson *p = [[ABPerson alloc] initWithStoredUniqueId: uid values: people[uid][@"Values"]];
		[p ab_setImageDataQuietly: people[uid][@"Image"]];
		[p ab_setAddressBook: self];
		_people[uid] = p;
	}
	for (NSString *uid in groups) {
		NSDictionary *g = groups[uid];
		ABGroup *group = [[ABGroup alloc] initWithStoredUniqueId: uid values: group_values(g)];
		[group ab_setMemberIds: g[@"Members"] subgroupIds: g[@"Subgroups"] distribution: g[@"Distribution"]];
		[group ab_setAddressBook: self];
		_groups[uid] = group;
	}
	_loaded = YES;
}

- (void)ensureLoaded
{
	if (!_loaded) {
		[self load];
	} else if (!_reloading && ![[self currentStamp] isEqualToString: _seenStamp]) {
		[self reloadChangedByOthers];
	}
}

/* Takes in what another address book saved; cards with changes not saved here keep them */
- (void)reloadChangedByOthers
{
	_reloading = YES;
	NSMutableDictionary *people = [NSMutableDictionary dictionary], *groups = [NSMutableDictionary dictionary];
	NSDictionary *meta = nil;
	_seenStamp = [self currentStamp];
	[self readPeople: people groups: groups meta: &meta];
	NSMutableArray *inserted = [NSMutableArray array], *updated = [NSMutableArray array], *deleted = [NSMutableArray array];
	NSSet *local = [[_inserted setByAddingObjectsFromSet: _updated] setByAddingObjectsFromSet: _deleted];

	for (NSString *uid in people) {
		if ([local containsObject: uid]) {
			continue;
		}
		ABPerson *p = _people[uid];
		NSDictionary *values = people[uid][@"Values"];
		if (p == nil) {
			p = [[ABPerson alloc] initWithStoredUniqueId: uid values: values];
			[p ab_setImageDataQuietly: people[uid][@"Image"]];
			[p ab_setAddressBook: self];
			_people[uid] = p;
			[inserted addObject: uid];
		} else if (![[p ab_values] isEqual: values] || !([p ab_imageData] == people[uid][@"Image"]
				|| [[p ab_imageData] isEqual: people[uid][@"Image"]])) {
			[p ab_replaceValues: values];
			[p ab_setImageDataQuietly: people[uid][@"Image"]];
			[updated addObject: uid];
		}
	}
	for (NSString *uid in [_people allKeys]) {
		if (people[uid] == nil && ![local containsObject: uid]) {
			[_people[uid] ab_setAddressBook: nil];
			[_people removeObjectForKey: uid];
			[deleted addObject: uid];
		}
	}
	for (NSString *uid in groups) {
		if ([local containsObject: uid]) {
			continue;
		}
		NSDictionary *g = groups[uid];
		ABGroup *group = _groups[uid];
		if (group == nil) {
			group = [[ABGroup alloc] initWithStoredUniqueId: uid values: group_values(g)];
			[group ab_setAddressBook: self];
			_groups[uid] = group;
			[inserted addObject: uid];
		} else {
			[group ab_replaceValues: group_values(g)];
			[updated addObject: uid];
		}
		[group ab_setMemberIds: g[@"Members"] subgroupIds: g[@"Subgroups"] distribution: g[@"Distribution"]];
	}
	for (NSString *uid in [_groups allKeys]) {
		if (groups[uid] == nil && ![local containsObject: uid]) {
			[_groups[uid] ab_setAddressBook: nil];
			[_groups removeObjectForKey: uid];
			[deleted addObject: uid];
		}
	}
	if (!_metaChanged) {
		[self applyMeta: meta];
	}
	_reloading = NO;
	if ([inserted count] + [updated count] + [deleted count] > 0) {
		NSMutableDictionary *info = [NSMutableDictionary dictionary];
		if ([inserted count] > 0) {
			info[kABInsertedRecords] = inserted;
		}
		if ([updated count] > 0) {
			info[kABUpdatedRecords] = updated;
		}
		if ([deleted count] > 0) {
			info[kABDeletedRecords] = deleted;
		}
		[[NSNotificationCenter defaultCenter] postNotificationName: kABDatabaseChangedExternallyNotification
			object: self userInfo: info];
	}
}

- (void)storeDidSave:(NSNotification *)note
{
	id saver = [note object];
	NSDictionary *info = [note userInfo];
	if (saver == self) {
		return;
	}
	if ([saver isKindOfClass: [ABAddressBook class]]) {
		/* another address book of this program */
		if (![info[@"Directory"] isEqual: _dir]) {
			return;
		}
	} else if (![saver isEqual: _dir] || [info[@"Process"] intValue] == getpid()) {
		/* the distributed copy of a save in this program: the local one did the work */
		return;
	}
	if (_loaded && ![[self currentStamp] isEqualToString: _seenStamp]) {
		[self reloadChangedByOthers];
	}
}

#pragma mark Writing the files

- (NSDictionary *)plistOfGroup:(ABGroup *)group
{
	NSMutableDictionary *values = [[group ab_values] mutableCopy];
	NSMutableDictionary *g = [NSMutableDictionary dictionaryWithObject: [group uniqueId] forKey: @"UID"];
	if (values[kABGroupNameProperty] != nil) {
		g[@"Name"] = values[kABGroupNameProperty];
	}
	if (values[kABCreationDateProperty] != nil) {
		g[@"Created"] = values[kABCreationDateProperty];
	}
	if (values[kABModificationDateProperty] != nil) {
		g[@"Modified"] = values[kABModificationDateProperty];
	}
	[values removeObjectsForKeys: @[kABGroupNameProperty, kABCreationDateProperty, kABModificationDateProperty]];
	/* properties of its own that a property list can hold */
	NSMutableDictionary *rest = [NSMutableDictionary dictionary];
	for (NSString *k in values) {
		if ([NSPropertyListSerialization propertyList: values[k] isValidForFormat: NSPropertyListXMLFormat_v1_0]) {
			rest[k] = values[k];
		}
	}
	if ([rest count] > 0) {
		g[@"Values"] = rest;
	}
	g[@"Members"] = [group ab_memberIds];
	g[@"Subgroups"] = [group ab_subgroupIds];
	g[@"Distribution"] = [group ab_distribution];
	return g;
}

static NSError *save_error(NSString *what)
{
	return [NSError errorWithDomain: ABAddressBookErrorDomain code: ABAddRecordsError
		userInfo: @{ NSLocalizedDescriptionKey: what }];
}

- (BOOL)saveAndReturnError:(NSError **)error
{
	if (![self hasUnsavedChanges]) {
		return YES;
	}
	NSFileManager *fm = [NSFileManager defaultManager];
	for (NSString *d in @[_dir, [self pathOf: @"People"], [self pathOf: @"Groups"]]) {
		if (![fm createDirectoryAtPath: d withIntermediateDirectories: YES attributes: nil error: NULL]) {
			if (error != NULL) {
				*error = save_error([NSString stringWithFormat: ABLocalized(@"The folder %@ could not be made."), d]);
			}
			return NO;
		}
	}
	int lock = open([[self pathOf: @".lock"] fileSystemRepresentation], O_CREAT | O_RDWR, 0600);
	if (lock >= 0) {
		flock(lock, LOCK_EX);
	}
	BOOL ok = YES;
	NSSet *changed = [_inserted setByAddingObjectsFromSet: _updated];
	for (NSString *uid in changed) {
		ABPerson *p = _people[uid];
		ABGroup *g = _groups[uid];
		if (p != nil) {
			NSString *path = [[self pathOf: @"People"] stringByAppendingPathComponent:
				[file_stem(uid) stringByAppendingPathExtension: @"vcf"]];
			ok = [[p vCardRepresentation] writeToFile: path atomically: YES] && ok;
		} else if (g != nil) {
			NSString *path = [[self pathOf: @"Groups"] stringByAppendingPathComponent:
				[file_stem(uid) stringByAppendingPathExtension: @"plist"]];
			ok = [[self plistOfGroup: g] writeToFile: path atomically: YES] && ok;
		}
	}
	for (NSString *uid in _deleted) {
		[fm removeItemAtPath: [[self pathOf: @"People"] stringByAppendingPathComponent:
			[file_stem(uid) stringByAppendingPathExtension: @"vcf"]] error: NULL];
		[fm removeItemAtPath: [[self pathOf: @"Groups"] stringByAppendingPathComponent:
			[file_stem(uid) stringByAppendingPathExtension: @"plist"]] error: NULL];
	}
	if (_metaChanged) {
		NSMutableDictionary *meta = [NSMutableDictionary dictionary];
		NSDictionary *old = [NSDictionary dictionaryWithContentsOfFile: [self pathOf: @"AddressBook.plist"]];
		if (old != nil) {
			[meta addEntriesFromDictionary: old];
		}
		if (_meId != nil) {
			meta[@"Me"] = _meId;
		} else {
			[meta removeObjectForKey: @"Me"];
		}
		meta[@"PersonProperties"] = [ABPerson ab_propertyTable];
		meta[@"GroupProperties"] = [ABGroup ab_propertyTable];
		ok = [meta writeToFile: [self pathOf: @"AddressBook.plist"] atomically: YES] && ok;
	}
	NSString *stamp = [NSString stringWithFormat: @"%d %@", getpid(), ABNewIdentifier()];
	[stamp writeToFile: [self pathOf: @".changed"] atomically: YES encoding: NSUTF8StringEncoding error: NULL];
	_seenStamp = stamp;
	if (lock >= 0) {
		flock(lock, LOCK_UN);
		close(lock);
	}
	if (!ok) {
		if (error != NULL) {
			*error = save_error(ABLocalized(@"Not every card could be written."));
		}
		return NO;
	}

	NSMutableDictionary *info = [NSMutableDictionary dictionary];
	if ([_inserted count] > 0) {
		info[kABInsertedRecords] = [_inserted allObjects];
	}
	if ([_updated count] > 0) {
		info[kABUpdatedRecords] = [_updated allObjects];
	}
	if ([_deleted count] > 0) {
		info[kABDeletedRecords] = [_deleted allObjects];
	}
	[_inserted removeAllObjects];
	[_updated removeAllObjects];
	[_deleted removeAllObjects];
	_metaChanged = NO;

	[[NSNotificationCenter defaultCenter] postNotificationName: kABDatabaseChangedNotification object: self userInfo: info];
	/* the other address books of this program, then those of other programs */
	NSDictionary *saved = @{ @"Directory": _dir, @"Process": @(getpid()) };
	[[NSNotificationCenter defaultCenter] postNotificationName: ABStoreDidSaveNotification object: self userInfo: saved];
	@try {
		[[NSDistributedNotificationCenter defaultCenter] postNotificationName: ABStoreDidSaveNotification
			object: _dir userInfo: saved deliverImmediately: YES];
	} @catch (NSException *e) {
	}
	return YES;
}

- (BOOL)save
{
	return [self saveAndReturnError: NULL];
}

- (BOOL)hasUnsavedChanges
{
	return [_inserted count] > 0 || [_updated count] > 0 || [_deleted count] > 0 || _metaChanged;
}

- (void)ab_recordChanged:(ABRecord *)record
{
	if (_reloading) {
		return;
	}
	NSString *uid = [record uniqueId];
	if (![_inserted containsObject: uid]) {
		[_updated addObject: uid];
	}
}

- (void)ab_propertiesChanged
{
	_metaChanged = YES;
}

#pragma mark The records

- (ABPerson *)me
{
	[self ensureLoaded];
	return _meId != nil ? _people[_meId] : nil;
}

- (void)setMe:(ABPerson *)moi
{
	[self ensureLoaded];
	NSString *uid = moi != nil && _people[[moi uniqueId]] == moi ? [moi uniqueId] : nil;
	if ((uid == nil && _meId == nil) || [uid isEqual: _meId]) {
		return;
	}
	_meId = uid;
	_metaChanged = YES;
}

- (ABRecord *)recordForUniqueId:(NSString *)uniqueId
{
	if (uniqueId == nil) {
		return nil;
	}
	[self ensureLoaded];
	ABRecord *r = _people[uniqueId];
	return r != nil ? r : _groups[uniqueId];
}

- (BOOL)addRecord:(ABRecord *)record error:(NSError **)error
{
	[self ensureLoaded];
	if (![record isKindOfClass: [ABPerson class]] && ![record isKindOfClass: [ABGroup class]]) {
		if (error != NULL) {
			*error = save_error(ABLocalized(@"Only cards and groups go into an address book."));
		}
		return NO;
	}
	if ([record ab_addressBook] != nil || [self recordForUniqueId: [record uniqueId]] != nil) {
		if (error != NULL) {
			*error = save_error(ABLocalized(@"The record is in an address book already."));
		}
		return NO;
	}
	NSString *uid = [record uniqueId];
	if ([record isKindOfClass: [ABPerson class]]) {
		_people[uid] = record;
	} else {
		_groups[uid] = record;
	}
	[record ab_setAddressBook: self];
	if ([_deleted containsObject: uid]) {
		[_deleted removeObject: uid];
		[_updated addObject: uid];
	} else {
		[_inserted addObject: uid];
	}
	return YES;
}

- (BOOL)addRecord:(ABRecord *)record
{
	return [self addRecord: record error: NULL];
}

- (BOOL)removeRecord:(ABRecord *)record error:(NSError **)error
{
	[self ensureLoaded];
	NSString *uid = [record uniqueId];
	if (record == nil || [self recordForUniqueId: uid] != record) {
		if (error != NULL) {
			*error = [NSError errorWithDomain: ABAddressBookErrorDomain code: ABRemoveRecordsError
				userInfo: @{ NSLocalizedDescriptionKey: @"The record is not in this address book." }];
		}
		return NO;
	}
	[_people removeObjectForKey: uid];
	[_groups removeObjectForKey: uid];
	for (ABGroup *g in [_groups allValues]) {
		[g ab_forgetRecordWithId: uid];
	}
	if ([uid isEqual: _meId]) {
		_meId = nil;
		_metaChanged = YES;
	}
	[record ab_setAddressBook: nil];
	if ([_inserted containsObject: uid]) {
		[_inserted removeObject: uid];
	} else {
		[_deleted addObject: uid];
	}
	[_updated removeObject: uid];
	return YES;
}

- (BOOL)removeRecord:(ABRecord *)record
{
	return [self removeRecord: record error: NULL];
}

- (NSArray *)people
{
	[self ensureLoaded];
	return [_people allValues];
}

- (NSArray *)groups
{
	[self ensureLoaded];
	return [_groups allValues];
}

- (NSArray *)recordsMatchingSearchElement:(ABSearchElement *)search
{
	NSMutableArray *found = [NSMutableArray array];
	if (search == nil) {
		return found;
	}
	for (ABRecord *r in [[self people] arrayByAddingObjectsFromArray: [self groups]]) {
		if ([search matchesRecord: r]) {
			[found addObject: r];
		}
	}
	return found;
}

- (NSString *)recordClassFromUniqueId:(NSString *)uniqueId
{
	ABRecord *r = [self recordForUniqueId: uniqueId];
	if (r != nil) {
		return [r isKindOfClass: [ABGroup class]] ? kABGroupRecordType : kABPersonRecordType;
	}
	if ([uniqueId hasSuffix: @":ABGroup"]) {
		return kABGroupRecordType;
	}
	if ([uniqueId hasSuffix: @":ABPerson"]) {
		return kABPersonRecordType;
	}
	return nil;
}

#pragma mark Addresses and names

- (NSString *)defaultCountryCode
{
	NSString *code = [[NSLocale currentLocale] objectForKey: NSLocaleCountryCode];
	return [code length] > 0 ? [code lowercaseString] : @"us";
}

- (NSInteger)defaultNameOrdering
{
	NSInteger o = [[NSUserDefaults standardUserDefaults] integerForKey: @"ABNameOrdering"];
	return o == kABLastNameFirst ? kABLastNameFirst : kABFirstNameFirst;
}

- (NSAttributedString *)formattedAddressFromDictionary:(NSDictionary *)address
{
	if (![address isKindOfClass: [NSDictionary class]]) {
		return [[NSAttributedString alloc] initWithString: @""];
	}
	NSString *code = [address[kABAddressCountryCodeKey] lowercaseString];
	if ([code length] == 0) {
		code = [self defaultCountryCode];
	}
	NSString *street = address[kABAddressStreetKey], *city = address[kABAddressCityKey];
	NSString *state = address[kABAddressStateKey], *zip = address[kABAddressZIPKey];
	NSString *country = address[kABAddressCountryKey];

	/* where the postal code goes: before the city in most of Europe, after state and city elsewhere */
	NSSet *zipFirst = [NSSet setWithObjects: @"de", @"at", @"ch", @"fr", @"it", @"es", @"nl", @"be", @"lu", @"dk",
		@"se", @"no", @"fi", @"is", @"pt", @"pl", @"cz", @"sk", @"hu", @"si", @"hr", @"gr", @"tr", @"il", @"mx",
		@"ar", @"br", @"cl", @"li", @"ee", @"lv", @"lt", @"ro", @"bg", @"rs", @"ru", @"ua", @"by", nil];
	NSSet *ownLines = [NSSet setWithObjects: @"gb", @"ie", @"uk", nil];
	NSMutableArray *lines = [NSMutableArray array];
	void (^add)(NSString *) = ^(NSString *s) {
		if ([s length] > 0) {
			[lines addObject: s];
		}
	};
	NSString *(^join)(NSArray *, NSString *) = ^NSString *(NSArray *parts, NSString *sep) {
		NSMutableArray *present = [NSMutableArray array];
		for (NSString *p in parts) {
			if ([p length] > 0) {
				[present addObject: p];
			}
		}
		return [present componentsJoinedByString: sep];
	};
	if ([code isEqualToString: @"jp"] || [code isEqualToString: @"cn"] || [code isEqualToString: @"kr"]
			|| [code isEqualToString: @"tw"]) {
		add(zip);
		add(join(@[state ?: @"", city ?: @""], @" "));
		add(street);
	} else if ([zipFirst containsObject: code]) {
		add(street);
		add(join(@[zip ?: @"", city ?: @""], @" "));
		add(state);
	} else if ([ownLines containsObject: code]) {
		add(street);
		add(city);
		add(state);
		add(zip);
	} else {
		add(street);
		NSString *cityState = join(@[city ?: @"", state ?: @""], @", ");
		add(join(@[cityState, zip ?: @""], @" "));
	}
	/* the country only for an address abroad */
	NSString *own = [self defaultCountryCode];
	if ([country length] > 0 && ![[address[kABAddressCountryCodeKey] lowercaseString] isEqualToString: own]) {
		add(country);
	}
	return [[NSAttributedString alloc] initWithString: [lines componentsJoinedByString: @"\n"]];
}

@end
