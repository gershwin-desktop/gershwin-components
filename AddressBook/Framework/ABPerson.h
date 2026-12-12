/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * A person's (or a company's) card.
 */

#import <AddressBook/ABRecord.h>

@class ABSearchElement;

@interface ABPerson : ABRecord
{
@protected
	NSData *_imageData;
}

/* The groups the person is a member of */
- (NSArray *)parentGroups;
/* The cards that stand for the same person; here always just this one */
- (NSArray *)linkedPeople;

@end

@interface ABPerson (ABPerson_Properties)
/* Adds properties (name -> ABPropertyType) to every card; returns how many were new */
+ (NSInteger)addPropertiesAndTypes:(NSDictionary *)properties;
+ (NSInteger)removeProperties:(NSArray *)properties;
+ (NSArray *)properties;
+ (ABPropertyType)typeOfProperty:(NSString *)property;
@end

@interface ABPerson (ABPerson_Searching)
+ (ABSearchElement *)searchElementForProperty:(NSString *)property
	label:(NSString *)label
	key:(NSString *)key
	value:(id)value
	comparison:(ABSearchComparison)comparison;
@end

@interface ABPerson (ABPerson_vCard)
/* A card from the first vCard in vCardData (versions 2.1, 3.0 and 4.0), nil if there is none */
- (id)initWithVCardRepresentation:(NSData *)vCardData;
/* The card as a vCard 3.0 in UTF-8 */
- (NSData *)vCardRepresentation;
@end
