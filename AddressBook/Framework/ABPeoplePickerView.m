/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ABPeoplePickerView.h"
#import "ABPrivate.h"
#import <AddressBook/ABGlobals.h>
#import <AddressBook/ABExtensions.h>
#import <AddressBook/ABSearchElement.h>

NSString * const ABShowRecordsNotification = @"ABShowRecordsNotification";

#define SEARCH_H 22.0
#define MARGIN 8.0

void ABShowRecordsInAddressBook(NSArray *uniqueIds, BOOL edit)
{
	NSDictionary *request = @{ @"Records": uniqueIds ?: @[], @"Edit": @(edit) };
	/* a running application hears it; one that starts reads it from its defaults */
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	NSMutableDictionary *domain = [[d persistentDomainForName: @"AddressBook"] mutableCopy] ?: [NSMutableDictionary dictionary];
	domain[@"ABPendingShowRecords"] = request;
	[d setPersistentDomain: domain forName: @"AddressBook"];
	[d synchronize];
	@try {
		[[NSDistributedNotificationCenter defaultCenter] postNotificationName: ABShowRecordsNotification
			object: nil userInfo: request deliverImmediately: YES];
	} @catch (NSException *e) {
	}
	[[NSWorkspace sharedWorkspace] launchApplication: @"AddressBook"];
}

@implementation ABPeoplePickerView
{
	NSSearchField *_search;
	NSScrollView *_groupScroll, *_peopleScroll;
	NSTableView *_groupTable, *_peopleTable;
	NSMutableArray *_properties;
	NSMutableDictionary *_titles;
	NSArray *_groupRows;  /* NSNull for "All", then ABGroup */
	NSArray *_peopleRows;
	NSMutableDictionary *_chosenIds; /* person uid -> identifiers of the displayed property picked */
	NSView *_accessoryView;
	NSString *_displayedProperty;
	NSString *_autosaveName;
	BOOL _updating;
}

@synthesize valueSelectionBehavior = _valueSelectionBehavior;
@synthesize allowsGroupSelection = _allowsGroupSelection;
@synthesize target = _target;
@synthesize groupDoubleAction = _groupDoubleAction;
@synthesize nameDoubleAction = _nameDoubleAction;

- (id)initWithFrame:(NSRect)frame
{
	if ((self = [super initWithFrame: frame]) != nil) {
		_properties = [NSMutableArray array];
		_titles = [NSMutableDictionary dictionary];
		_chosenIds = [NSMutableDictionary dictionary];
		_valueSelectionBehavior = ABSingleValueSelection;
		_allowsGroupSelection = YES;

		_search = [[NSSearchField alloc] initWithFrame: NSZeroRect];
		[[_search cell] setPlaceholderString: ABLocalized(@"Search")];
		[_search setTarget: self];
		[_search setAction: @selector(searchChanged:)];
		[_search setDelegate: (id)self];
		[self addSubview: _search];

		_groupTable = [self tableWithTitle: ABLocalized(@"Group") identifier: @"Group"];
		_groupScroll = [self scrollFor: _groupTable];
		_peopleTable = [self tableWithTitle: ABLocalized(@"Name") identifier: @"Name"];
		_peopleScroll = [self scrollFor: _peopleTable];
		[_peopleTable setAllowsMultipleSelection: YES];
		[_groupTable setAllowsMultipleSelection: NO];
		[_groupTable setDoubleAction: @selector(groupDoubleClicked:)];
		[_peopleTable setDoubleAction: @selector(nameDoubleClicked:)];

		[[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(bookChanged:)
			name: kABDatabaseChangedExternallyNotification object: nil];
		[[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(bookChanged:)
			name: kABDatabaseChangedNotification object: nil];
		[self reloadGroups];
		[self tile];
	}
	return self;
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver: self];
}

- (NSTableView *)tableWithTitle:(NSString *)title identifier:(NSString *)identifier
{
	NSTableView *t = [[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
	NSTableColumn *c = [[NSTableColumn alloc] initWithIdentifier: identifier];
	[[c headerCell] setStringValue: title];
	[c setEditable: NO];
	[c setResizingMask: NSTableColumnAutoresizingMask | NSTableColumnUserResizingMask];
	[t addTableColumn: c];
	[t setDataSource: (id)self];
	[t setDelegate: (id)self];
	[t setTarget: self];
	[t setUsesAlternatingRowBackgroundColors: YES];
	[t setColumnAutoresizingStyle: NSTableViewLastColumnOnlyAutoresizingStyle];
	return t;
}

- (NSScrollView *)scrollFor:(NSTableView *)table
{
	NSScrollView *s = [[NSScrollView alloc] initWithFrame: NSZeroRect];
	[s setDocumentView: table];
	[s setHasVerticalScroller: YES];
	[s setBorderType: NSBezelBorder];
	[self addSubview: s];
	return s;
}

- (BOOL)isFlipped
{
	return YES;
}

- (void)setFrameSize:(NSSize)size
{
	[super setFrameSize: size];
	[self tile];
}

- (void)tile
{
	NSRect b = [self bounds];
	CGFloat searchW = MIN(200, b.size.width / 2);
	[_search setFrame: NSMakeRect(NSMaxX(b) - searchW, 0, searchW, SEARCH_H)];
	CGFloat top = SEARCH_H + MARGIN;
	CGFloat bottom = 0;
	if (_accessoryView != nil) {
		NSRect a = [_accessoryView frame];
		bottom = a.size.height + MARGIN;
		[_accessoryView setFrameOrigin: NSMakePoint(0, b.size.height - a.size.height)];
	}
	CGFloat h = MAX(40, b.size.height - top - bottom);
	CGFloat groupW = _allowsGroupSelection ? floor(MAX(120, b.size.width * 0.28)) : 0;
	[_groupScroll setHidden: !_allowsGroupSelection];
	[_groupScroll setFrame: NSMakeRect(0, top, groupW, h)];
	CGFloat px = _allowsGroupSelection ? groupW + MARGIN : 0;
	[_peopleScroll setFrame: NSMakeRect(px, top, b.size.width - px, h)];
	NSArray *columns = [_peopleTable tableColumns];
	if ([columns count] > 1) {
		/* the names a good part of the width, the property columns the rest */
		CGFloat w = [_peopleScroll contentSize].width;
		[columns[0] setWidth: floor(MAX(120, w * 0.42))];
	}
	[_groupTable sizeLastColumnToFit];
	[_peopleTable sizeLastColumnToFit];
}

#pragma mark Contents

- (ABAddressBook *)book
{
	return [ABAddressBook sharedAddressBook];
}

- (void)reloadGroups
{
	NSArray *groups = [[[self book] groups] sortedArrayUsingComparator: ^NSComparisonResult(id a, id b) {
		return [[a valueForProperty: kABGroupNameProperty] ?: @"" localizedCaseInsensitiveCompare:
			[b valueForProperty: kABGroupNameProperty] ?: @""];
	}];
	NSArray *selected = [self selectedGroups];
	_groupRows = [@[[NSNull null]] arrayByAddingObjectsFromArray: groups];
	_updating = YES;
	[_groupTable reloadData];
	NSInteger row = 0;
	if ([selected count] > 0 && [_groupRows indexOfObject: selected[0]] != NSNotFound) {
		row = [_groupRows indexOfObject: selected[0]];
	}
	[_groupTable selectRowIndexes: [NSIndexSet indexSetWithIndex: row] byExtendingSelection: NO];
	_updating = NO;
	[self reloadPeople];
}

/* text comes folded; nil would answer a zero range and so match everything */
static BOOL string_contains(id value, NSString *text)
{
	return [value isKindOfClass: [NSString class]] && [ABFoldedString(value) rangeOfString: text].location != NSNotFound;
}

- (BOOL)person:(ABPerson *)p matches:(NSString *)text
{
	if ([text length] == 0) {
		return YES;
	}
	text = ABFoldedString(text);
	for (NSString *prop in @[kABFirstNameProperty, kABLastNameProperty, kABOrganizationProperty, kABNicknameProperty]) {
		if (string_contains([p valueForProperty: prop], text)) {
			return YES;
		}
	}
	if (string_contains(ABPersonDisplayName(p), text)) {
		return YES;
	}
	for (NSString *prop in @[kABEmailProperty, kABPhoneProperty]) {
		ABMultiValue *list = [p valueForProperty: prop];
		for (NSUInteger i = 0; i < [list count]; i++) {
			if (string_contains([list valueAtIndex: i], text)) {
				return YES;
			}
		}
	}
	return NO;
}

- (void)reloadPeople
{
	NSArray *groups = [self selectedGroups];
	NSMutableOrderedSet *people = [NSMutableOrderedSet orderedSet];
	if ([groups count] == 0) {
		[people addObjectsFromArray: [[self book] people]];
	}
	for (ABGroup *g in groups) {
		[people addObjectsFromArray: [g members]];
	}
	/* while typing, the field editor holds the text; the field catches up only afterwards */
	NSText *editor = [_search currentEditor];
	NSString *text = editor != nil ? [editor string] : [_search stringValue];
	NSMutableArray *rows = [NSMutableArray array];
	for (ABPerson *p in people) {
		if ([self person: p matches: text]) {
			[rows addObject: p];
		}
	}
	[rows sortUsingComparator: ^NSComparisonResult(id a, id b) {
		return [ABPersonSortName(a) localizedCaseInsensitiveCompare: ABPersonSortName(b)];
	}];
	NSArray *selected = [self selectedRecords];
	_peopleRows = rows;
	_updating = YES;
	[_peopleTable reloadData];
	NSMutableIndexSet *keep = [NSMutableIndexSet indexSet];
	for (ABRecord *r in selected) {
		NSUInteger i = [_peopleRows indexOfObject: r];
		if (i != NSNotFound) {
			[keep addIndex: i];
		}
	}
	[_peopleTable selectRowIndexes: keep byExtendingSelection: NO];
	_updating = NO;
}

- (void)bookChanged:(NSNotification *)note
{
	[self reloadGroups];
}

- (void)searchChanged:(id)sender
{
	[self reloadPeople];
	[self post: ABPeoplePickerNameSelectionDidChangeNotification];
}

- (void)controlTextDidChange:(NSNotification *)note
{
	if ([note object] == _search) {
		[self searchChanged: _search];
	}
}

- (void)post:(NSString *)name
{
	[[NSNotificationCenter defaultCenter] postNotificationName: name object: self];
}

#pragma mark Table data

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
	return table == _groupTable ? (NSInteger)[_groupRows count] : (NSInteger)[_peopleRows count];
}

- (NSString *)valueOf:(NSString *)property forPerson:(ABPerson *)p
{
	id v = [p valueForProperty: property];
	if ([v isKindOfClass: [ABMultiValue class]]) {
		NSArray *chosen = [self selectedIdentifiersForPerson: p];
		id one = [chosen count] > 0 && [property isEqual: _displayedProperty] ? [v valueForIdentifier: chosen[0]]
			: [v valueForIdentifier: [v primaryIdentifier]];
		v = one;
	}
	if ([v isKindOfClass: [NSDictionary class]]) {
		return [[[self book] formattedAddressFromDictionary: v] string];
	}
	return [v isKindOfClass: [NSString class]] ? v : [v description];
}

- (id)tableView:(NSTableView *)table objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
	if (table == _groupTable) {
		id g = _groupRows[row];
		return g == [NSNull null] ? ABLocalized(@"All") : [g valueForProperty: kABGroupNameProperty];
	}
	ABPerson *p = _peopleRows[row];
	if ([[column identifier] isEqual: @"Name"]) {
		return ABPersonDisplayName(p);
	}
	return [self valueOf: [column identifier] forPerson: p];
}

- (void)tableViewSelectionDidChange:(NSNotification *)note
{
	if (_updating) {
		return;
	}
	if ([note object] == _groupTable) {
		[self reloadPeople];
		[self post: ABPeoplePickerGroupSelectionDidChangeNotification];
	} else {
		[self post: ABPeoplePickerNameSelectionDidChangeNotification];
		[self post: ABPeoplePickerValueSelectionDidChangeNotification];
	}
}

- (void)groupDoubleClicked:(id)sender
{
	if (_target != nil && _groupDoubleAction != NULL) {
		[NSApp sendAction: _groupDoubleAction to: _target from: self];
	}
}

- (void)nameDoubleClicked:(id)sender
{
	if (_target != nil && _nameDoubleAction != NULL) {
		[NSApp sendAction: _nameDoubleAction to: _target from: self];
	}
}

#pragma mark Properties

- (NSView *)accessoryView
{
	return _accessoryView;
}

- (void)setAccessoryView:(NSView *)view
{
	[_accessoryView removeFromSuperview];
	_accessoryView = view;
	if (view != nil) {
		[self addSubview: view];
	}
	[self tile];
}

- (BOOL)allowsMultipleSelection
{
	return [_peopleTable allowsMultipleSelection];
}

- (void)setAllowsMultipleSelection:(BOOL)allows
{
	[_peopleTable setAllowsMultipleSelection: allows];
}

- (void)setAllowsGroupSelection:(BOOL)allows
{
	_allowsGroupSelection = allows;
	[self tile];
}

- (void)addProperty:(NSString *)property
{
	if (property == nil || [_properties containsObject: property]) {
		return;
	}
	[_properties addObject: property];
	NSTableColumn *c = [[NSTableColumn alloc] initWithIdentifier: property];
	[[c headerCell] setStringValue: [self columnTitleForProperty: property]];
	[c setEditable: NO];
	[c setResizingMask: NSTableColumnAutoresizingMask | NSTableColumnUserResizingMask];
	[_peopleTable addTableColumn: c];
	if (_displayedProperty == nil) {
		_displayedProperty = property;
	}
	[self tile];
	[_peopleTable reloadData];
}

- (void)removeProperty:(NSString *)property
{
	if (![_properties containsObject: property]) {
		return;
	}
	[_properties removeObject: property];
	NSTableColumn *c = [_peopleTable tableColumnWithIdentifier: property];
	if (c != nil) {
		[_peopleTable removeTableColumn: c];
	}
	if ([_displayedProperty isEqual: property]) {
		_displayedProperty = [_properties firstObject];
	}
	[_peopleTable reloadData];
}

- (NSArray *)properties
{
	return [_properties copy];
}

- (void)setColumnTitle:(NSString *)title forProperty:(NSString *)property
{
	if (property == nil) {
		return;
	}
	if (title != nil) {
		_titles[property] = title;
	} else {
		[_titles removeObjectForKey: property];
	}
	[[[_peopleTable tableColumnWithIdentifier: property] headerCell] setStringValue: [self columnTitleForProperty: property]];
	[[_peopleTable headerView] setNeedsDisplay: YES];
}

- (NSString *)columnTitleForProperty:(NSString *)property
{
	return _titles[property] ?: ABLocalizedPropertyOrLabel(property);
}

- (NSString *)displayedProperty
{
	return _displayedProperty;
}

- (void)setDisplayedProperty:(NSString *)property
{
	if ([property isEqual: _displayedProperty]) {
		return;
	}
	[self addProperty: property];
	_displayedProperty = [property copy];
	[_chosenIds removeAllObjects];
	[_peopleTable reloadData];
	[self post: ABPeoplePickerDisplayedPropertyDidChangeNotification];
}

- (NSString *)autosaveName
{
	return _autosaveName;
}

- (void)setAutosaveName:(NSString *)name
{
	_autosaveName = [name copy];
	if (name != nil) {
		[_peopleTable setAutosaveName: [name stringByAppendingString: @" People"]];
		[_peopleTable setAutosaveTableColumns: YES];
		[_groupTable setAutosaveName: [name stringByAppendingString: @" Groups"]];
	}
}

#pragma mark Selection

- (NSArray *)selectedGroups
{
	NSMutableArray *groups = [NSMutableArray array];
	NSIndexSet *rows = [_groupTable selectedRowIndexes];
	/* a block, not firstIndex: a table not built yet gives nil, whose firstIndex is 0, not NSNotFound */
	[rows enumerateIndexesUsingBlock: ^(NSUInteger i, BOOL *stop) {
		if (i < [self->_groupRows count] && self->_groupRows[i] != [NSNull null]) {
			[groups addObject: self->_groupRows[i]];
		}
	}];
	return groups;
}

- (NSArray *)selectedRecords
{
	NSMutableArray *records = [NSMutableArray array];
	NSIndexSet *rows = [_peopleTable selectedRowIndexes];
	[rows enumerateIndexesUsingBlock: ^(NSUInteger i, BOOL *stop) {
		if (i < [self->_peopleRows count]) {
			[records addObject: self->_peopleRows[i]];
		}
	}];
	return records;
}

- (NSArray *)selectedIdentifiersForPerson:(ABPerson *)person
{
	if (person == nil || _displayedProperty == nil || _valueSelectionBehavior == ABNoValueSelection) {
		return nil;
	}
	NSArray *chosen = _chosenIds[[person uniqueId]];
	if (chosen != nil) {
		return chosen;
	}
	ABMultiValue *list = [person valueForProperty: _displayedProperty];
	NSString *primary = [list isKindOfClass: [ABMultiValue class]] ? [list primaryIdentifier] : nil;
	return primary != nil ? @[primary] : @[];
}

- (void)selectGroup:(ABGroup *)group byExtendingSelection:(BOOL)extend
{
	NSUInteger i = [_groupRows indexOfObject: group];
	if (i != NSNotFound) {
		[_groupTable selectRowIndexes: [NSIndexSet indexSetWithIndex: i] byExtendingSelection: NO];
	}
}

- (void)selectRecord:(ABRecord *)record byExtendingSelection:(BOOL)extend
{
	if ([record isKindOfClass: [ABGroup class]]) {
		[self selectGroup: (ABGroup *)record byExtendingSelection: extend];
		return;
	}
	NSUInteger i = [_peopleRows indexOfObject: record];
	if (i == NSNotFound) {
		/* a person not shown: show everyone first */
		[_search setStringValue: @""];
		[_groupTable selectRowIndexes: [NSIndexSet indexSetWithIndex: 0] byExtendingSelection: NO];
		[self reloadPeople];
		i = [_peopleRows indexOfObject: record];
	}
	if (i != NSNotFound) {
		[_peopleTable selectRowIndexes: [NSIndexSet indexSetWithIndex: i] byExtendingSelection: extend];
		[_peopleTable scrollRowToVisible: i];
	}
}

- (void)selectIdentifier:(NSString *)identifier forPerson:(ABPerson *)person byExtendingSelection:(BOOL)extend
{
	if (person == nil || identifier == nil) {
		return;
	}
	NSMutableArray *chosen = extend ? [[self selectedIdentifiersForPerson: person] mutableCopy] : [NSMutableArray array];
	if (_valueSelectionBehavior == ABSingleValueSelection) {
		[chosen removeAllObjects];
	}
	if (![chosen containsObject: identifier]) {
		[chosen addObject: identifier];
	}
	_chosenIds[[person uniqueId]] = chosen;
	[_peopleTable reloadData];
	[self post: ABPeoplePickerValueSelectionDidChangeNotification];
}

- (void)deselectGroup:(ABGroup *)group
{
	NSUInteger i = [_groupRows indexOfObject: group];
	if (i != NSNotFound) {
		[_groupTable deselectRow: i];
	}
}

- (void)deselectRecord:(ABRecord *)record
{
	NSUInteger i = [_peopleRows indexOfObject: record];
	if (i != NSNotFound) {
		[_peopleTable deselectRow: i];
	}
}

- (void)deselectIdentifier:(NSString *)identifier forPerson:(ABPerson *)person
{
	NSMutableArray *chosen = [[self selectedIdentifiersForPerson: person] mutableCopy];
	[chosen removeObject: identifier];
	if (person != nil) {
		_chosenIds[[person uniqueId]] = chosen;
	}
	[_peopleTable reloadData];
	[self post: ABPeoplePickerValueSelectionDidChangeNotification];
}

- (void)deselectAll:(id)sender
{
	[_peopleTable deselectAll: sender];
	[_chosenIds removeAllObjects];
}

- (void)clearSearchField:(id)sender
{
	[_search setStringValue: @""];
	[self reloadPeople];
}

@end

@implementation ABPeoplePickerView (ABPeoplePickerConvenience)

- (NSArray *)selectedValues
{
	NSMutableArray *values = [NSMutableArray array];
	for (ABRecord *r in [self selectedRecords]) {
		if (![r isKindOfClass: [ABPerson class]] || _displayedProperty == nil) {
			continue;
		}
		id v = [r valueForProperty: _displayedProperty];
		if ([v isKindOfClass: [ABMultiValue class]]) {
			for (NSString *identifier in [self selectedIdentifiersForPerson: (ABPerson *)r]) {
				id one = [v valueForIdentifier: identifier];
				if (one != nil) {
					[values addObject: one];
				}
			}
		} else if (v != nil) {
			[values addObject: v];
		}
	}
	return values;
}

- (NSArray *)selectedIds
{
	NSMutableArray *ids = [NSMutableArray array];
	for (ABRecord *r in [self selectedRecords]) {
		[ids addObject: [r uniqueId]];
	}
	if ([ids count] == 0) {
		for (ABGroup *g in [self selectedGroups]) {
			[ids addObject: [g uniqueId]];
		}
	}
	return ids;
}

- (void)editInAddressBook:(id)sender
{
	ABShowRecordsInAddressBook([self selectedIds], YES);
}

- (void)selectInAddressBook:(id)sender
{
	ABShowRecordsInAddressBook([self selectedIds], NO);
}

@end
