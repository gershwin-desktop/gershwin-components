/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * A group of cards; a group can hold other groups.
 */

#import <AddressBook/ABRecord.h>

@class ABPerson, ABSearchElement;

@interface ABGroup : ABRecord
{
@protected
	NSMutableArray *_memberIds;
	NSMutableArray *_subgroupIds;
	/* person uniqueId -> (property -> identifier of the value mail to the group goes to) */
	NSMutableDictionary *_distribution;
}

- (NSArray *)members;
- (BOOL)addMember:(ABPerson *)person;
- (BOOL)removeMember:(ABPerson *)person;
- (NSArray *)subgroups;
- (BOOL)addSubgroup:(ABGroup *)group;
- (BOOL)removeSubgroup:(ABGroup *)group;
- (NSArray *)parentGroups;
/* Which of a member's values (say, which email address) the group uses */
- (BOOL)setDistributionIdentifier:(NSString *)identifier forProperty:(NSString *)property person:(ABPerson *)person;
/* That value's identifier, the primary one when none was chosen */
- (NSString *)distributionIdentifierForProperty:(NSString *)property person:(ABPerson *)person;

@end

@interface ABGroup (ABGroup_Properties)
+ (NSInteger)addPropertiesAndTypes:(NSDictionary *)properties;
+ (NSInteger)removeProperties:(NSArray *)properties;
+ (NSArray *)properties;
+ (ABPropertyType)typeOfProperty:(NSString *)property;
@end

@interface ABGroup (ABGroup_Searching)
+ (ABSearchElement *)searchElementForProperty:(NSString *)property
	label:(NSString *)label
	key:(NSString *)key
	value:(id)value
	comparison:(ABSearchComparison)comparison;
@end
