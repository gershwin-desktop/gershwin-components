/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * One window with three columns, as an address book of the time had them:
 * the groups, the names in the group chosen, and the card of the name
 * chosen. Changes are saved when a card is left or the program quits, so
 * the other programs see them at once.
 */

#import "ABAppController.h"
#import <AddressBook/AddressBookUI.h>

static NSString * const ABPeoplePboardType = @"ABPeopleUniqueIds";

#define TOP_H 38.0
#define BAR_H 26.0
#define GROUP_W 150.0
#define NAME_W 210.0
#define GAP 1.0

static NSMenuItem *add_item(NSMenu *m, NSString *title, SEL action, NSString *key, id target)
{
	NSMenuItem *i = (NSMenuItem *)[m addItemWithTitle: title action: action keyEquivalent: key ?: @""];
	[i setTarget: target];
	if ([key length] == 1 && [key characterAtIndex: 0] >= 'A' && [key characterAtIndex: 0] <= 'Z') {
		[i setKeyEquivalentModifierMask: NSCommandKeyMask | NSShiftKeyMask];
	}
	return i;
}

static NSMenu *add_submenu(NSMenu *parent, NSString *title)
{
	NSMenu *m = [[NSMenu alloc] initWithTitle: title];
	[parent setSubmenu: m forItem: add_item(parent, title, NULL, nil, nil)];
	return m;
}

/* Lays out the three columns and the bars under them when the window changes size */
@interface ABColumnsView : NSView
@property (nonatomic, weak) id controller;
@end

@interface ABAppController ()
- (void)tile;
@end

@implementation ABColumnsView
- (BOOL)isFlipped
{
	return YES;
}

- (void)resizeSubviewsWithOldSize:(NSSize)old
{
	[self.controller tile];
}

- (void)drawRect:(NSRect)rect
{
	[[NSColor windowBackgroundColor] set];
	NSRectFill(rect);
}
@end

/* The names table: Delete removes the cards chosen */
@interface ABNamesTable : NSTableView
@end

@implementation ABNamesTable
- (void)keyDown:(NSEvent *)event
{
	unichar c = [[event charactersIgnoringModifiers] length] > 0 ? [[event charactersIgnoringModifiers] characterAtIndex: 0] : 0;
	if (c == NSDeleteCharacter || c == NSBackspaceCharacter || c == NSDeleteFunctionKey) {
		[NSApp sendAction: @selector(delete:) to: nil from: self];
		return;
	}
	[super keyDown: event];
}
@end

@implementation ABAppController
{
	NSWindow *_window;
	ABColumnsView *_columns;
	NSSearchField *_search;
	NSScrollView *_groupScroll, *_nameScroll, *_cardScroll;
	NSTableView *_groupTable;
	ABNamesTable *_nameTable;
	ABPersonView *_personView;
	NSButton *_addGroup, *_addPerson, *_edit;
	NSSegmentedControl *_views; /* Card and Column, Card Only */
	NSButton *_previous, *_next; /* Card Only: the cards one after another */
	BOOL _cardOnly;
	NSTextField *_count;
	NSArray *_groupRows; /* NSNull: All, then the groups */
	NSArray *_nameRows;
	BOOL _reloading;
	NSPanel *_preferences;
	NSButton *_before, *_after; /* the name order in Preferences */
}

- (ABAddressBook *)book
{
	return [ABAddressBook sharedAddressBook];
}

#pragma mark Starting

- (void)applicationWillFinishLaunching:(NSNotification *)note
{
	[self buildMenus];
	[self buildWindow];
	/* loaded now: a file opened at launch arrives before the launch has finished */
	[self reloadGroups];
}

- (void)applicationDidFinishLaunching:(NSNotification *)note
{
	[[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(bookChangedElsewhere:)
		name: kABDatabaseChangedExternallyNotification object: nil];
	[[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(cardEdited:)
		name: ABPersonViewDidChangePersonNotification object: _personView];
	@try {
		[[NSDistributedNotificationCenter defaultCenter] addObserver: self selector: @selector(showRecordsRequested:)
			name: ABShowRecordsNotification object: nil];
	} @catch (NSException *e) {
	}
	[_window makeKeyAndOrderFront: self];
	[self showPendingRecords];
	if ([_nameRows count] > 0 && [_nameTable selectedRow] < 0) {
		[self selectPerson: [self.book me] ?: _nameRows[0]];
	}
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app
{
	return YES;
}

- (void)applicationWillTerminate:(NSNotification *)note
{
	[_personView setEditing: NO];
	[self.book save];
}

- (BOOL)application:(NSApplication *)app openFile:(NSString *)path
{
	/* the cards come into this window, so it shows before any question about them */
	[_window makeKeyAndOrderFront: self];
	return [self importFiles: @[path]] > 0;
}

#pragma mark The window

- (NSTableView *)tableWithTitle:(NSString *)title identifier:(NSString *)identifier class:(Class)cls
{
	NSTableView *t = [[cls alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
	NSTableColumn *c = [[NSTableColumn alloc] initWithIdentifier: identifier];
	[[c headerCell] setStringValue: title];
	[c setEditable: [identifier isEqual: @"Group"]];
	[c setResizingMask: NSTableColumnAutoresizingMask];
	[t addTableColumn: c];
	[t setDataSource: (id)self];
	[t setDelegate: (id)self];
	[t setUsesAlternatingRowBackgroundColors: YES];
	[t setColumnAutoresizingStyle: NSTableViewLastColumnOnlyAutoresizingStyle];
	return t;
}

- (NSScrollView *)scrollFor:(NSView *)view
{
	NSScrollView *s = [[NSScrollView alloc] initWithFrame: NSZeroRect];
	[s setDocumentView: view];
	[s setHasVerticalScroller: YES];
	[s setAutohidesScrollers: YES];
	[s setBorderType: NSBezelBorder];
	[_columns addSubview: s];
	return s;
}

- (NSButton *)barButton:(NSString *)title action:(SEL)action tip:(NSString *)tip
{
	NSButton *b = [[NSButton alloc] initWithFrame: NSZeroRect];
	[b setTitle: title];
	[b setBezelStyle: NSRoundedBezelStyle];
	[b setFont: [NSFont systemFontOfSize: 12]];
	[b setTarget: self];
	[b setAction: action];
	[b setToolTip: tip];
	[_columns addSubview: b];
	return b;
}

- (void)buildWindow
{
	NSRect frame = NSMakeRect(0, 0, 860, 540);
	_window = [[NSWindow alloc] initWithContentRect: frame
		styleMask: NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask | NSResizableWindowMask
		backing: NSBackingStoreBuffered defer: NO];
	[_window setTitle: NSLocalizedString(@"Address Book", nil)];
	[_window setMinSize: NSMakeSize(640, 360)];
	[_window setFrameAutosaveName: @"AddressBook"];
	if (![_window setFrameUsingName: @"AddressBook"]) {
		[_window center];
	}
	_columns = [[ABColumnsView alloc] initWithFrame: frame];
	_columns.controller = self;
	[_columns setAutoresizesSubviews: YES];
	[_window setContentView: _columns];

	_search = [[NSSearchField alloc] initWithFrame: NSZeroRect];
	[[_search cell] setPlaceholderString: NSLocalizedString(@"Search", nil)];
	[_search setTarget: self];
	[_search setAction: @selector(searchChanged:)];
	[_search setDelegate: (id)self];
	[_columns addSubview: _search];

	_groupTable = [self tableWithTitle: NSLocalizedString(@"Group", nil) identifier: @"Group" class: [NSTableView class]];
	[_groupTable registerForDraggedTypes: @[ABPeoplePboardType]];
	_groupScroll = [self scrollFor: _groupTable];

	_nameTable = (ABNamesTable *)[self tableWithTitle: NSLocalizedString(@"Name", nil) identifier: @"Name" class: [ABNamesTable class]];
	[_nameTable setAllowsMultipleSelection: YES];
	[_nameTable registerForDraggedTypes: @[NSFilenamesPboardType]];
	[_nameTable setDraggingSourceOperationMask: NSDragOperationCopy | NSDragOperationLink forLocal: YES];
	_nameScroll = [self scrollFor: _nameTable];

	_personView = [[ABPersonView alloc] initWithFrame: NSMakeRect(0, 0, 400, 400)];
	_cardScroll = [self scrollFor: _personView];
	[[_cardScroll contentView] setPostsBoundsChangedNotifications: YES];

	_addGroup = [self barButton: @"+" action: @selector(newGroup:) tip: NSLocalizedString(@"Add a group", nil)];
	_addPerson = [self barButton: @"+" action: @selector(newCard:) tip: NSLocalizedString(@"Add a card", nil)];
	_edit = [self barButton: NSLocalizedString(@"Edit", nil) action: @selector(toggleEditing:) tip: NSLocalizedString(@"Edit the card", nil)];
	[_edit setButtonType: NSPushOnPushOffButton];
	_previous = [self barButton: @"\u2039" action: @selector(previousCard:) tip: NSLocalizedString(@"Show the previous card", nil)];
	_next = [self barButton: @"\u203a" action: @selector(nextCard:) tip: NSLocalizedString(@"Show the next card", nil)];
	_count = [[NSTextField alloc] initWithFrame: NSZeroRect];
	[_count setBezeled: NO];
	[_count setDrawsBackground: NO];
	[_count setEditable: NO];
	[_count setSelectable: NO];
	[_count setAlignment: NSCenterTextAlignment];
	[_count setFont: [NSFont systemFontOfSize: 11]];
	[_count setTextColor: [NSColor disabledControlTextColor]];
	[_columns addSubview: _count];

	_views = [[NSSegmentedControl alloc] initWithFrame: NSZeroRect];
	[_views setSegmentCount: 2];
	[_views setLabel: NSLocalizedString(@"Card and Column", nil) forSegment: 0];
	[_views setLabel: NSLocalizedString(@"Card Only", nil) forSegment: 1];
	[[_views cell] setTrackingMode: NSSegmentSwitchTrackingSelectOne];
	[_views setFont: [NSFont systemFontOfSize: 11]];
	/* measured here: sizeToFit leaves the labels cut short */
	CGFloat total = 0;
	for (NSInteger i = 0; i < 2; i++) {
		CGFloat w = ceil([[_views labelForSegment: i] sizeWithAttributes: @{ NSFontAttributeName: [_views font] }].width) + 20;
		[_views setWidth: w forSegment: i];
		total += w;
	}
	[_views setFrameSize: NSMakeSize(total + 6, 22)];
	[_views setTarget: self];
	[_views setAction: @selector(viewChosen:)];
	[_columns addSubview: _views];
	_cardOnly = [[NSUserDefaults standardUserDefaults] boolForKey: @"ABCardOnly"];
	[_views setSelectedSegment: _cardOnly ? 1 : 0];
	[self tile];
}

- (void)tile
{
	NSRect b = [_columns bounds];
	CGFloat m = 8;
	[_search setFrame: NSMakeRect(NSMaxX(b) - 210 - m, 8, 210, 22)];
	[_views setFrameOrigin: NSMakePoint(m, 8)];
	CGFloat top = TOP_H, h = b.size.height - TOP_H - BAR_H - 2;
	CGFloat x = m;
	/* Card Only: the card alone, the lists hidden but still choosing what it shows */
	for (NSView *v in @[_groupScroll, _addGroup, _nameScroll, _addPerson]) {
		[v setHidden: _cardOnly];
	}
	[_groupScroll setFrame: NSMakeRect(x, top, GROUP_W, h)];
	[_addGroup setFrame: NSMakeRect(x, top + h + 3, 28, 22)];
	x += GROUP_W + GAP + 4;
	[_nameScroll setFrame: NSMakeRect(x, top, NAME_W, h)];
	[_addPerson setFrame: NSMakeRect(x, top + h + 3, 28, 22)];
	x += NAME_W + GAP + 4;
	if (_cardOnly) {
		x = m;
	}
	CGFloat cw = NSMaxX(b) - m - x;
	[_cardScroll setFrame: NSMakeRect(x, top, cw, h)];
	[_edit setFrame: NSMakeRect(x, top + h + 3, 60, 22)];
	[_count setFrame: NSMakeRect(x + 70, top + h + 6, cw - 140, 16)];
	[_previous setFrame: NSMakeRect(NSMaxX(b) - m - 60, top + h + 3, 28, 22)];
	[_next setFrame: NSMakeRect(NSMaxX(b) - m - 28, top + h + 3, 28, 22)];
	[_previous setHidden: !_cardOnly];
	[_next setHidden: !_cardOnly];
	[_groupTable sizeLastColumnToFit];
	[_nameTable sizeLastColumnToFit];
	NSSize content = [_cardScroll contentSize];
	[_personView setFrameSize: NSMakeSize(content.width, MAX([_personView frame].size.height, content.height))];
	[_columns setNeedsDisplay: YES];
}

- (void)setCardOnly:(BOOL)cardOnly
{
	_cardOnly = cardOnly;
	[_views setSelectedSegment: cardOnly ? 1 : 0];
	[[NSUserDefaults standardUserDefaults] setBool: cardOnly forKey: @"ABCardOnly"];
	[self tile];
	[self showSelection];
}

- (void)viewChosen:(id)sender
{
	[self setCardOnly: [_views selectedSegment] == 1];
}

- (void)showCardAndColumn:(id)sender
{
	[self setCardOnly: NO];
}

- (void)showCardOnly:(id)sender
{
	[self setCardOnly: YES];
}

#pragma mark The menus

- (void)buildMenus
{
	NSMenu *main = [[NSMenu alloc] initWithTitle: NSLocalizedString(@"Address Book", nil)], *m, *sub;

	m = add_submenu(main, NSLocalizedString(@"Address Book", nil));
	add_item(m, NSLocalizedString(@"About Address Book", nil), @selector(orderFrontStandardAboutPanel:), nil, NSApp);
	[m addItem: [NSMenuItem separatorItem]];
	add_item(m, NSLocalizedString(@"Preferences…", nil), @selector(showPreferences:), @",", self);
	[m addItem: [NSMenuItem separatorItem]];
	sub = add_submenu(m, NSLocalizedString(@"Services", nil));
	[NSApp setServicesMenu: sub];
	[m addItem: [NSMenuItem separatorItem]];
	add_item(m, NSLocalizedString(@"Hide Address Book", nil), @selector(hide:), @"h", NSApp);
	NSMenuItem *others = add_item(m, NSLocalizedString(@"Hide Others", nil), @selector(hideOtherApplications:), @"h", NSApp);
	[others setKeyEquivalentModifierMask: NSCommandKeyMask | NSAlternateKeyMask];
	add_item(m, NSLocalizedString(@"Show All", nil), @selector(unhideAllApplications:), nil, NSApp);
	[m addItem: [NSMenuItem separatorItem]];
	add_item(m, NSLocalizedString(@"Quit Address Book", nil), @selector(terminate:), @"q", NSApp);

	m = add_submenu(main, NSLocalizedString(@"File", nil));
	add_item(m, NSLocalizedString(@"New Card", nil), @selector(newCard:), @"n", self);
	add_item(m, NSLocalizedString(@"New Group", nil), @selector(newGroup:), @"N", self);
	add_item(m, NSLocalizedString(@"New Group From Selection", nil), @selector(newGroupFromSelection:), nil, self);
	[m addItem: [NSMenuItem separatorItem]];
	add_item(m, NSLocalizedString(@"Close", nil), @selector(performClose:), @"w", nil);
	add_item(m, NSLocalizedString(@"Save", nil), @selector(save:), @"s", self);
	[m addItem: [NSMenuItem separatorItem]];
	add_item(m, NSLocalizedString(@"Import vCards…", nil), @selector(importVCards:), @"o", self);
	add_item(m, NSLocalizedString(@"Export vCard…", nil), @selector(exportVCard:), nil, self);
	[m addItem: [NSMenuItem separatorItem]];
	add_item(m, NSLocalizedString(@"Print…", nil), @selector(printCard:), @"p", self);

	m = add_submenu(main, NSLocalizedString(@"Edit", nil));
	add_item(m, NSLocalizedString(@"Cut", nil), @selector(cut:), @"x", nil);
	add_item(m, NSLocalizedString(@"Copy", nil), @selector(copy:), @"c", nil);
	add_item(m, NSLocalizedString(@"Paste", nil), @selector(paste:), @"v", nil);
	add_item(m, NSLocalizedString(@"Delete", nil), @selector(delete:), nil, nil);
	add_item(m, NSLocalizedString(@"Select All", nil), @selector(selectAll:), @"a", nil);
	[m addItem: [NSMenuItem separatorItem]];
	add_item(m, NSLocalizedString(@"Edit Card", nil), @selector(toggleEditing:), @"l", self);
	add_item(m, NSLocalizedString(@"Find", nil), @selector(find:), @"f", self);

	m = add_submenu(main, NSLocalizedString(@"View", nil));
	[add_item(m, NSLocalizedString(@"Card and Column", nil), @selector(showCardAndColumn:), @"1", self) setTag: 0];
	[add_item(m, NSLocalizedString(@"Card Only", nil), @selector(showCardOnly:), @"2", self) setTag: 1];

	m = add_submenu(main, NSLocalizedString(@"Card", nil));
	add_item(m, NSLocalizedString(@"Previous Card", nil), @selector(previousCard:), @"[", self);
	add_item(m, NSLocalizedString(@"Next Card", nil), @selector(nextCard:), @"]", self);
	[m addItem: [NSMenuItem separatorItem]];
	add_item(m, NSLocalizedString(@"Make This My Card", nil), @selector(makeMyCard:), nil, self);
	add_item(m, NSLocalizedString(@"Go to My Card", nil), @selector(goToMyCard:), nil, self);
	[m addItem: [NSMenuItem separatorItem]];
	add_item(m, NSLocalizedString(@"Mark as a Company", nil), @selector(toggleCompany:), @"\\", self);
	[m addItem: [NSMenuItem separatorItem]];
	add_item(m, NSLocalizedString(@"Choose Custom Image…", nil), @selector(chooseImage:), nil, self);
	add_item(m, NSLocalizedString(@"Clear Custom Image", nil), @selector(clearImage:), nil, self);

	m = add_submenu(main, NSLocalizedString(@"Window", nil));
	add_item(m, NSLocalizedString(@"Minimize", nil), @selector(performMiniaturize:), @"m", nil);
	add_item(m, NSLocalizedString(@"Zoom", nil), @selector(performZoom:), nil, nil);
	[m addItem: [NSMenuItem separatorItem]];
	add_item(m, NSLocalizedString(@"Address Book", nil), @selector(showMainWindow:), @"0", self);
	[m addItem: [NSMenuItem separatorItem]];
	add_item(m, NSLocalizedString(@"Bring All to Front", nil), @selector(arrangeInFront:), nil, NSApp);
	[NSApp setWindowsMenu: m];

	[NSApp setMainMenu: main];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
	SEL a = [item action];
	ABPerson *p = [self selectedPerson];
	if (a == @selector(showCardAndColumn:) || a == @selector(showCardOnly:)) {
		[item setState: [item tag] == (_cardOnly ? 1 : 0) ? NSOnState : NSOffState];
		return YES;
	}
	if (a == @selector(toggleEditing:)) {
		[item setTitle: [_personView editing] ? NSLocalizedString(@"Done Editing", nil) : NSLocalizedString(@"Edit Card", nil)];
		return p != nil;
	}
	if (a == @selector(makeMyCard:) || a == @selector(chooseImage:) || a == @selector(printCard:)) {
		return p != nil;
	}
	if (a == @selector(clearImage:)) {
		return [p imageData] != nil;
	}
	if (a == @selector(toggleCompany:)) {
		BOOL company = ([[p valueForProperty: kABPersonFlags] integerValue] & kABShowAsMask) == kABShowAsCompany;
		[item setTitle: company ? NSLocalizedString(@"Mark as a Person", nil) : NSLocalizedString(@"Mark as a Company", nil)];
		return p != nil;
	}
	if (a == @selector(goToMyCard:)) {
		return [self.book me] != nil;
	}
	if (a == @selector(exportVCard:) || a == @selector(newGroupFromSelection:)) {
		return [[self selectedPeople] count] > 0;
	}
	if (a == @selector(delete:)) {
		return [[self selectedPeople] count] > 0 || [self selectedGroup] != nil;
	}
	if (a == @selector(save:)) {
		return [self.book hasUnsavedChanges] || [_personView editing];
	}
	return YES;
}

#pragma mark Lists

- (ABGroup *)selectedGroup
{
	NSInteger row = [_groupTable selectedRow];
	return row > 0 && row < (NSInteger)[_groupRows count] ? _groupRows[row] : nil;
}

- (NSArray *)selectedPeople
{
	NSMutableArray *people = [NSMutableArray array];
	NSIndexSet *rows = [_nameTable selectedRowIndexes];
	/* a block, not firstIndex: menus are checked before the table exists, and nil's firstIndex is 0 */
	[rows enumerateIndexesUsingBlock: ^(NSUInteger i, BOOL *stop) {
		if (i < [self->_nameRows count]) {
			[people addObject: self->_nameRows[i]];
		}
	}];
	return people;
}

- (ABPerson *)selectedPerson
{
	NSArray *people = [self selectedPeople];
	return [people count] == 1 ? people[0] : nil;
}

- (void)reloadGroups
{
	ABGroup *selected = [self selectedGroup];
	NSArray *groups = [[self.book groups] sortedArrayUsingComparator: ^NSComparisonResult(id a, id b) {
		return [[a valueForProperty: kABGroupNameProperty] ?: @"" localizedCaseInsensitiveCompare:
			[b valueForProperty: kABGroupNameProperty] ?: @""];
	}];
	_groupRows = [@[[NSNull null]] arrayByAddingObjectsFromArray: groups];
	_reloading = YES;
	[_groupTable reloadData];
	NSUInteger row = selected != nil ? [_groupRows indexOfObject: selected] : 0;
	[_groupTable selectRowIndexes: [NSIndexSet indexSetWithIndex: row == NSNotFound ? 0 : row] byExtendingSelection: NO];
	_reloading = NO;
	[self reloadNames];
}

/* folded up front: GNUstep base finds nothing when case and diacritic insensitive search are combined */
static NSString *folded(NSString *s)
{
	return [s stringByFoldingWithOptions: NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale: nil];
}

/* text comes folded; nil would answer a zero range and so match every card */
static BOOL string_contains(id value, NSString *text)
{
	return [value isKindOfClass: [NSString class]] && [folded(value) rangeOfString: text].location != NSNotFound;
}

static BOOL person_matches(ABPerson *p, NSString *text)
{
	if ([text length] == 0) {
		return YES;
	}
	text = folded(text);
	for (NSString *prop in @[kABFirstNameProperty, kABLastNameProperty, kABOrganizationProperty, kABNicknameProperty,
			kABJobTitleProperty, kABNoteProperty]) {
		if (string_contains([p valueForProperty: prop], text)) {
			return YES;
		}
	}
	if (string_contains(ABPersonDisplayName(p), text)) {
		return YES;
	}
	for (NSString *prop in @[kABEmailProperty, kABPhoneProperty, kABAddressProperty, kABURLsProperty]) {
		ABMultiValue *list = [p valueForProperty: prop];
		for (NSUInteger i = 0; i < [list count]; i++) {
			id v = [list valueAtIndex: i];
			for (id part in [v isKindOfClass: [NSDictionary class]] ? [v allValues] : @[v]) {
				if (string_contains(part, text)) {
					return YES;
				}
			}
		}
	}
	return NO;
}

- (void)reloadNames
{
	NSArray *selected = [self selectedPeople];
	ABGroup *group = [self selectedGroup];
	NSArray *people = group != nil ? [group members] : [self.book people];
	/* while typing, the field editor holds the text; the field catches up only afterwards */
	NSText *editor = [_search currentEditor];
	NSString *text = editor != nil ? [editor string] : [_search stringValue];
	NSMutableArray *rows = [NSMutableArray array];
	for (ABPerson *p in people) {
		if (person_matches(p, text)) {
			[rows addObject: p];
		}
	}
	[rows sortUsingComparator: ^NSComparisonResult(id a, id b) {
		return [ABPersonSortName(a) localizedCaseInsensitiveCompare: ABPersonSortName(b)];
	}];
	_nameRows = rows;
	_reloading = YES;
	[_nameTable reloadData];
	NSMutableIndexSet *keep = [NSMutableIndexSet indexSet];
	for (ABPerson *p in selected) {
		NSUInteger i = [_nameRows indexOfObject: p];
		if (i != NSNotFound) {
			[keep addIndex: i];
		}
	}
	[_nameTable selectRowIndexes: keep byExtendingSelection: NO];
	_reloading = NO;
	[self showSelection];
}

- (void)showSelection
{
	ABPerson *p = [self selectedPerson];
	if (p != [_personView person]) {
		[self leaveEditing];
		[_personView setPerson: p];
		[self tile];
	}
	NSUInteger n = [_nameRows count];
	NSUInteger at = p != nil ? [_nameRows indexOfObject: p] : NSNotFound;
	[_previous setEnabled: at != NSNotFound && at > 0];
	[_next setEnabled: at != NSNotFound && at + 1 < n];
	if (_cardOnly && at != NSNotFound) {
		/* no list to see where the card is in */
		[_count setStringValue: [NSString stringWithFormat: NSLocalizedString(@"Card %lu of %lu", nil), (unsigned long)at + 1, (unsigned long)n]];
	} else {
		[_count setStringValue: n == 1 ? NSLocalizedString(@"1 card", nil) : [NSString stringWithFormat: NSLocalizedString(@"%lu cards", nil), (unsigned long)n]];
	}
	[_edit setEnabled: p != nil];
	[_edit setState: [_personView editing] ? NSOnState : NSOffState];
}

- (void)selectPerson:(ABPerson *)p
{
	NSUInteger i = [_nameRows indexOfObject: p];
	if (i == NSNotFound) {
		[_search setStringValue: @""];
		[_groupTable selectRowIndexes: [NSIndexSet indexSetWithIndex: 0] byExtendingSelection: NO];
		[self reloadNames];
		i = [_nameRows indexOfObject: p];
	}
	if (i != NSNotFound) {
		[_nameTable selectRowIndexes: [NSIndexSet indexSetWithIndex: i] byExtendingSelection: NO];
		[_nameTable scrollRowToVisible: i];
	}
	[self showSelection];
}

- (void)searchChanged:(id)sender
{
	[self reloadNames];
	if ([_nameTable selectedRow] < 0 && [_nameRows count] > 0) {
		[_nameTable selectRowIndexes: [NSIndexSet indexSetWithIndex: 0] byExtendingSelection: NO];
		[self showSelection];
	}
}

- (void)controlTextDidChange:(NSNotification *)note
{
	if ([note object] == _search) {
		[self searchChanged: _search];
	}
}

- (void)bookChangedElsewhere:(NSNotification *)note
{
	[self reloadGroups];
}

- (void)cardEdited:(NSNotification *)note
{
	/* the name may have changed: the list shows it at once, the selection stays */
	[_nameTable reloadData];
}

#pragma mark Table data

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
	return table == _groupTable ? (NSInteger)[_groupRows count] : (NSInteger)[_nameRows count];
}

- (id)tableView:(NSTableView *)table objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
	if (table == _groupTable) {
		id g = _groupRows[row];
		return g == [NSNull null] ? NSLocalizedString(@"All", nil) : [g valueForProperty: kABGroupNameProperty];
	}
	ABPerson *p = _nameRows[row];
	return ABPersonDisplayName(p);
}

- (void)tableView:(NSTableView *)table willDisplayCell:(id)cell forTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
	if (table == _nameTable && [cell respondsToSelector: @selector(setFont:)]) {
		/* the user's own card in bold, as the card everything else is about */
		BOOL me = _nameRows[row] == [self.book me];
		[cell setFont: me ? [NSFont boldSystemFontOfSize: 12] : [NSFont systemFontOfSize: 12]];
	}
}

- (BOOL)tableView:(NSTableView *)table shouldEditTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
	return table == _groupTable && row > 0;
}

- (void)tableView:(NSTableView *)table setObjectValue:(id)value forTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
	if (table != _groupTable || row <= 0 || row >= (NSInteger)[_groupRows count]) {
		return;
	}
	NSString *name = [value description];
	if ([name length] > 0) {
		[_groupRows[row] setValue: name forProperty: kABGroupNameProperty];
		[self.book save];
		[self reloadGroups];
	}
}

- (void)tableViewSelectionDidChange:(NSNotification *)note
{
	if (_reloading) {
		return;
	}
	if ([note object] == _groupTable) {
		[self leaveEditing];
		[self reloadNames];
		if ([_nameTable selectedRow] < 0 && [_nameRows count] > 0) {
			[_nameTable selectRowIndexes: [NSIndexSet indexSetWithIndex: 0] byExtendingSelection: NO];
		}
	}
	[self showSelection];
}

#pragma mark Dragging

- (BOOL)tableView:(NSTableView *)table writeRowsWithIndexes:(NSIndexSet *)rows toPasteboard:(NSPasteboard *)pb
{
	if (table != _nameTable) {
		return NO;
	}
	NSMutableArray *ids = [NSMutableArray array];
	NSMutableArray *people = [NSMutableArray array];
	[rows enumerateIndexesUsingBlock: ^(NSUInteger i, BOOL *stop) {
		[ids addObject: [self->_nameRows[i] uniqueId]];
		[people addObject: self->_nameRows[i]];
	}];
	[pb declareTypes: @[ABPeoplePboardType, NSStringPboardType] owner: nil];
	[pb setPropertyList: ids forType: ABPeoplePboardType];
	/* dropped as text elsewhere: the cards as vCards */
	NSString *text = [[NSString alloc] initWithData: ABVCardDataFromPeople(people) encoding: NSUTF8StringEncoding];
	[pb setString: text ?: @"" forType: NSStringPboardType];
	return YES;
}

- (NSDragOperation)tableView:(NSTableView *)table validateDrop:(id<NSDraggingInfo>)info proposedRow:(NSInteger)row
	proposedDropOperation:(NSTableViewDropOperation)op
{
	NSPasteboard *pb = [info draggingPasteboard];
	if (table == _groupTable && [[pb types] containsObject: ABPeoplePboardType]) {
		if (row <= 0 || row >= (NSInteger)[_groupRows count]) {
			return NSDragOperationNone;
		}
		[table setDropRow: row dropOperation: NSTableViewDropOn];
		return NSDragOperationLink;
	}
	if (table == _nameTable && [[pb types] containsObject: NSFilenamesPboardType]) {
		[table setDropRow: -1 dropOperation: NSTableViewDropOn];
		return NSDragOperationCopy;
	}
	return NSDragOperationNone;
}

- (BOOL)tableView:(NSTableView *)table acceptDrop:(id<NSDraggingInfo>)info row:(NSInteger)row
	dropOperation:(NSTableViewDropOperation)op
{
	NSPasteboard *pb = [info draggingPasteboard];
	if (table == _groupTable) {
		if (row <= 0 || row >= (NSInteger)[_groupRows count]) {
			return NO;
		}
		ABGroup *g = _groupRows[row];
		for (NSString *uid in [pb propertyListForType: ABPeoplePboardType]) {
			ABRecord *r = [self.book recordForUniqueId: uid];
			if ([r isKindOfClass: [ABPerson class]]) {
				[g addMember: (ABPerson *)r];
			}
		}
		[self.book save];
		return YES;
	}
	return [self importFiles: [pb propertyListForType: NSFilenamesPboardType]] > 0;
}

#pragma mark Cards and groups

- (void)leaveEditing
{
	if ([_personView editing]) {
		[_personView setEditing: NO];
		[self.book save];
		[_edit setState: NSOffState];
		[_nameTable reloadData];
	}
}

- (void)toggleEditing:(id)sender
{
	if ([self selectedPerson] == nil) {
		[_edit setState: NSOffState];
		return;
	}
	if ([_personView editing]) {
		[self leaveEditing];
		[self reloadNames];
	} else {
		[_personView setEditing: YES];
		[self tile];
	}
	[_edit setState: [_personView editing] ? NSOnState : NSOffState];
}

- (void)save:(id)sender
{
	[self leaveEditing];
	[self.book save];
}

- (void)newCard:(id)sender
{
	[self leaveEditing];
	ABPerson *p = [[ABPerson alloc] initWithAddressBook: self.book];
	ABGroup *g = [self selectedGroup];
	if (g != nil) {
		[g addMember: p];
	}
	[_search setStringValue: @""];
	[self reloadNames];
	[self selectPerson: p];
	[_personView setEditing: YES];
	[_edit setState: NSOnState];
	[self tile];
}

- (ABGroup *)addGroupNamed:(NSString *)base
{
	NSString *name = base;
	NSInteger n = 2;
	NSMutableSet *names = [NSMutableSet set];
	for (ABGroup *g in [self.book groups]) {
		NSString *gn = [g valueForProperty: kABGroupNameProperty];
		if (gn != nil) {
			[names addObject: gn];
		}
	}
	while ([names containsObject: name]) {
		name = [NSString stringWithFormat: @"%@ %ld", base, (long)n++];
	}
	ABGroup *g = [[ABGroup alloc] initWithAddressBook: self.book];
	[g setValue: name forProperty: kABGroupNameProperty];
	return g;
}

- (void)editGroup:(ABGroup *)g
{
	[self.book save];
	[self reloadGroups];
	NSUInteger row = [_groupRows indexOfObject: g];
	if (row != NSNotFound) {
		[_groupTable selectRowIndexes: [NSIndexSet indexSetWithIndex: row] byExtendingSelection: NO];
		[_window makeFirstResponder: _groupTable];
		[_groupTable editColumn: 0 row: row withEvent: nil select: YES];
	}
}

- (void)newGroup:(id)sender
{
	[self leaveEditing];
	[self editGroup: [self addGroupNamed: NSLocalizedString(@"Group Name", nil)]];
}

- (void)newGroupFromSelection:(id)sender
{
	NSArray *people = [self selectedPeople];
	[self leaveEditing];
	ABGroup *g = [self addGroupNamed: NSLocalizedString(@"Group Name", nil)];
	for (ABPerson *p in people) {
		[g addMember: p];
	}
	[self editGroup: g];
}

- (void)delete:(id)sender
{
	NSResponder *first = [_window firstResponder];
	NSArray *people = [self selectedPeople];
	ABGroup *group = [self selectedGroup];
	if (first == _groupTable && group != nil) {
		NSAlert *a = [[NSAlert alloc] init];
		[a setMessageText: [NSString stringWithFormat: NSLocalizedString(@"Delete the group “%@”?", nil),
			[group valueForProperty: kABGroupNameProperty]]];
		[a setInformativeText: NSLocalizedString(@"The cards in it stay in the address book.", nil)];
		[a addButtonWithTitle: NSLocalizedString(@"Delete", nil)];
		[a addButtonWithTitle: NSLocalizedString(@"Cancel", nil)];
		if ([a runModal] == NSAlertFirstButtonReturn) {
			[self.book removeRecord: group];
			[self.book save];
			[self reloadGroups];
		}
		return;
	}
	if ([people count] == 0) {
		return;
	}
	NSAlert *a = [[NSAlert alloc] init];
	BOOL one = [people count] == 1;
	NSString *name = one ? ABPersonDisplayName(people[0]) : nil;
	if (group != nil) {
		[a setMessageText: one
			? [NSString stringWithFormat: NSLocalizedString(@"Remove “%@” from the group, or delete it from the address book?", nil), name]
			: [NSString stringWithFormat: NSLocalizedString(@"Remove these %lu cards from the group, or delete them from the address book?", nil),
				(unsigned long)[people count]]];
		[a addButtonWithTitle: NSLocalizedString(@"Remove from Group", nil)];
		[a addButtonWithTitle: NSLocalizedString(@"Cancel", nil)];
		[a addButtonWithTitle: NSLocalizedString(@"Delete", nil)];
	} else {
		[a setMessageText: one
			? [NSString stringWithFormat: NSLocalizedString(@"Delete “%@”?", nil), name]
			: [NSString stringWithFormat: NSLocalizedString(@"Delete these %lu cards?", nil), (unsigned long)[people count]]];
		[a setInformativeText: NSLocalizedString(@"The cards are taken out of every group too.", nil)];
		[a addButtonWithTitle: NSLocalizedString(@"Delete", nil)];
		[a addButtonWithTitle: NSLocalizedString(@"Cancel", nil)];
	}
	NSInteger answer = [a runModal];
	[self leaveEditing];
	if (group != nil && answer == NSAlertFirstButtonReturn) {
		for (ABPerson *p in people) {
			[group removeMember: p];
		}
	} else if ((group != nil && answer == NSAlertThirdButtonReturn) || (group == nil && answer == NSAlertFirstButtonReturn)) {
		NSInteger row = [_nameTable selectedRow];
		for (ABPerson *p in people) {
			[self.book removeRecord: p];
		}
		[_nameTable deselectAll: nil];
		[self.book save];
		[self reloadNames];
		if ([_nameRows count] > 0) {
			row = MIN(MAX(row, 0), (NSInteger)[_nameRows count] - 1);
			[_nameTable selectRowIndexes: [NSIndexSet indexSetWithIndex: row] byExtendingSelection: NO];
		}
		[self showSelection];
		return;
	} else {
		return;
	}
	[self.book save];
	[self reloadNames];
}

- (void)previousCard:(id)sender
{
	NSInteger row = [_nameTable selectedRow];
	if (row > 0) {
		[self selectPerson: _nameRows[row - 1]];
	}
}

- (void)nextCard:(id)sender
{
	NSInteger row = [_nameTable selectedRow];
	if (row + 1 < (NSInteger)[_nameRows count]) {
		[self selectPerson: _nameRows[row + 1]];
	}
}

- (void)makeMyCard:(id)sender
{
	ABPerson *p = [self selectedPerson];
	if (p != nil) {
		[self.book setMe: p];
		[self.book save];
		[_nameTable reloadData];
	}
}

- (void)goToMyCard:(id)sender
{
	ABPerson *me = [self.book me];
	if (me != nil) {
		[self leaveEditing];
		[self selectPerson: me];
	}
}

- (void)toggleCompany:(id)sender
{
	ABPerson *p = [self selectedPerson];
	if (p == nil) {
		return;
	}
	NSInteger flags = [[p valueForProperty: kABPersonFlags] integerValue];
	BOOL company = (flags & kABShowAsMask) == kABShowAsCompany;
	flags = (flags & ~kABShowAsMask) | (company ? kABShowAsPerson : kABShowAsCompany);
	[p setValue: @(flags) forProperty: kABPersonFlags];
	if (![_personView editing]) {
		[self.book save];
	}
	[_personView setPerson: p];
	[self reloadNames];
}

- (void)chooseImage:(id)sender
{
	ABPerson *p = [self selectedPerson];
	NSOpenPanel *panel = [NSOpenPanel openPanel];
	[panel setAllowedFileTypes: @[@"png", @"jpg", @"jpeg", @"tiff", @"tif", @"gif"]];
	if (p == nil || [panel runModal] != NSModalResponseOK) {
		return;
	}
	NSImage *image = [[NSImage alloc] initWithContentsOfURL: [panel URL]];
	if (image == nil) {
		NSBeep();
		return;
	}
	/* a card keeps a small picture: a photo of several megabytes would be in every vCard */
	NSSize s = [image size];
	CGFloat scale = MIN(1.0, 256.0 / MAX(s.width, s.height));
	NSImage *small = [[NSImage alloc] initWithSize: NSMakeSize(round(s.width * scale), round(s.height * scale))];
	[small lockFocus];
	[image drawInRect: NSMakeRect(0, 0, [small size].width, [small size].height) fromRect: NSZeroRect
		operation: NSCompositeCopy fraction: 1.0];
	NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithFocusedViewRect:
		NSMakeRect(0, 0, [small size].width, [small size].height)];
	[small unlockFocus];
	NSData *data = [rep representationUsingType: NSPNGFileType properties: @{}];
	[p setImageData: data ?: [small TIFFRepresentation]];
	[self.book save];
	[_personView setPerson: p];
}

- (void)clearImage:(id)sender
{
	ABPerson *p = [self selectedPerson];
	[p setImageData: nil];
	[self.book save];
	[_personView setPerson: p];
}

- (void)find:(id)sender
{
	[_window makeKeyAndOrderFront: self];
	[_window makeFirstResponder: _search];
}

- (void)showMainWindow:(id)sender
{
	[_window makeKeyAndOrderFront: self];
}

- (void)printCard:(id)sender
{
	[_personView print: sender];
}

#pragma mark vCards

- (NSUInteger)importFiles:(NSArray *)paths
{
	NSMutableArray *found = [NSMutableArray array];
	for (NSString *path in paths) {
		[found addObjectsFromArray: ABPeopleFromVCardData([NSData dataWithContentsOfFile: path])];
	}
	/* cards the address book seems to have already: asked about, as importing the same file twice is easy */
	NSArray *people = [self.book people];
	NSMutableArray *copies = [NSMutableArray array];
	for (ABPerson *p in found) {
		if (ABPersonFindDuplicate(people, p) != nil) {
			[copies addObject: p];
		}
	}
	if ([copies count] > 0) {
		NSAlert *a = [[NSAlert alloc] init];
		NSUInteger n = [copies count];
		[a setMessageText: n == 1 ? [NSString stringWithFormat: NSLocalizedString(@"“%@” is already in your address book.", nil),
			ABPersonDisplayName(copies[0])] : [NSString stringWithFormat: NSLocalizedString(@"%lu of these cards are already in your address book.", nil),
			(unsigned long)n]];
		[a setInformativeText: NSLocalizedString(@"A card with the same name or email address is there. Import the new cards only, or all of them?", nil)];
		[a addButtonWithTitle: NSLocalizedString(@"Import New Cards", nil)];
		[a addButtonWithTitle: NSLocalizedString(@"Cancel", nil)];
		[a addButtonWithTitle: NSLocalizedString(@"Import All", nil)];
		NSInteger r = [a runModal];
		if (r == NSAlertSecondButtonReturn) {
			return 0;
		}
		if (r == NSAlertFirstButtonReturn) {
			[found removeObjectsInArray: copies];
			if ([found count] == 0) {
				/* nothing new: show the cards already there */
				ABPerson *first = ABPersonFindDuplicate(people, copies[0]);
				[self selectPerson: first];
				return 0;
			}
		}
	}
	NSMutableArray *added = [NSMutableArray array];
	for (ABPerson *p in found) {
		if ([self.book addRecord: p]) {
			[added addObject: p];
		}
	}
	if ([added count] == 0) {
		NSAlert *a = [[NSAlert alloc] init];
		[a setMessageText: NSLocalizedString(@"No cards were found.", nil)];
		[a setInformativeText: NSLocalizedString(@"Only vCard files (.vcf) can be imported.", nil)];
		[a runModal];
		return 0;
	}
	ABGroup *g = [self selectedGroup];
	for (ABPerson *p in added) {
		[g addMember: p];
	}
	[self.book save];
	[self reloadNames];
	[self selectPerson: added[0]];
	return [added count];
}

- (void)importVCards:(id)sender
{
	NSOpenPanel *panel = [NSOpenPanel openPanel];
	[panel setAllowsMultipleSelection: YES];
	[panel setAllowedFileTypes: @[@"vcf", @"vcard"]];
	[panel setTitle: NSLocalizedString(@"Import vCards", nil)];
	if ([panel runModal] != NSModalResponseOK) {
		return;
	}
	NSMutableArray *paths = [NSMutableArray array];
	for (NSURL *url in [panel URLs]) {
		[paths addObject: [url path]];
	}
	[self leaveEditing];
	[self importFiles: paths];
}

- (void)exportVCard:(id)sender
{
	NSArray *people = [self selectedPeople];
	if ([people count] == 0) {
		return;
	}
	NSSavePanel *panel = [NSSavePanel savePanel];
	[panel setAllowedFileTypes: @[@"vcf"]];
	NSString *name = [people count] == 1 ? ABPersonDisplayName(people[0])
		: ([self selectedGroup] != nil ? [[self selectedGroup] valueForProperty: kABGroupNameProperty] : NSLocalizedString(@"Cards", nil));
	[panel setNameFieldStringValue: [name stringByAppendingPathExtension: @"vcf"]];
	if ([panel runModal] != NSModalResponseOK) {
		return;
	}
	[self leaveEditing];
	if (![ABVCardDataFromPeople(people) writeToURL: [panel URL] atomically: YES]) {
		NSAlert *a = [[NSAlert alloc] init];
		[a setMessageText: NSLocalizedString(@"The vCard could not be saved.", nil)];
		[a runModal];
	}
}

#pragma mark Requests of other programs

- (void)showRecords:(NSDictionary *)request
{
	NSArray *ids = request[@"Records"];
	ABRecord *first = nil;
	for (NSString *uid in ids) {
		ABRecord *r = [self.book recordForUniqueId: uid];
		if (r != nil) {
			first = r;
			break;
		}
	}
	[NSApp activateIgnoringOtherApps: YES];
	[_window makeKeyAndOrderFront: self];
	if ([first isKindOfClass: [ABGroup class]]) {
		NSUInteger row = [_groupRows indexOfObject: first];
		if (row != NSNotFound) {
			[_groupTable selectRowIndexes: [NSIndexSet indexSetWithIndex: row] byExtendingSelection: NO];
		}
	} else if (first != nil) {
		[self leaveEditing];
		[self selectPerson: (ABPerson *)first];
		if ([request[@"Edit"] boolValue]) {
			[self toggleEditing: self];
		}
	}
}

- (void)showPendingRecords
{
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	NSDictionary *pending = [d dictionaryForKey: @"ABPendingShowRecords"];
	if (pending != nil) {
		[d removeObjectForKey: @"ABPendingShowRecords"];
		[d synchronize];
		[self showRecords: pending];
	}
}

- (void)showRecordsRequested:(NSNotification *)note
{
	[[NSUserDefaults standardUserDefaults] removeObjectForKey: @"ABPendingShowRecords"];
	[self showRecords: [note userInfo]];
}

#pragma mark Preferences

static NSTextField *pref_label(NSString *text, NSRect frame)
{
	NSTextField *label = [[NSTextField alloc] initWithFrame: frame];
	[label setStringValue: text];
	[label setBezeled: NO];
	[label setBordered: NO];
	[label setDrawsBackground: NO];
	[label setEditable: NO];
	/* not selectable: the panel would open with the label's text selected */
	[label setSelectable: NO];
	[label setAlignment: NSRightTextAlignment];
	return label;
}

- (void)showPreferences:(id)sender
{
	if (_preferences == nil) {
		_preferences = [[NSPanel alloc] initWithContentRect: NSMakeRect(0, 0, 360, 140)
			styleMask: NSTitledWindowMask | NSClosableWindowMask backing: NSBackingStoreBuffered defer: NO];
		[_preferences setTitle: NSLocalizedString(@"Preferences", nil)];
		NSView *v = [_preferences contentView];
		[v addSubview: pref_label(NSLocalizedString(@"Show first name:", nil), NSMakeRect(10, 98, 130, 18))];
		_before = [[NSButton alloc] initWithFrame: NSMakeRect(148, 96, 190, 20)];
		[_before setButtonType: NSRadioButton];
		[_before setTitle: NSLocalizedString(@"Before last name", nil)];
		[_before setTag: kABFirstNameFirst];
		_after = [[NSButton alloc] initWithFrame: NSMakeRect(148, 72, 190, 20)];
		[_after setButtonType: NSRadioButton];
		[_after setTitle: NSLocalizedString(@"Following last name", nil)];
		[_after setTag: kABLastNameFirst];
		for (NSButton *b in @[_before, _after]) {
			[b setTarget: self];
			[b setAction: @selector(nameOrderChanged:)];
			[v addSubview: b];
		}
		BOOL lastFirst = [self.book defaultNameOrdering] == kABLastNameFirst;
		[_before setState: lastFirst ? NSOffState : NSOnState];
		[_after setState: lastFirst ? NSOnState : NSOffState];

		[v addSubview: pref_label(NSLocalizedString(@"Sort by:", nil), NSMakeRect(10, 32, 130, 18))];
		NSPopUpButton *sort = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(146, 27, 150, 26) pullsDown: NO];
		[sort addItemsWithTitles: @[NSLocalizedString(@"Last Name", nil), NSLocalizedString(@"First Name", nil)]];
		[sort selectItemAtIndex: [[NSUserDefaults standardUserDefaults] boolForKey: @"ABSortByFirstName"] ? 1 : 0];
		[sort setTarget: self];
		[sort setAction: @selector(sortOrderChanged:)];
		[v addSubview: sort];
		[_preferences center];
	}
	[_preferences makeKeyAndOrderFront: self];
}

/* in the global domain: every program shows and sorts names alike */
- (void)setGlobalDefault:(id)value forKey:(NSString *)key
{
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	NSMutableDictionary *global = [[d persistentDomainForName: NSGlobalDomain] mutableCopy] ?: [NSMutableDictionary dictionary];
	global[key] = value;
	[d setPersistentDomain: global forName: NSGlobalDomain];
	[d synchronize];
}

- (void)nameOrderChanged:(NSButton *)sender
{
	[_before setState: sender == _before ? NSOnState : NSOffState];
	[_after setState: sender == _after ? NSOnState : NSOffState];
	[self setGlobalDefault: @([sender tag]) forKey: @"ABNameOrdering"];
	[_nameTable reloadData];
	[_personView setPerson: [_personView person]];
}

- (void)sortOrderChanged:(NSPopUpButton *)sender
{
	[self setGlobalDefault: @([sender indexOfSelectedItem] == 1) forKey: @"ABSortByFirstName"];
	[self reloadNames];
}

@end
