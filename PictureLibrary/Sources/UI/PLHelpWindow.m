/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLHelpWindow.h"
#import "AppearanceMetrics.h"

@implementation PLHelpWindow {
    NSWindow *_window;
}

/// The help text with its headings set apart.
static NSAttributedString *helpText(void)
{
    NSString *path = [[NSBundle mainBundle] pathForResource:@"PictureLibraryHelp" ofType:@"txt"];
    NSString *text = path ? [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL] : nil;
    if (text == nil) {
        text = @"# PictureLibrary\nThe help text is missing from this installation.";
    }
    NSMutableParagraphStyle *body = [[NSMutableParagraphStyle alloc] init];
    [body setParagraphSpacing:6];
    NSMutableParagraphStyle *heading = [[NSMutableParagraphStyle alloc] init];
    [heading setParagraphSpacingBefore:10];
    [heading setParagraphSpacing:4];
    NSDictionary *bodyAttrs = @{NSFontAttributeName: METRICS_FONT_SYSTEM_REGULAR_13,
                                NSParagraphStyleAttributeName: body};
    NSDictionary *headingAttrs = @{NSFontAttributeName: [NSFont boldSystemFontOfSize:15],
                                   NSParagraphStyleAttributeName: heading};
    NSMutableAttributedString *out = [[NSMutableAttributedString alloc] init];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        if ([line hasPrefix:@"# "]) {
            NSString *title = [[line substringFromIndex:2] stringByAppendingString:@"\n"];
            [out appendAttributedString:[[NSAttributedString alloc] initWithString:title attributes:headingAttrs]];
        } else if ([line length] > 0) {
            NSString *para = [line stringByAppendingString:@"\n"];
            [out appendAttributedString:[[NSAttributedString alloc] initWithString:para attributes:bodyAttrs]];
        }
    }
    return out;
}

- (void)build
{
    NSRect frame = NSMakeRect(0, 0, 520, 560);
    _window = [[NSWindow alloc] initWithContentRect:frame
                                          styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                    | NSMiniaturizableWindowMask | NSResizableWindowMask
                                            backing:NSBackingStoreBuffered defer:NO];
    [_window setTitle:NSLocalizedString(@"PictureLibrary Help", nil)];
    [_window setReleasedWhenClosed:NO];
    [_window setMinSize:NSMakeSize(320, 240)];
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:[[_window contentView] bounds]];
    [scroll setHasVerticalScroller:YES];
    [scroll setBorderType:NSNoBorder];
    [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    NSSize inner = [scroll contentSize];
    NSTextView *text = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, inner.width, inner.height)];
    [text setEditable:NO];
    [text setSelectable:YES];
    [text setTextContainerInset:NSMakeSize(METRICS_SPACE_16, METRICS_SPACE_12)];
    [text setVerticallyResizable:YES];
    [text setHorizontallyResizable:NO];
    [text setAutoresizingMask:NSViewWidthSizable];
    [[text textContainer] setWidthTracksTextView:YES];
    [[text textStorage] setAttributedString:helpText()];
    [scroll setDocumentView:text];
    [[_window contentView] addSubview:scroll];
    [_window center];
    [_window setFrameAutosaveName:@"PictureLibraryHelp"];
}

- (void)show
{
    if (_window == nil) {
        [self build];
    }
    [_window makeKeyAndOrderFront:nil];
}

@end
