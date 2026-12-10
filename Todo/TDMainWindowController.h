/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class TDSidebarTableView;
@class TDTaskOutlineView;
@class TDList;
@class TDTask;

/*
 * Owns the whole (single) Todo window: the wood sidebar of lists, the
 * leather task outline (tasks and their subtasks) for whichever list is
 * selected, and the small notes/add-item controls around them. Built
 * entirely in code (no gorm), laid out by -relayoutSubviewsForSize: so
 * it resizes correctly.
 */
/*
 * NSOutlineViewDataSource/Delegate are deliberately not declared here:
 * this GNUstep version's headers list every method in those two
 * protocols as required (no @optional), so formally adopting them
 * would need dozens of no-op overrides just to silence -Wprotocol.
 * -setDataSource:/-setDelegate: take a plain id, so the outline view
 * methods below are picked up at runtime exactly the same way.
 */
@interface TDMainWindowController : NSObject
    <NSTableViewDataSource, NSTableViewDelegate, NSTextViewDelegate>
{
  NSWindow *_window;

  TDSidebarTableView *_sidebarTable;
  NSScrollView *_sidebarScroll;
  NSTextField *_newListField;
  NSButton *_addListButton;

  TDTaskOutlineView *_taskOutline;
  NSScrollView *_taskScroll;
  NSScrollView *_notesScroll;
  NSTextView *_notesView;
  NSTextField *_notesHint;
  id _notesTarget; /* the TDTask (task or subtask) the notes view edits */
  NSTextField *_newTaskField;
  NSButton *_addTaskButtonRef;
  NSButton *_addSubtaskButton;

  NSButton *_syncButton;
  NSTextField *_statusLabel;

  TDList *_selectedList;
  NSMutableArray *_draggedTaskItems;
  NSIndexSet *_draggedListRows;
}

- (void)relayoutSubviewsForSize: (NSSize)size;

- (void)showWindow;

/* File menu: bring the window forward and put the cursor in the field
 * that creates a task or a list. */
- (void)newTask: (id)sender;
- (void)newList: (id)sender;

/* Two-way sync with the gist set up in Preferences: fetch and merge the
 * remote lists, then upload the result. */
- (void)syncNow: (id)sender;

/* Launch-time refresh: fetch and merge only, nothing is uploaded. */
- (void)fetchRemoteChanges;

@end
