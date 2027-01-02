/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DefaultsPane.h"
#import "AppearanceMetrics.h"
#import "DefaultsRules.h"
#import "PaneL10n.h"

static const CGFloat PaneWidth = 640;
static const CGFloat PaneHeight = 380;
static const CGFloat ListWidth = 260;
static const CGFloat PopUpHeight = 22;
static const CGFloat ButtonWidth = 120;
static const CGFloat SummaryLines = 4;

@implementation Defaults {
  DefaultsGlobalStore *_store;
  NSArray *_shown;
  DefaultsEntry *_entry;
  id _current;
  NSSearchField *_search;
  NSTableView *_keys;
  NSTextField *_category;
  NSTextField *_summary;
  NSView *_editor;
  NSTextField *_text;
  NSPopUpButton *_popUp;
  NSTableView *_items;
  NSTextField *_newItem;
  NSMutableArray *_array;
  NSButton *_set;
  NSButton *_default;
}

- (NSString *)mainNibName
{
  return nil;
}

#pragma mark - The view

- (NSTextField *)labelIn:(NSView *)view frame:(NSRect)frame font:(NSFont *)font
{
  NSTextField *label = [[NSTextField alloc] initWithFrame: frame];
  [label setBezeled: NO];
  [label setDrawsBackground: NO];
  [label setEditable: NO];
  [label setSelectable: NO];
  [label setFont: font];
  [view addSubview: label];
  return label;
}

- (NSButton *)buttonIn:(NSView *)view frame:(NSRect)frame title:(NSString *)title action:(SEL)action
{
  NSButton *button = [[NSButton alloc] initWithFrame: frame];
  [button setBezelStyle: NSRoundedBezelStyle];
  [button setTitle: title];
  [button setFont: METRICS_FONT_SYSTEM_REGULAR_13];
  [button setTarget: self];
  [button setAction: action];
  [view addSubview: button];
  return button;
}

- (NSTextField *)fieldIn:(NSView *)view frame:(NSRect)frame
{
  NSTextField *field = [[NSTextField alloc] initWithFrame: frame];
  [field setFont: METRICS_FONT_SYSTEM_REGULAR_13];
  [field setDelegate: self];
  [view addSubview: field];
  return field;
}

- (NSTableView *)tableIn:(NSView *)view frame:(NSRect)frame
{
  NSScrollView *scroll = [[NSScrollView alloc] initWithFrame: frame];
  [scroll setHasVerticalScroller: YES];
  [scroll setBorderType: NSBezelBorder];
  NSTableView *table = [[NSTableView alloc] initWithFrame: [[scroll contentView] bounds]];
  NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier: @"name"];
  [column setEditable: NO];
  [column setWidth: NSWidth([[scroll contentView] bounds])];
  [table addTableColumn: column];
  [table setHeaderView: nil];
  [table setAllowsMultipleSelection: NO];
  [table setDataSource: self];
  [table setDelegate: self];
  [scroll setDocumentView: table];
  [view addSubview: scroll];
  return table;
}

- (NSView *)loadMainView
{
  if (_mainView != nil)
    {
      return _mainView;
    }
  _store = [[DefaultsGlobalStore alloc] init];
  _shown = [DefaultsEntry allEntries];
  _mainView = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, PaneWidth, PaneHeight)];

  CGFloat top = PaneHeight - METRICS_CONTENT_TOP_MARGIN;
  CGFloat bottom = METRICS_CONTENT_BOTTOM_MARGIN;
  CGFloat left = METRICS_CONTENT_SIDE_MARGIN;
  _search = [[NSSearchField alloc] initWithFrame:
    NSMakeRect(left, top - METRICS_TEXT_INPUT_FIELD_HEIGHT, ListWidth,
               METRICS_TEXT_INPUT_FIELD_HEIGHT)];
  [[_search cell] setPlaceholderString: PPLocalizedString(@"Search")];
  /* The search field does not pass its changes on to a delegate. */
  [[NSNotificationCenter defaultCenter] addObserver: self
    selector: @selector(searchChanged:)
        name: NSControlTextDidChangeNotification
      object: _search];
  [_search setTarget: self];
  [_search setAction: @selector(search:)];
  [_mainView addSubview: _search];
  _keys = [self tableIn: _mainView
                  frame: NSMakeRect(left, bottom, ListWidth,
                                    NSMinY([_search frame]) - METRICS_SPACE_8 - bottom)];
  /* The table asked for its rows before it was known as the key list. */
  [_keys reloadData];

  CGFloat x = left + ListWidth + METRICS_SPACE_16;
  CGFloat width = PaneWidth - METRICS_CONTENT_SIDE_MARGIN - x;
  CGFloat line = ceil([METRICS_FONT_SYSTEM_REGULAR_13 defaultLineHeightForFont]);
  _category = [self labelIn: _mainView frame: NSMakeRect(x, top - line, width, line)
                       font: METRICS_FONT_SYSTEM_BOLD_13];
  _summary = [self labelIn: _mainView
                     frame: NSMakeRect(x, NSMinY([_category frame]) - METRICS_SPACE_8
                                          - SummaryLines * line,
                                       width, SummaryLines * line)
                      font: METRICS_FONT_SYSTEM_REGULAR_13];
  [[_summary cell] setWraps: YES];

  _set = [self buttonIn: _mainView
                  frame: NSMakeRect(PaneWidth - METRICS_CONTENT_SIDE_MARGIN - ButtonWidth, bottom,
                                    ButtonWidth, METRICS_BUTTON_HEIGHT)
                  title: PPLocalizedString(@"Set") action: @selector(set:)];
  _default = [self buttonIn: _mainView
                      frame: NSMakeRect(NSMinX([_set frame]) - METRICS_BUTTON_HORIZ_INTERSPACE
                                          - ButtonWidth, bottom, ButtonWidth, METRICS_BUTTON_HEIGHT)
                      title: PPLocalizedString(@"Default value") action: @selector(loadDefault:)];
  CGFloat editorY = NSMaxY([_set frame]) + METRICS_SPACE_16;
  _editor = [[NSView alloc] initWithFrame:
    NSMakeRect(x, editorY, width, NSMinY([_summary frame]) - METRICS_SPACE_16 - editorY)];
  [_mainView addSubview: _editor];

  [self setInitialKeyView: _search];
  [self showEntry: nil];
  return _mainView;
}

#pragma mark - The editor

- (void)buildEditor
{
  [[_editor subviews] makeObjectsPerformSelector: @selector(removeFromSuperview)];
  _text = nil;
  _popUp = nil;
  _items = nil;
  _newItem = nil;
  if (_entry == nil)
    {
      return;
    }
  CGFloat width = NSWidth([_editor bounds]);
  CGFloat height = NSHeight([_editor bounds]);
  switch (_entry.type)
    {
      case DefaultsTypeString:
      case DefaultsTypeNumber:
        _text = [self fieldIn: _editor
                        frame: NSMakeRect(0, height - METRICS_TEXT_INPUT_FIELD_HEIGHT, width,
                                          METRICS_TEXT_INPUT_FIELD_HEIGHT)];
        break;
      case DefaultsTypeBool:
      case DefaultsTypeList:
        _popUp = [[NSPopUpButton alloc] initWithFrame:
          NSMakeRect(0, height - PopUpHeight, width, PopUpHeight) pullsDown: NO];
        [_popUp addItemsWithTitles: _entry.type == DefaultsTypeBool
          ? @[ PPLocalizedString(@"NO"), PPLocalizedString(@"YES") ] : _entry.choices];
        [_popUp setTarget: self];
        [_popUp setAction: @selector(edited:)];
        [_editor addSubview: _popUp];
        break;
      case DefaultsTypeArray:
        {
          CGFloat addY = METRICS_BUTTON_HEIGHT + METRICS_SPACE_8;
          CGFloat listY = addY + METRICS_TEXT_INPUT_FIELD_HEIGHT + METRICS_SPACE_8;
          _items = [self tableIn: _editor frame: NSMakeRect(0, listY, width, height - listY)];
          _newItem = [self fieldIn: _editor
                             frame: NSMakeRect(0, addY, width, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
          [self buttonIn: _editor
                   frame: NSMakeRect(width - ButtonWidth, 0, ButtonWidth, METRICS_BUTTON_HEIGHT)
                   title: PPLocalizedString(@"Add") action: @selector(addItem:)];
          [self buttonIn: _editor
                   frame: NSMakeRect(width - 2 * ButtonWidth - METRICS_BUTTON_HORIZ_INTERSPACE, 0,
                                     ButtonWidth, METRICS_BUTTON_HEIGHT)
                   title: PPLocalizedString(@"Remove") action: @selector(removeItem:)];
          break;
        }
    }
}

/* nil, for a stored value of another type, leaves the editor empty. */
- (void)load:(id)value
{
  switch (_entry.type)
    {
      case DefaultsTypeString:
        [_text setStringValue: value ?: @""];
        break;
      case DefaultsTypeNumber:
        [_text setStringValue: [value stringValue] ?: @""];
        break;
      case DefaultsTypeBool:
        [_popUp selectItemAtIndex: value == nil ? -1 : [value integerValue]];
        break;
      case DefaultsTypeList:
        [_popUp selectItemAtIndex:
          [_entry.choices containsObject: value ?: @""]
            ? (NSInteger)[_entry.choices indexOfObject: value] : -1];
        break;
      case DefaultsTypeArray:
        _array = [NSMutableArray arrayWithArray: value ?: @[]];
        [_items reloadData];
        break;
    }
  [self edited: nil];
}

- (id)editorValue
{
  switch (_entry.type)
    {
      case DefaultsTypeString:
      case DefaultsTypeNumber:
        return [_entry valueFromText: [_text stringValue]];
      case DefaultsTypeBool:
        return [_popUp indexOfSelectedItem] < 0 ? nil
          : [NSNumber numberWithInteger: [_popUp indexOfSelectedItem]];
      case DefaultsTypeList:
        return [_popUp indexOfSelectedItem] < 0 ? nil
          : [_entry.choices objectAtIndex: (NSUInteger)[_popUp indexOfSelectedItem]];
      case DefaultsTypeArray:
        return [_array copy];
    }
  return nil;
}

- (void)edited:(id)sender
{
  (void)sender;
  id value = _entry == nil ? nil : [self editorValue];
  [_set setEnabled: value != nil && ![value isEqual: _current]];
  [_default setEnabled: _entry != nil];
}

- (void)showEntry:(DefaultsEntry *)entry
{
  _entry = entry;
  [_category setStringValue: entry == nil ? @""
    : [NSString stringWithFormat: PPLocalizedString(@"Category: %@"), entry.category]];
  [_summary setStringValue: entry == nil ? @"" : PPLocalizedString(entry.summary)];
  [self buildEditor];
  if (entry == nil)
    {
      _current = nil;
      [self edited: nil];
      return;
    }
  _current = [entry shownValueForStored: [_store effectiveValueForKey: entry.key]];
  [self load: _current];
}

#pragma mark - Actions

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
}

- (void)searchChanged:(NSNotification *)notification
{
  /* The field's own value is not up to date while it is being typed in. */
  [self showMatching:
    [[[notification userInfo] objectForKey: @"NSFieldEditor"] string]];
}

- (void)search:(id)sender
{
  (void)sender;
  [self showMatching: [_search stringValue]];
}

- (void)showMatching:(NSString *)text
{
  _shown = [DefaultsEntry entriesMatching: text];
  [_keys deselectAll: nil];
  [_keys reloadData];
  NSUInteger row = _entry == nil ? NSNotFound : [_shown indexOfObject: _entry];
  if (row != NSNotFound)
    {
      [_keys selectRowIndexes: [NSIndexSet indexSetWithIndex: row] byExtendingSelection: NO];
    }
  else
    {
      [self showEntry: nil];
    }
}

- (void)controlTextDidChange:(NSNotification *)notification
{
  if ([notification object] != _search)
    {
      [self edited: nil];
    }
}

- (void)addItem:(id)sender
{
  (void)sender;
  NSString *item = [_newItem stringValue];
  if (![DefaultsEntry canAddItem: item toItems: _array])
    {
      NSBeep();
      return;
    }
  [_array addObject: item];
  [_newItem setStringValue: @""];
  [_items reloadData];
  [self edited: nil];
}

- (void)removeItem:(id)sender
{
  (void)sender;
  NSInteger row = [_items selectedRow];
  if (row < 0)
    {
      return;
    }
  [_array removeObjectAtIndex: (NSUInteger)row];
  [_items deselectAll: nil];
  [_items reloadData];
  [self edited: nil];
}

- (void)loadDefault:(id)sender
{
  (void)sender;
  [self load: _entry.paneDefault];
}

- (void)set:(id)sender
{
  (void)sender;
  [_entry writeValue: [self editorValue] toStore: _store];
  _current = [_entry shownValueForStored: [_store effectiveValueForKey: _entry.key]];
  [self load: _current];
}

- (void)didSelect
{
  [super didSelect];
  /* Another program may have changed the value meanwhile. */
  [self showEntry: _entry];
}

#pragma mark - The lists

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
  return (NSInteger)(table == _keys ? [_shown count] : [_array count]);
}

- (id)tableView:(NSTableView *)table objectValueForTableColumn:(NSTableColumn *)column
            row:(NSInteger)row
{
  (void)column;
  if (table == _keys)
    {
      return [[_shown objectAtIndex: (NSUInteger)row] key];
    }
  return [_array objectAtIndex: (NSUInteger)row];
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
  if ([notification object] != _keys || [_keys selectedRow] < 0)
    {
      return;
    }
  DefaultsEntry *entry = [_shown objectAtIndex: (NSUInteger)[_keys selectedRow]];
  if (entry != _entry)
    {
      [self showEntry: entry];
    }
}

@end
