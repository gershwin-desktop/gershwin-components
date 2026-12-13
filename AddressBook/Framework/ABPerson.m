/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ABPrivate.h"
#import <AddressBook/ABGlobals.h>
#import <AddressBook/ABImageLoading.h>
#import <AddressBook/ABSearchElement.h>
#import <AddressBook/ABExtensions.h>

NSInteger ABAddPropertiesToTable(NSMutableDictionary *table, NSDictionary *properties);
NSInteger ABRemovePropertiesFromTable(NSMutableDictionary *table, NSArray *properties, NSSet *builtIn);

@interface ABSearchElement (ABPrivate)
- (id)initWithRecordClass:(Class)c property:(NSString *)property label:(NSString *)label key:(NSString *)key
	value:(id)value comparison:(ABSearchComparison)comparison;
@end

static NSDictionary *person_builtin_properties(void)
{
	static NSDictionary *d;
	if (d == nil) {
		NSNumber *s = @(kABStringProperty), *ms = @(kABMultiStringProperty), *md = @(kABMultiDictionaryProperty);
		d = @{
			kABUIDProperty: s, kABFirstNameProperty: s, kABLastNameProperty: s, kABMiddleNameProperty: s,
			kABFirstNamePhoneticProperty: s, kABLastNamePhoneticProperty: s, kABMiddleNamePhoneticProperty: s,
			kABNicknameProperty: s, kABMaidenNameProperty: s, kABTitleProperty: s, kABSuffixProperty: s,
			kABOrganizationProperty: s, kABDepartmentProperty: s, kABJobTitleProperty: s, kABHomePageProperty: s,
			kABNoteProperty: s,
			kABBirthdayProperty: @(kABDateProperty), kABBirthdayComponentsProperty: @(kABDateComponentsProperty),
			kABCreationDateProperty: @(kABDateProperty), kABModificationDateProperty: @(kABDateProperty),
			kABEmailProperty: ms, kABPhoneProperty: ms, kABURLsProperty: ms, kABRelatedNamesProperty: ms,
			kABCalendarURIsProperty: ms, kABAIMInstantProperty: ms, kABJabberInstantProperty: ms,
			kABMSNInstantProperty: ms, kABYahooInstantProperty: ms, kABICQInstantProperty: ms,
			kABAddressProperty: md, kABInstantMessageProperty: md, kABSocialProfileProperty: md,
			kABOtherDatesProperty: @(kABMultiDateProperty),
			kABOtherDateComponentsProperty: @(kABMultiDateComponentsProperty),
			kABPersonFlags: @(kABIntegerProperty)
		};
	}
	return d;
}

static NSMutableDictionary *loading_clients;
static NSInteger last_tag;

@implementation ABPerson

+ (NSMutableDictionary *)ab_propertyTable
{
	static NSMutableDictionary *table;
	if (table == nil) {
		table = [person_builtin_properties() mutableCopy];
	}
	return table;
}

- (NSArray *)parentGroups
{
	NSMutableArray *groups = [NSMutableArray array];
	for (ABGroup *g in [_addressBook groups]) {
		if ([[g ab_memberIds] containsObject: _uniqueId]) {
			[groups addObject: g];
		}
	}
	return groups;
}

- (NSArray *)linkedPeople
{
	return @[self];
}

- (NSData *)ab_imageData
{
	return _imageData;
}

- (void)ab_setImageDataQuietly:(NSData *)data
{
	_imageData = [data copy];
}

@end

@implementation ABPerson (ABPerson_Properties)

+ (NSInteger)addPropertiesAndTypes:(NSDictionary *)properties
{
	return ABAddPropertiesToTable([self ab_propertyTable], properties);
}

+ (NSInteger)removeProperties:(NSArray *)properties
{
	return ABRemovePropertiesFromTable([self ab_propertyTable], properties,
		[NSSet setWithArray: [person_builtin_properties() allKeys]]);
}

+ (NSArray *)properties
{
	return [[self ab_propertyTable] allKeys];
}

+ (ABPropertyType)typeOfProperty:(NSString *)property
{
	NSNumber *t = property != nil ? [self ab_propertyTable][property] : nil;
	return t != nil ? [t integerValue] : kABErrorInProperty;
}

@end

@implementation ABPerson (ABPerson_Searching)

+ (ABSearchElement *)searchElementForProperty:(NSString *)property label:(NSString *)label key:(NSString *)key
	value:(id)value comparison:(ABSearchComparison)comparison
{
	return [[ABSearchElement alloc] initWithRecordClass: [ABPerson class] property: property label: label key: key
		value: value comparison: comparison];
}

@end

@implementation ABPerson (ABPerson_vCard)

- (id)initWithVCardRepresentation:(NSData *)vCardData
{
	NSArray *cards = [ABVCard cardsFromData: vCardData];
	if ([cards count] == 0) {
		return nil;
	}
	NSDictionary *card = cards[0];
	/* a card read in is new: it takes its own identifier, as it may already be in the book */
	if ((self = [self initWithStoredUniqueId: nil values: card[@"Values"]]) != nil) {
		if (_values[kABCreationDateProperty] == nil) {
			_values[kABCreationDateProperty] = ABNow();
		}
		if (_values[kABModificationDateProperty] == nil) {
			_values[kABModificationDateProperty] = _values[kABCreationDateProperty];
		}
		_imageData = card[@"Image"];
	}
	return self;
}

- (NSData *)vCardRepresentation
{
	NSString *s = [ABVCard stringFromUniqueId: _uniqueId values: _values image: _imageData];
	return [s dataUsingEncoding: NSUTF8StringEncoding];
}

@end

@implementation ABPerson (ABPersonImageAdditions)

- (BOOL)setImageData:(NSData *)data
{
	if (data != nil && ![data isKindOfClass: [NSData class]]) {
		return NO;
	}
	_imageData = [data copy];
	[self ab_changed];
	return YES;
}

- (NSData *)imageData
{
	return _imageData;
}

- (NSInteger)beginLoadingImageDataForClient:(id<ABImageClient>)client
{
	if (loading_clients == nil) {
		loading_clients = [NSMutableDictionary dictionary];
	}
	NSInteger tag = ++last_tag;
	loading_clients[@(tag)] = client;
	NSData *data = _imageData;
	/* the picture is in memory already, but the client expects it later, on the main thread */
	dispatch_async(dispatch_get_main_queue(), ^{
		id<ABImageClient> c = loading_clients[@(tag)];
		if (c != nil) {
			[loading_clients removeObjectForKey: @(tag)];
			[c consumeImageData: data forTag: tag];
		}
	});
	return tag;
}

+ (void)cancelLoadingImageDataForTag:(NSInteger)tag
{
	[loading_clients removeObjectForKey: @(tag)];
}

@end

static NSString *trimmed(NSString *s)
{
	return [s stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static BOOL shows_as_company(ABPerson *p)
{
	return ([[p valueForProperty: kABPersonFlags] integerValue] & kABShowAsMask) == kABShowAsCompany;
}

static BOOL last_name_first(ABPerson *p)
{
	NSInteger ordering = [[p valueForProperty: kABPersonFlags] integerValue] & kABNameOrderingMask;
	if (ordering == kABDefaultNameOrdering) {
		ordering = [[ABAddressBook sharedAddressBook] defaultNameOrdering];
	}
	return ordering == kABLastNameFirst;
}

NSString *ABPersonDisplayName(ABPerson *person)
{
	NSString *first = trimmed([person valueForProperty: kABFirstNameProperty] ?: @"");
	NSString *last = trimmed([person valueForProperty: kABLastNameProperty] ?: @"");
	NSString *company = trimmed([person valueForProperty: kABOrganizationProperty] ?: @"");
	if (shows_as_company(person) && [company length] > 0) {
		return company;
	}
	NSString *name;
	if ([first length] > 0 && [last length] > 0) {
		name = last_name_first(person) ? [NSString stringWithFormat: @"%@ %@", last, first]
			: [NSString stringWithFormat: @"%@ %@", first, last];
	} else {
		name = [first length] > 0 ? first : last;
	}
	if ([name length] > 0) {
		return name;
	}
	if ([company length] > 0) {
		return company;
	}
	/* a card with no name at all goes by its first email address */
	ABMultiValue *mails = [person valueForProperty: kABEmailProperty];
	if ([mails count] > 0) {
		return [mails valueAtIndex: 0];
	}
	return ABLocalized(@"No Name");
}

NSString *ABPersonSortName(ABPerson *person)
{
	NSString *first = trimmed([person valueForProperty: kABFirstNameProperty] ?: @"");
	NSString *last = trimmed([person valueForProperty: kABLastNameProperty] ?: @"");
	if (shows_as_company(person) || ([first length] == 0 && [last length] == 0)) {
		return ABPersonDisplayName(person);
	}
	if ([last length] == 0) {
		return first;
	}
	/* the user's choice, in the global domain, so every program's lists agree */
	if ([first length] > 0 && [[NSUserDefaults standardUserDefaults] boolForKey: @"ABSortByFirstName"]) {
		return [NSString stringWithFormat: @"%@ %@", first, last];
	}
	return [NSString stringWithFormat: @"%@ %@", last, first];
}

/* first and last name folded, whatever order the card shows them in, or the company for a card of
 * neither; nil for no name */
static NSString *name_key(ABPerson *p)
{
	NSString *first = trimmed([p valueForProperty: kABFirstNameProperty] ?: @"");
	NSString *last = trimmed([p valueForProperty: kABLastNameProperty] ?: @"");
	if ([first length] > 0 || [last length] > 0) {
		return ABFoldedString([NSString stringWithFormat: @"%@\n%@", first, last]);
	}
	NSString *company = trimmed([p valueForProperty: kABOrganizationProperty] ?: @"");
	return [company length] > 0 ? ABFoldedString([@"\n\n" stringByAppendingString: company]) : nil;
}

static NSSet *email_keys(ABPerson *p)
{
	NSMutableSet *keys = [NSMutableSet set];
	ABMultiValue *mails = [p valueForProperty: kABEmailProperty];
	for (NSUInteger i = 0; i < [mails count]; i++) {
		id a = [mails valueAtIndex: i];
		if ([a isKindOfClass: [NSString class]] && [trimmed(a) length] > 0) {
			[keys addObject: [trimmed(a) lowercaseString]];
		}
	}
	return keys;
}

ABPerson *ABPersonFindDuplicate(NSArray *people, ABPerson *card)
{
	NSString *name = name_key(card);
	NSSet *mails = email_keys(card);
	for (ABPerson *p in people) {
		if (p == card) {
			continue;
		}
		if ((name != nil && [name isEqualToString: name_key(p)]) || [mails intersectsSet: email_keys(p)]) {
			return p;
		}
	}
	return nil;
}

NSArray *ABPeopleFromVCardData(NSData *data)
{
	NSMutableArray *people = [NSMutableArray array];
	for (NSDictionary *card in [ABVCard cardsFromData: data]) {
		ABPerson *p = [[ABPerson alloc] initWithStoredUniqueId: nil values: card[@"Values"]];
		NSDictionary *v = [p ab_values];
		if (v[kABCreationDateProperty] == nil) {
			[(NSMutableDictionary *)v setObject: ABNow() forKey: kABCreationDateProperty];
		}
		if (v[kABModificationDateProperty] == nil) {
			[(NSMutableDictionary *)v setObject: v[kABCreationDateProperty] forKey: kABModificationDateProperty];
		}
		[p ab_setImageDataQuietly: card[@"Image"]];
		[people addObject: p];
	}
	return people;
}

NSData *ABVCardDataFromPeople(NSArray *people)
{
	NSMutableData *data = [NSMutableData data];
	for (ABPerson *p in people) {
		[data appendData: [p vCardRepresentation]];
	}
	return data;
}
