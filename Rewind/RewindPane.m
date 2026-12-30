/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "RewindPane.h"
#import "AppearanceMetrics.h"
#import "PaneL10n.h"
#import "RewindSchedule.h"

static const CGFloat PaneWidth = 560;
static const CGFloat LabelWidth = 130;
static const CGFloat PopUpWidth = 180;
static const CGFloat TimeWidth = 60;
static const CGFloat RowHeight = 24;
/* The job runs every minute; its report is looked at while it shows. */
static const NSTimeInterval StatusInterval = 5;

@implementation RewindPane {
  RewindSchedule *_schedule;
  NSButton *_enabledBox;
  NSPopUpButton *_frequency;
  NSTextField *_time;
  NSPopUpButton *_keep;
  NSButton *_thinBox;
  NSButton *_beforeBox;
  NSButton *_lowBox;
  NSButton *_snapshotNow;
  NSTextField *_status;
  NSTimer *_statusTimer;
  /* What the job had reported when a snapshot was asked for; the answer
   * stays until the job reports something else. */
  NSString *_statusBefore;
}

+ (BOOL)isCompatible
{
  return [RewindSchedule isAvailableForHome:NSHomeDirectory() jobPath:RewindJobPath];
}

+ (NSString *)compatibilityReason
{
  return PPLocalizedString(@"Rewind needs a home folder on ZFS and the system's snapshot job.");
}

#pragma mark - The view

- (NSTextField *)addTextAt:(NSRect)frame
{
  NSTextField *text = [[NSTextField alloc] initWithFrame:frame];
  [text setBezeled:NO];
  [text setDrawsBackground:NO];
  [text setEditable:NO];
  [text setSelectable:NO];
  [text setFont:METRICS_FONT_SYSTEM_REGULAR_13];
  [_mainView addSubview:text];
  return text;
}

- (void)addLabel:(NSString *)title at:(CGFloat)y
{
  CGFloat height = ceil([METRICS_FONT_SYSTEM_REGULAR_13 defaultLineHeightForFont]);
  NSTextField *label = [self
      addTextAt:NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y + floor((RowHeight - height) / 2),
                           LabelWidth, height)];
  [label setAlignment:NSRightTextAlignment];
  [label setStringValue:title];
}

- (CGFloat)controlX
{
  return METRICS_CONTENT_SIDE_MARGIN + LabelWidth + METRICS_SPACE_8;
}

- (void)addControl:(NSControl *)control
{
  [control setFont:METRICS_FONT_SYSTEM_REGULAR_13];
  [control setTarget:self];
  [control setAction:@selector(changed:)];
  [_mainView addSubview:control];
}

- (NSPopUpButton *)addPopUp:(NSArray *)titles at:(CGFloat)y
{
  NSPopUpButton *popUp =
      [[NSPopUpButton alloc] initWithFrame:NSMakeRect([self controlX], y, PopUpWidth, RowHeight)
                                 pullsDown:NO];
  [popUp addItemsWithTitles:titles];
  [self addControl:popUp];
  return popUp;
}

- (NSButton *)addCheckBox:(NSString *)title at:(CGFloat)y
{
  CGFloat x = [self controlX];
  NSButton *box = [[NSButton alloc]
      initWithFrame:NSMakeRect(x, y, PaneWidth - METRICS_CONTENT_SIDE_MARGIN - x, RowHeight)];
  [box setButtonType:NSSwitchButton];
  [box setTitle:title];
  [self addControl:box];
  return box;
}

- (NSView *)loadMainView
{
  if (_mainView != nil) {
    return _mainView;
  }
  CGFloat row = RowHeight + METRICS_SPACE_8;
  CGFloat statusHeight = 2 * ceil([METRICS_FONT_SYSTEM_REGULAR_11 defaultLineHeightForFont]) + METRICS_SPACE_8;
  CGFloat height = 7 * row + 3 * METRICS_SPACE_8 + statusHeight + METRICS_SPACE_8 +
                   METRICS_BUTTON_HEIGHT + METRICS_CONTENT_BOTTOM_MARGIN;
  _mainView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, PaneWidth, height)];

  CGFloat y = height - RowHeight;
  _enabledBox = [self addCheckBox:PPLocalizedString(@"Take snapshots of my home folder") at:y];
  y -= row + METRICS_SPACE_8;
  [self addLabel:PPLocalizedString(@"Take one:") at:y];
  _frequency = [self addPopUp:@[
    PPLocalizedString(@"Every 15 Minutes"), PPLocalizedString(@"Every Hour"),
    PPLocalizedString(@"Every Day"), PPLocalizedString(@"Every Week")
  ]
                           at:y];
  y -= row;
  [self addLabel:PPLocalizedString(@"At:") at:y];
  _time = [[NSTextField alloc]
      initWithFrame:NSMakeRect([self controlX],
                               y + floor((RowHeight - METRICS_TEXT_INPUT_FIELD_HEIGHT) / 2),
                               TimeWidth, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
  [self addControl:_time];
  [[_time cell] setSendsActionOnEndEditing:YES];
  [_time setToolTip:PPLocalizedString(@"The time of day, as HH:MM")];
  y -= row;
  [self addLabel:PPLocalizedString(@"Keep them for:") at:y];
  _keep = [self addPopUp:@[
    PPLocalizedString(@"1 Week"), PPLocalizedString(@"2 Weeks"), PPLocalizedString(@"30 Days"),
    PPLocalizedString(@"90 Days")
  ]
                      at:y];
  y -= row + METRICS_SPACE_8;
  _thinBox =
      [self addCheckBox:PPLocalizedString(@"After two days, keep one snapshot a day") at:y];
  y -= row;
  _beforeBox =
      [self addCheckBox:PPLocalizedString(@"Take a snapshot before each system update") at:y];
  y -= row;
  _lowBox =
      [self addCheckBox:PPLocalizedString(@"Remove the oldest when the disk is almost full") at:y];

  _snapshotNow = [[NSButton alloc] init];
  [_snapshotNow setTitle:PPLocalizedString(@"Snapshot Now")];
  [_snapshotNow setBezelStyle:NSRoundedBezelStyle];
  [self addControl:_snapshotNow];
  [_snapshotNow setAction:@selector(snapshotNow:)];
  [_snapshotNow sizeToFit];
  CGFloat width = MAX(METRICS_BUTTON_MIN_WIDTH,
                      NSWidth([_snapshotNow frame]) + 2 * METRICS_BUTTON_TITLE_MIN_MARGIN);
  [_snapshotNow setFrame:NSMakeRect([self controlX], METRICS_CONTENT_BOTTOM_MARGIN, width,
                                    METRICS_BUTTON_HEIGHT)];
  _status = [self
      addTextAt:NSMakeRect([self controlX], NSMaxY([_snapshotNow frame]) + METRICS_SPACE_8,
                           PaneWidth - METRICS_CONTENT_SIDE_MARGIN - [self controlX],
                           statusHeight)];
  [_status setFont:METRICS_FONT_SYSTEM_REGULAR_11];
  [[_status cell] setWraps:YES];
  [self setInitialKeyView:_enabledBox];
  [self reread];
  return _mainView;
}

/* The view is made here, not in a nib. */
- (NSString *)mainNibName
{
  return nil;
}

#pragma mark - While the pane shows

- (void)didSelect
{
  [super didSelect];
  /* The file may have been written elsewhere meanwhile. */
  [self reread];
  _statusTimer = [NSTimer scheduledTimerWithTimeInterval:StatusInterval
                                                  target:self
                                                selector:@selector(showStatus)
                                                userInfo:nil
                                                 repeats:YES];
}

- (void)willUnselect
{
  /* A time still being typed is taken over. */
  [[_mainView window] makeFirstResponder:nil];
  [_statusTimer invalidate];
  _statusTimer = nil;
  _statusBefore = nil;
  [super willUnselect];
}

- (NSString *)homeFolder
{
  return NSHomeDirectory();
}

- (void)reread
{
  _schedule = [[RewindSchedule alloc] initWithHome:[self homeFolder]];
  [self showSchedule];
  [self showStatus];
}

- (void)showSchedule
{
  [_enabledBox setState:_schedule.enabled ? NSOnState : NSOffState];
  [_frequency selectItemAtIndex:(NSInteger)[[RewindSchedule frequencies]
                                    indexOfObject:_schedule.frequency]];
  [_time setStringValue:_schedule.time];
  [_keep selectItemAtIndex:(NSInteger)[[RewindSchedule keepChoices]
                               indexOfObject:@(_schedule.keepDays)]];
  [_thinBox setState:_schedule.thin ? NSOnState : NSOffState];
  [_beforeBox setState:_schedule.beforeUpdate ? NSOnState : NSOffState];
  [_lowBox setState:_schedule.removeWhenLow ? NSOnState : NSOffState];
  for (NSControl *control in
       @[ _frequency, _keep, _thinBox, _beforeBox, _lowBox, _snapshotNow ]) {
    [control setEnabled:_schedule.enabled];
  }
  [_time setEnabled:_schedule.enabled && _schedule.usesTime];
}

- (void)showStatus
{
  NSString *text = [RewindSchedule textForStatus:[_schedule status]];
  if (_statusBefore != nil && [text isEqualToString:_statusBefore]) {
    return;
  }
  _statusBefore = nil;
  [_status setStringValue:text];
}

#pragma mark - Changes

- (void)showFailure:(NSString *)reason
{
  NSAlert *alert = [[NSAlert alloc] init];
  [alert setMessageText:PPLocalizedString(@"The schedule could not be saved.")];
  [alert setInformativeText:reason ?: @""];
  [alert runModal];
}

- (void)changed:(id)sender
{
  NSString *time =
      [[_time stringValue] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
  if (![RewindSchedule isTime:time]) {
    /* Not a time: the one before stays. */
    NSBeep();
    [_time setStringValue:_schedule.time];
    if (sender == _time) {
      return;
    }
    time = _schedule.time;
  }
  if (sender == _time && [time isEqualToString:_schedule.time]) {
    return;
  }
  _schedule.enabled = [_enabledBox state] == NSOnState;
  _schedule.frequency =
      [[RewindSchedule frequencies] objectAtIndex:(NSUInteger)[_frequency indexOfSelectedItem]];
  _schedule.time = time;
  _schedule.keepDays = [[[RewindSchedule keepChoices]
      objectAtIndex:(NSUInteger)[_keep indexOfSelectedItem]] integerValue];
  _schedule.thin = [_thinBox state] == NSOnState;
  _schedule.beforeUpdate = [_beforeBox state] == NSOnState;
  _schedule.removeWhenLow = [_lowBox state] == NSOnState;
  NSString *error = nil;
  if ([_schedule writeWithError:&error]) {
    [self showSchedule];
  }
  else {
    /* The controls go back to what the file says. */
    [self reread];
    [self showFailure:error];
  }
}

- (void)snapshotNow:(id)sender
{
  NSString *error = nil;
  if (![_schedule requestSnapshotNowWithError:&error]) {
    [self showFailure:error];
    return;
  }
  _statusBefore = [RewindSchedule textForStatus:[_schedule status]];
  [_status setStringValue:PPLocalizedString(@"A snapshot will be taken within a minute.")];
}

@end
