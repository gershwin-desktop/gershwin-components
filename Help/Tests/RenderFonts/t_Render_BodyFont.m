/* Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_Render_BodyFont - plain paragraph text renders without the bold
 * trait and bold runs keep it, even after a bold face of the user
 * font's family has been resolved at the body size first (as a titled
 * window's title bar does before any document is shown). */

#import <AppKit/AppKit.h>
#import "Testing.h"

#import "GSHelpNode.h"
#import "GSHelpDocument.h"
#import "GSHelpRenderer.h"
#import "GSTestPlainTheme.h"

static GSHelpText *Run(NSString *string, GSHelpTextStyle style)
{
  GSHelpText *run = [[GSHelpText new] autorelease];
  [run setString: string];
  [run setStyle: style];
  return run;
}

static NSFontTraitMask TraitsAt(NSAttributedString *s, NSString *text)
{
  NSRange r = [[s string] rangeOfString: text];
  NSFont *font = [s attribute: NSFontAttributeName atIndex: r.location
               effectiveRange: NULL];
  return [[NSFontManager sharedFontManager] traitsOfFont: font];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  GSHelpDocument *doc;
  GSHelpSection *root;
  GSHelpParagraph *para;
  NSAttributedString *out;

  GSTestUsePlainTheme();
  [NSApplication sharedApplication];
  /* Resolve the title bar font before anything asks for the user font,
   * the order a titled window imposes in the app. */
  [NSFont titleBarFontOfSize: 0];

  doc = [[GSHelpDocument new] autorelease];
  root = [[GSHelpSection new] autorelease];
  para = [[GSHelpParagraph new] autorelease];
  [para appendNode: Run(@"plain words ", GSHelpTextStylePlain)];
  [para appendNode: Run(@"strong words", GSHelpTextStyleBold)];
  [root appendNode: para];
  [doc setRootNode: root];

  out = [[[GSHelpRenderer new] autorelease] renderedStringForDocument: doc];

  PASS((TraitsAt(out, @"plain words") & NSBoldFontMask) == 0,
       "plain paragraph text is not bold");
  PASS((TraitsAt(out, @"strong words") & NSBoldFontMask) != 0,
       "bold run is bold");

  [pool release];
  return 0;
}
