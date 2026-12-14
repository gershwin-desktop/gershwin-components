/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TDPreferencesWindowController.h"
#import "TDPreferences.h"

/* Layout metrics of the theme (AppearanceMetrics.h) */
static const CGFloat TDPWidth = 460.0;
static const CGFloat TDPTop = 15.0;
static const CGFloat TDPSide = 24.0;
static const CGFloat TDPBottom = 20.0;
static const CGFloat TDPFieldH = 22.0;
static const CGFloat TDPButtonW = 100.0;
static const CGFloat TDPButtonH = 20.0;
static const CGFloat TDPSpace8 = 8.0;
static const CGFloat TDPSpace12 = 12.0;
static const CGFloat TDPSpace16 = 16.0;
static const CGFloat TDPSpace20 = 20.0;

static NSTextField *
TDPText (NSString *text, NSFont *font, CGFloat width)
{
  NSTextField *field = [[[NSTextField alloc] initWithFrame: NSZeroRect] autorelease];
  CGFloat inset = 2.0;
  NSRect fit;

  [field setStringValue: text];
  [field setFont: font];
  [field setEditable: NO];
  [field setSelectable: NO];
  [field setBordered: NO];
  [field setDrawsBackground: NO];
  [[field cell] setWraps: YES];
  /* GNUstep sizes a wrapping cell as one line, so measure the text at the
     width it wraps to */
  fit = [text boundingRectWithSize: NSMakeSize(width - 2 * inset, CGFLOAT_MAX)
                           options: NSStringDrawingUsesLineFragmentOrigin
                        attributes: [NSDictionary dictionaryWithObject: font
                                                                forKey: NSFontAttributeName]];
  [field setFrameSize: NSMakeSize(width, ceil(NSHeight(fit)) + 2 * inset)];
  return field;
}

static NSButton *
TDPButton (NSString *title, id target, SEL action, CGFloat x)
{
  NSButton *button = [[[NSButton alloc] initWithFrame:
    NSMakeRect(x, TDPBottom, TDPButtonW, TDPButtonH)] autorelease];

  [button setTitle: title];
  [button setBezelStyle: NSRoundedBezelStyle];
  [button setTarget: target];
  [button setAction: action];
  return button;
}

@implementation TDPreferencesWindowController

+ (instancetype)sharedController
{
  static TDPreferencesWindowController *instance = nil;

  if (instance == nil)
    {
      instance = [[self alloc] init];
    }
  return instance;
}

- (instancetype)init
{
  self = [super init];
  if (self)
    {
      [self buildWindow];
    }
  return self;
}

- (void)dealloc
{
  [_window release];
  [super dealloc];
}

/* An explanation on top, the two fields with right-aligned labels, a
   note on where the token is kept, then Cancel and the default Save in
   the lower right corner. */
- (void)buildWindow
{
  CGFloat textWidth = TDPWidth - 2 * TDPSide;
  NSFont *small = [NSFont systemFontOfSize: 11.0];
  NSTextField *intro = TDPText (
    NSLocalizedString(@"To keep your lists the same on several computers, Todo can save them "
    @"in a gist on GitHub. Enter the gist and an access token that may "
    @"change it.", nil), [NSFont systemFontOfSize: 13.0], textWidth);
  NSTextField *gistLabel = TDPText (NSLocalizedString(@"Gist ID:", nil), [NSFont systemFontOfSize: 13.0], 0);
  NSTextField *tokenLabel = TDPText (NSLocalizedString(@"Access Token:", nil), [NSFont systemFontOfSize: 13.0], 0);
  NSTextField *note;
  NSButton *saveButton, *cancelButton;
  NSView *content;
  CGFloat labelWidth, fieldX, height, y;

  [gistLabel sizeToFit];
  [tokenLabel sizeToFit];
  labelWidth = MAX (NSWidth ([gistLabel frame]), NSWidth ([tokenLabel frame]));
  fieldX = TDPSide + labelWidth + TDPSpace8;
  note = TDPText (NSLocalizedString(@"The gist ID is the last part of the gist's web address. "
                  @"The token is kept with your other Todo preferences.", nil),
                  small, TDPWidth - TDPSide - fieldX);
  [note setTextColor: [NSColor darkGrayColor]];

  height = TDPTop + NSHeight ([intro frame]) + TDPSpace16
    + TDPFieldH + TDPSpace12 + TDPFieldH + TDPSpace8 + NSHeight ([note frame])
    + TDPSpace20 + TDPButtonH + TDPBottom;
  _window = [[NSWindow alloc] initWithContentRect: NSMakeRect (0, 0, TDPWidth, height)
                                         styleMask: (NSTitledWindowMask | NSClosableWindowMask)
                                           backing: NSBackingStoreBuffered
                                             defer: NO];
  /* Owned by this shared controller and shown again on every
   * Preferences..., so closing it must only hide it. */
  [_window setReleasedWhenClosed: NO];
  [_window setTitle: NSLocalizedString(@"Todo Preferences", nil)];
  content = [_window contentView];

  y = height - TDPTop - NSHeight ([intro frame]);
  [intro setFrameOrigin: NSMakePoint (TDPSide, y)];
  [content addSubview: intro];

  y -= TDPSpace16 + TDPFieldH;
  _gistIdField = [[NSTextField alloc] initWithFrame:
    NSMakeRect (fieldX, y, TDPWidth - TDPSide - fieldX, TDPFieldH)];
  [content addSubview: _gistIdField];
  [_gistIdField release];
  [gistLabel setFrameOrigin: NSMakePoint (fieldX - TDPSpace8 - NSWidth ([gistLabel frame]),
    floor (y + (TDPFieldH - NSHeight ([gistLabel frame])) / 2))];
  [content addSubview: gistLabel];

  y -= TDPSpace12 + TDPFieldH;
  _tokenField = [[NSSecureTextField alloc] initWithFrame:
    NSMakeRect (fieldX, y, TDPWidth - TDPSide - fieldX, TDPFieldH)];
  [content addSubview: _tokenField];
  [_tokenField release];
  [tokenLabel setFrameOrigin: NSMakePoint (fieldX - TDPSpace8 - NSWidth ([tokenLabel frame]),
    floor (y + (TDPFieldH - NSHeight ([tokenLabel frame])) / 2))];
  [content addSubview: tokenLabel];

  y -= TDPSpace8 + NSHeight ([note frame]);
  [note setFrameOrigin: NSMakePoint (fieldX, y)];
  [content addSubview: note];

  saveButton = TDPButton (NSLocalizedString(@"Save", nil), self, @selector(save:),
                          TDPWidth - TDPSide - TDPButtonW);
  [saveButton setKeyEquivalent: @"\r"];
  [content addSubview: saveButton];
  cancelButton = TDPButton (NSLocalizedString(@"Cancel", nil), self, @selector(cancel:),
                            NSMinX ([saveButton frame]) - TDPSpace12 - TDPButtonW);
  [cancelButton setKeyEquivalent: @"\e"];
  [content addSubview: cancelButton];

  [_gistIdField setNextKeyView: _tokenField];
  [_tokenField setNextKeyView: _gistIdField];
  [_window setInitialFirstResponder: _gistIdField];
  [_window center];
}

/* Every opening starts from what is saved, so Cancel leaves no trace */
- (void)showWindow
{
  [_gistIdField setStringValue: ([TDPreferences gistId] != nil) ? [TDPreferences gistId] : @""];
  [_tokenField setStringValue: ([TDPreferences token] != nil) ? [TDPreferences token] : @""];
  [_window makeKeyAndOrderFront: nil];
  [_window makeFirstResponder: _gistIdField];
}

- (void)save: (id)sender
{
  [TDPreferences setGistId: [_gistIdField stringValue]];
  [TDPreferences setToken: [_tokenField stringValue]];
  [_window orderOut: nil];
}

- (void)cancel: (id)sender
{
  [_window orderOut: nil];
}

@end
