/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ABPrivate.h"
#import <AddressBook/ABGlobals.h>
#import <AddressBook/ABSearchElement.h>

NSInteger ABAddPropertiesToTable(NSMutableDictionary *table, NSDictionary *properties);
NSInteger ABRemovePropertiesFromTable(NSMutableDictionary *table, NSArray *properties, NSSet *builtIn);

@interface ABSearchElement (ABPrivate)
- (id)initWithRecordClass:(Class)c property:(NSString *)property label:(NSString *)label key:(NSString *)key
	value:(id)value comparison:(ABSearchComparison)comparison;
@end

static NSDictionary *group_builtin_properties(void)
{
	static NSDictionary *d;
	if (d == nil) {
		d = @{
			kABUIDProperty: @(kABStringProperty), kABGroupNameProperty: @(kABStringProperty),
			kABCreationDateProperty: @(kABDateProperty), kABModificationDateProperty: @(kABDateProperty)
		};
	}
	return d;
}

@implementation ABGroup

+ (NSMutableDictionary *)ab_propertyTable
{
	static NSMutableDictionary *table;
	if (table == nil) {
		table = [group_builtin_properties() mutableCopy];
	}
	return table;
}

- (id)init
{
	if ((self = [super init]) != nil) {
		_memberIds = [NSMutableArray array];
		_subgroupIds = [NSMutableArray array];
		_distribution = [NSMutableDictionary dictionary];
	}
	return self;
}

- (id)initWithStoredUniqueId:(NSString *)uniqueId values:(NSDictionary *)values
{
	if ((self = [super initWithStoredUniqueId: uniqueId values: values]) != nil) {
		_memberIds = [NSMutableArray array];
		_subgroupIds = [NSMutableArray array];
		_distribution = [NSMutableDictionary dictionary];
	}
	return self;
}

- (NSArray *)ab_memberIds
{
	return _memberIds;
}

- (NSArray *)ab_subgroupIds
{
	return _subgroupIds;
}

- (NSDictionary *)ab_distribution
{
	return _distribution;
}

- (void)ab_setMemberIds:(NSArray *)members subgroupIds:(NSArray *)subgroups distribution:(NSDictionary *)distribution
{
	_memberIds = members != nil ? [members mutableCopy] : [NSMutableArray array];
	_subgroupIds = subgroups != nil ? [subgroups mutableCopy] : [NSMutableArray array];
	_distribution = [NSMutableDictionary dictionary];
	for (NSString *person in distribution) {
		_distribution[person] = [distribution[person] mutableCopy];
	}
}

- (void)ab_forgetRecordWithId:(NSString *)uniqueId
{
	BOOL changed = [_memberIds containsObject: uniqueId] || [_subgroupIds containsObject: uniqueId];
	[_memberIds removeObject: uniqueId];
	[_subgroupIds removeObject: uniqueId];
	[_distribution removeObjectForKey: uniqueId];
	if (changed) {
		[self ab_changed];
	}
}

/* Records are looked up in the group's book; a group of no book has only what it holds itself */
- (NSArray *)recordsForIds:(NSArray *)ids
{
	NSMutableArray *records = [NSMutableArray array];
	for (NSString *uid in ids) {
		ABRecord *r = [_addressBook recordForUniqueId: uid];
		if (r != nil) {
			[records addObject: r];
		}
	}
	return records;
}

- (NSArray *)members
{
	return [self recordsForIds: _memberIds];
}

- (BOOL)addMember:(ABPerson *)person
{
	if (![person isKindOfClass: [ABPerson class]] || [_memberIds containsObject: [person uniqueId]]) {
		return NO;
	}
	[_memberIds addObject: [person uniqueId]];
	[self ab_changed];
	return YES;
}

- (BOOL)removeMember:(ABPerson *)person
{
	if (person == nil || ![_memberIds containsObject: [person uniqueId]]) {
		return NO;
	}
	[_memberIds removeObject: [person uniqueId]];
	[_distribution removeObjectForKey: [person uniqueId]];
	[self ab_changed];
	return YES;
}

- (NSArray *)subgroups
{
	return [self recordsForIds: _subgroupIds];
}

/* Whether group is this one or lies somewhere below it */
- (BOOL)containsGroup:(ABGroup *)group
{
	if (group == self) {
		return YES;
	}
	for (ABGroup *g in [self subgroups]) {
		if ([g containsGroup: group]) {
			return YES;
		}
	}
	return NO;
}

- (BOOL)addSubgroup:(ABGroup *)group
{
	if (![group isKindOfClass: [ABGroup class]] || [_subgroupIds containsObject: [group uniqueId]]) {
		return NO;
	}
	/* a group inside itself would make every walk through the groups endless */
	if ([group containsGroup: self]) {
		return NO;
	}
	[_subgroupIds addObject: [group uniqueId]];
	[self ab_changed];
	return YES;
}

- (BOOL)removeSubgroup:(ABGroup *)group
{
	if (group == nil || ![_subgroupIds containsObject: [group uniqueId]]) {
		return NO;
	}
	[_subgroupIds removeObject: [group uniqueId]];
	[self ab_changed];
	return YES;
}

- (NSArray *)parentGroups
{
	NSMutableArray *parents = [NSMutableArray array];
	for (ABGroup *g in [_addressBook groups]) {
		if ([[g ab_subgroupIds] containsObject: _uniqueId]) {
			[parents addObject: g];
		}
	}
	return parents;
}

- (BOOL)setDistributionIdentifier:(NSString *)identifier forProperty:(NSString *)property person:(ABPerson *)person
{
	if (property == nil || person == nil || ![_memberIds containsObject: [person uniqueId]]) {
		return NO;
	}
	ABMultiValue *values = [person valueForProperty: property];
	if (identifier != nil && (![values isKindOfClass: [ABMultiValue class]]
			|| [values indexForIdentifier: identifier] == NSNotFound)) {
		return NO;
	}
	NSMutableDictionary *choice = _distribution[[person uniqueId]];
	if (choice == nil) {
		choice = [NSMutableDictionary dictionary];
		_distribution[[person uniqueId]] = choice;
	}
	if (identifier != nil) {
		choice[property] = identifier;
	} else {
		[choice removeObjectForKey: property];
	}
	[self ab_changed];
	return YES;
}

- (NSString *)distributionIdentifierForProperty:(NSString *)property person:(ABPerson *)person
{
	if (property == nil || person == nil) {
		return nil;
	}
	ABMultiValue *values = [person valueForProperty: property];
	if (![values isKindOfClass: [ABMultiValue class]]) {
		return nil;
	}
	NSString *chosen = _distribution[[person uniqueId]][property];
	/* a chosen value that was deleted since falls back to the primary one */
	if (chosen != nil && [values indexForIdentifier: chosen] != NSNotFound) {
		return chosen;
	}
	return [values primaryIdentifier];
}

@end

@implementation ABGroup (ABGroup_Properties)

+ (NSInteger)addPropertiesAndTypes:(NSDictionary *)properties
{
	return ABAddPropertiesToTable([self ab_propertyTable], properties);
}

+ (NSInteger)removeProperties:(NSArray *)properties
{
	return ABRemovePropertiesFromTable([self ab_propertyTable], properties,
		[NSSet setWithArray: [group_builtin_properties() allKeys]]);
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

@implementation ABGroup (ABGroup_Searching)

+ (ABSearchElement *)searchElementForProperty:(NSString *)property label:(NSString *)label key:(NSString *)key
	value:(id)value comparison:(ABSearchComparison)comparison
{
	return [[ABSearchElement alloc] initWithRecordClass: [ABGroup class] property: property label: label key: key
		value: value comparison: comparison];
}

@end
