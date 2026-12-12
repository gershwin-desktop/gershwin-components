/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Lets the user pick people (and groups) of the address book: groups on the
 * left, people on the right with a column for each property added, and a
 * search field above.
 */

#import <AppKit/AppKit.h>
#import <AddressBook/ABTypedefs.h>

@class ABGroup, ABPerson, ABRecord;

typedef NSInteger ABPeoplePickerSelectionBehavior;
enum {
	ABNoValueSelection = 0,
	ABSingleValueSelection = 1,
	ABMultipleValueSelection = 2
};

#ifndef AB_EXTERN
#define AB_EXTERN extern
#endif

AB_EXTERN NSString * const ABPeoplePickerGroupSelectionDidChangeNotification;
AB_EXTERN NSString * const ABPeoplePickerNameSelectionDidChangeNotification;
AB_EXTERN NSString * const ABPeoplePickerValueSelectionDidChangeNotification;
AB_EXTERN NSString * const ABPeoplePickerDisplayedPropertyDidChangeNotification;

@interface ABPeoplePickerView : NSView

@property (nonatomic, strong) NSView *accessoryView;
@property (nonatomic, assign) ABPeoplePickerSelectionBehavior valueSelectionBehavior;
@property (nonatomic, assign) BOOL allowsGroupSelection;
@property (nonatomic, assign) BOOL allowsMultipleSelection;

/* The columns: a property's values are shown for each person */
- (void)addProperty:(NSString *)property;
- (void)removeProperty:(NSString *)property;
- (NSArray *)properties;
- (void)setColumnTitle:(NSString *)title forProperty:(NSString *)property;
- (NSString *)columnTitleForProperty:(NSString *)property;

/* The property whose values are picked */
@property (nonatomic, strong) NSString *displayedProperty;
/* Under this name the picker keeps its column widths */
@property (nonatomic, strong) NSString *autosaveName;

@property (readonly) NSArray *selectedGroups;
@property (readonly) NSArray *selectedRecords;
- (NSArray *)selectedIdentifiersForPerson:(ABPerson *)person;

- (void)selectGroup:(ABGroup *)group byExtendingSelection:(BOOL)extend;
- (void)selectRecord:(ABRecord *)record byExtendingSelection:(BOOL)extend;
- (void)selectIdentifier:(NSString *)identifier forPerson:(ABPerson *)person byExtendingSelection:(BOOL)extend;
- (void)deselectGroup:(ABGroup *)group;
- (void)deselectRecord:(ABRecord *)record;
- (void)deselectIdentifier:(NSString *)identifier forPerson:(ABPerson *)person;
- (void)deselectAll:(id)sender;
- (void)clearSearchField:(id)sender;

@property (nonatomic, weak) id target;
@property (nonatomic, assign) SEL groupDoubleAction;
@property (nonatomic, assign) SEL nameDoubleAction;

@end

@interface ABPeoplePickerView (ABPeoplePickerConvenience)
/* The displayed property's values of the people picked */
- (NSArray *)selectedValues;
/* Opens the Address Book application at the people picked, ready to edit them */
- (void)editInAddressBook:(id)sender;
- (void)selectInAddressBook:(id)sender;
@end
