/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PVExport.h"
#import "PVImage.h"
#import "PVStyle.h"
#import "PVViews.h"

/* The words the quality slider shows, widest first or not. */
#define PVQualityWords @[@"Low", @"Medium", @"High", @"Best"]

@implementation PVExport

- (void) dealloc
{
  [NSObject cancelPreviousPerformRequestsWithTarget: self];
}

- (PVFormat) format
{
  return (PVFormat) [[formatPopup selectedItem] tag];
}

- (BOOL) copiesPDF
{
  return [self format] == PVFormatPDF && pdfPath != nil;
}

- (int) reduction
{
  return [sizePopup indexOfSelectedItem] == 1 ? 2 : 1;
}

- (NSString *) qualityWord
{
  float q = [qualitySlider floatValue];

  if (q < 0.35)
    return @"Low";
  if (q < 0.65)
    return @"Medium";
  if (q < 0.9)
    return @"High";
  return @"Best";
}

/* The bytes that would be saved. */
- (NSData *) data
{
  NSBitmapImageRep *rep = bitmap;

  if ([self copiesPDF])
    return pdfData != nil ? pdfData : [NSData dataWithContentsOfFile: pdfPath];
  if ([self reduction] > 1)
    rep = [PVImage bitmap: rep reducedBy: [self reduction]];
  return [PVImage dataForBitmap: rep format: [self format]
                        quality: [qualitySlider floatValue]];
}

- (void) updateEstimate
{
  NSData *d = [self data];
  long long n = [d length];

  if (d == nil)
    [estimate setStringValue: @"This can't be saved in that format."];
  else if ([self copiesPDF])
    [estimate setStringValue: [PVStyle sizeString: n]];
  else
    {
      NSString *s = n < 1000 * 1000
        ? [NSString stringWithFormat: @"About %@", [PVStyle sizeString: n]]
        : [NSString stringWithFormat: @"About %.1f MB", n / 1e6];

      /* A PDF's page as a picture: say which. */
      if (pdfPath != nil && pageLabel != nil)
        s = [NSString stringWithFormat: @"%@, %@ only", s,
                      [pageLabel lowercaseString]];
      [estimate setStringValue: s];
    }
}

- (void) changed: (id)sender
{
  BOOL jpeg = [self format] == PVFormatJPEG;
  NSString *name = [[nameField stringValue] stringByDeletingPathExtension];

  [qualitySlider setEnabled: jpeg];
  [qualityLabel setStringValue: jpeg ? [self qualityWord] : @""];
  [qualityLabel setTextColor: [PVStyle dim]];
  [sizePopup setEnabled: ![self copiesPDF]];
  if ([name length] > 0)
    {
      NSString *dir = [folders objectAtIndex:
                                 MIN ((NSUInteger) MAX (0, [wherePopup indexOfSelectedItem]),
                                      [folders count] - 1)];
      NSString *ext = [PVImage extensionForFormat: [self format]];

      /* Never the file itself: a copy beside it. */
      if ([[[dir stringByAppendingPathComponent:
                   [name stringByAppendingPathExtension: ext]]
             stringByStandardizingPath]
            isEqual: [sourcePath stringByStandardizingPath]])
        name = [name stringByAppendingString: @" copy"];
      [nameField setStringValue: [name stringByAppendingPathExtension: ext]];
    }
  [estimate setStringValue: @"Working out the size…"];
  [NSObject cancelPreviousPerformRequestsWithTarget: self
                                           selector: @selector(updateEstimate)
                                             object: nil];
  [self performSelector: @selector(updateEstimate) withObject: nil
             afterDelay: 0.15
                inModes: [NSArray arrayWithObjects: NSDefaultRunLoopMode,
                                  NSModalPanelRunLoopMode, nil]];
}

- (void) whereChanged: (id)sender
{
  NSInteger i = [wherePopup indexOfSelectedItem];

  /* The last item is Other… */
  if (i == [wherePopup numberOfItems] - 1)
    {
      NSOpenPanel *open = [NSOpenPanel openPanel];

      [open setCanChooseDirectories: YES];
      [open setCanChooseFiles: NO];
      [open setTitle: @"Where"];
      if ([open runModalForDirectory: [folders objectAtIndex: 0] file: nil
                               types: nil] == NSOKButton)
        {
          NSString *dir = [open filename];

          [folders insertObject: dir atIndex: 0];
          [wherePopup insertItemWithTitle: [dir lastPathComponent]
                                  atIndex: 0];
        }
      [wherePopup selectItemAtIndex: 0];
    }
}

- (void) cancel: (id)sender
{
  [NSApp stopModalWithCode: NSCancelButton];
}

- (void) export: (id)sender
{
  [NSApp stopModalWithCode: NSOKButton];
}

- (NSPopUpButton *) popup: (NSRect)frame
{
  NSPopUpButton *p = [[NSPopUpButton alloc]
                       initWithFrame: frame pullsDown: NO];

  [p setTarget: self];
  [p setAction: @selector(changed:)];
  return p;
}

/* A row's title, right-aligned in the label column and in the middle of
   the control's height, 8 from the control. */
- (NSTextField *) addRow: (NSString *)title y: (CGFloat)y
                  height: (CGFloat)h width: (CGFloat)labelWidth
                      to: (NSView *)content
{
  NSFont *font = METRICS_FONT_SYSTEM_REGULAR_13;
  CGFloat lineHeight = [PVStyle lineHeight: font];
  NSTextField *t = [PVStyle label: title font: font color: [PVStyle dim]
                        alignment: NSRightTextAlignment];

  [t setFrame: NSMakeRect (METRICS_CONTENT_SIDE_MARGIN,
                           y + floor ((h - lineHeight) / 2),
                           labelWidth, lineHeight)];
  [content addSubview: t];
  return t;
}

- (void) buildWithName: (NSString *)name folder: (NSString *)folder
{
  NSView *content;
  NSFileManager *fm = [NSFileManager defaultManager];
  NSArray *places = [NSArray arrayWithObjects: folder,
                             [NSHomeDirectory () stringByAppendingPathComponent: @"Desktop"],
                             [NSHomeDirectory () stringByAppendingPathComponent: @"Documents"],
                             [NSHomeDirectory () stringByAppendingPathComponent: @"Pictures"],
                             nil];
  NSFont *font = METRICS_FONT_SYSTEM_REGULAR_13;
  NSFont *small = METRICS_FONT_SYSTEM_REGULAR_11;
  CGFloat lineHeight = [PVStyle lineHeight: font];
  CGFloat labelWidth = [PVStyle widthOfWidest: @[@"Save as", @"Where",
                                                 @"Format", @"Quality",
                                                 @"Size"]
                                         font: font];
  CGFloat qualityWidth = [PVStyle widthOfWidest: PVQualityWords font: font];
  /* As wide as an alert; the controls fill what the labels leave. */
  CGFloat width = METRICS_ALERT_MIN_WIDTH;
  CGFloat x = METRICS_CONTENT_SIDE_MARGIN + labelWidth + METRICS_SPACE_8;
  CGFloat w = width - x - METRICS_CONTENT_SIDE_MARGIN, y;
  NSButton *exportButton = [PVStyle pushButton: @"Export" target: self
                                        action: @selector(export:)
                                           key: @"\r"];
  NSButton *cancelButton = [PVStyle pushButton: @"Cancel" target: self
                                        action: @selector(cancel:)
                                           key: @"\e"];
  /* Five rows 16 apart, the estimate 8 under the last, then the buttons
     20 under it, as a separate group. */
  CGFloat height = METRICS_CONTENT_TOP_MARGIN
    + METRICS_TEXT_INPUT_FIELD_HEIGHT + 3 * METRICS_POPUP_BUTTON_HEIGHT
    + METRICS_SLIDER_HEIGHT + 4 * METRICS_SPACE_16
    + METRICS_SPACE_8 + [PVStyle lineHeight: small]
    + METRICS_SPACE_20 + METRICS_BUTTON_HEIGHT
    + METRICS_CONTENT_BOTTOM_MARGIN;
  PVFormat start;
  NSUInteger i;
  int halfW = MAX (1, (int) [bitmap pixelsWide] / 2);
  int halfH = MAX (1, (int) [bitmap pixelsHigh] / 2);
  BOOL isDir;

  panel = [[NSPanel alloc]
            initWithContentRect: NSMakeRect (0, 0, width, height)
                      styleMask: NSTitledWindowMask
                        backing: NSBackingStoreBuffered
                          defer: NO];
  [panel setTitle: @"Export"];
  content = [panel contentView];

  y = height - METRICS_CONTENT_TOP_MARGIN - METRICS_TEXT_INPUT_FIELD_HEIGHT;
  [self addRow: @"Save as" y: y height: METRICS_TEXT_INPUT_FIELD_HEIGHT
         width: labelWidth to: content];
  nameField = [[NSTextField alloc]
                initWithFrame: NSMakeRect (x, y, w,
                                           METRICS_TEXT_INPUT_FIELD_HEIGHT)];
  [nameField setFont: font];
  [content addSubview: nameField];

  y -= METRICS_SPACE_16 + METRICS_POPUP_BUTTON_HEIGHT;
  [self addRow: @"Where" y: y height: METRICS_POPUP_BUTTON_HEIGHT
         width: labelWidth to: content];
  wherePopup = [self popup: NSMakeRect (x, y, w,
                                        METRICS_POPUP_BUTTON_HEIGHT)];
  [wherePopup setAction: @selector(whereChanged:)];
  folders = [[NSMutableArray alloc] init];
  for (i = 0; i < [places count]; i++)
    {
      NSString *p = [[places objectAtIndex: i] stringByStandardizingPath];

      if ([folders containsObject: p]
          || ![fm fileExistsAtPath: p isDirectory: &isDir] || !isDir)
        continue;
      [folders addObject: p];
      [wherePopup addItemWithTitle: [p lastPathComponent]];
    }
  [wherePopup addItemWithTitle: @"Other…"];
  [content addSubview: wherePopup];

  y -= METRICS_SPACE_16 + METRICS_POPUP_BUTTON_HEIGHT;
  [self addRow: @"Format" y: y height: METRICS_POPUP_BUTTON_HEIGHT
         width: labelWidth to: content];
  formatPopup = [self popup: NSMakeRect (x, y, w,
                                         METRICS_POPUP_BUTTON_HEIGHT)];
  [formatPopup addItemWithTitle: @"PNG"];
  [[formatPopup lastItem] setTag: PVFormatPNG];
  [formatPopup addItemWithTitle: @"JPEG"];
  [[formatPopup lastItem] setTag: PVFormatJPEG];
  [formatPopup addItemWithTitle: @"TIFF"];
  [[formatPopup lastItem] setTag: PVFormatTIFF];
  [formatPopup addItemWithTitle: @"PDF"];
  [[formatPopup lastItem] setTag: PVFormatPDF];
  [content addSubview: formatPopup];

  /* The slider, and its word 8 to its right. */
  y -= METRICS_SPACE_16 + METRICS_SLIDER_HEIGHT;
  qualityTitle = [self addRow: @"Quality" y: y
                       height: METRICS_SLIDER_HEIGHT
                        width: labelWidth to: content];
  qualitySlider = [[NSSlider alloc]
                    initWithFrame: NSMakeRect (x, y, w - METRICS_SPACE_8
                                               - qualityWidth,
                                               METRICS_SLIDER_HEIGHT)];
  [qualitySlider setMinValue: 0.1];
  [qualitySlider setMaxValue: 1.0];
  [qualitySlider setFloatValue: 0.8];
  [qualitySlider setContinuous: YES];
  [qualitySlider setTarget: self];
  [qualitySlider setAction: @selector(changed:)];
  [content addSubview: qualitySlider];
  qualityLabel = [PVStyle label: @"" font: font color: [PVStyle dim]
                      alignment: NSLeftTextAlignment];
  [qualityLabel setFrame:
                  NSMakeRect (x + w - qualityWidth,
                              y + floor ((METRICS_SLIDER_HEIGHT
                                          - lineHeight) / 2),
                              qualityWidth, lineHeight)];
  [content addSubview: qualityLabel];

  y -= METRICS_SPACE_16 + METRICS_POPUP_BUTTON_HEIGHT;
  [self addRow: @"Size" y: y height: METRICS_POPUP_BUTTON_HEIGHT
         width: labelWidth to: content];
  sizePopup = [self popup: NSMakeRect (x, y, w,
                                       METRICS_POPUP_BUTTON_HEIGHT)];
  [sizePopup addItemWithTitle:
               [NSString stringWithFormat: @"Full size: %ld × %ld",
                         (long) [bitmap pixelsWide],
                         (long) [bitmap pixelsHigh]]];
  [sizePopup addItemWithTitle:
               [NSString stringWithFormat: @"Half size: %d × %d",
                         halfW, halfH]];
  [content addSubview: sizePopup];

  y -= METRICS_SPACE_8 + [PVStyle lineHeight: small];
  estimate = [PVStyle label: @"" font: small color: [PVStyle dim]
                  alignment: NSLeftTextAlignment];
  [estimate setFrame: NSMakeRect (x, y, w, [PVStyle lineHeight: small])];
  [content addSubview: estimate];

  [PVStyle placeButtons: @[exportButton, cancelButton] inView: content];

  if (pageLabel != nil)
    name = [NSString stringWithFormat: @"%@ %@", name,
                     [pageLabel lowercaseString]];
  start = pdfPath != nil ? PVFormatPDF : sourceFormat;
  if (start != PVFormatJPEG && start != PVFormatTIFF && start != PVFormatPDF)
    start = PVFormatPNG;
  [formatPopup selectItemAtIndex: [formatPopup indexOfItemWithTag: start]];
  [nameField setStringValue:
               [name stringByAppendingPathExtension:
                       [PVImage extensionForFormat: start]]];
  [self changed: nil];
}

- (BOOL) save
{
  NSString *name = [[nameField stringValue] stringByTrimmingCharactersInSet:
                      [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  NSString *dir = [folders objectAtIndex:
                             MIN ((NSUInteger) [wherePopup indexOfSelectedItem],
                                  [folders count] - 1)];
  NSString *to;
  NSData *data;

  if ([name length] == 0 || [name rangeOfString: @"/"].location != NSNotFound)
    {
      NSRunAlertPanel (@"Give the copy a name.",
                       @"A name can't be empty or have a slash in it.",
                       @"OK", nil, nil);
      return NO;
    }
  to = [dir stringByAppendingPathComponent: name];
  if (pdfPath != nil && [[to stringByStandardizingPath]
                          isEqual: [pdfPath stringByStandardizingPath]])
    {
      NSRunAlertPanel (@"That's the PDF itself.",
                       @"Choose another name or place for the copy.",
                       @"OK", nil, nil);
      return NO;
    }
  if ([[NSFileManager defaultManager] fileExistsAtPath: to]
      && NSRunAlertPanel ([NSString stringWithFormat:
                                      @"“%@” already exists. Do you want to "
                                    @"replace it?", name],
                          @"The file in %@ will be replaced.", @"Replace",
                          @"Cancel", nil, [dir lastPathComponent])
           != NSAlertDefaultReturn)
    return NO;
  data = [self data];
  if (data == nil || ![data writeToFile: to atomically: YES])
    {
      NSRunAlertPanel (@"The copy couldn't be saved.",
                       @"%@ couldn't be written in %@.", @"OK", nil, nil,
                       name, [dir lastPathComponent]);
      return NO;
    }
  return YES;
}

+ (void) runForWindow: (NSWindow *)window
               bitmap: (NSBitmapImageRep *)rep
                 path: (NSString *)path
            pageLabel: (NSString *)label
{
  [self runForWindow: window bitmap: rep path: path pageLabel: label
             pdfData: nil];
}

+ (void) runForWindow: (NSWindow *)window
               bitmap: (NSBitmapImageRep *)rep
                 path: (NSString *)path
            pageLabel: (NSString *)label
              pdfData: (NSData *)data
{
  PVExport *e = [[PVExport alloc] init];
  NSRect f = [window frame];

  e->bitmap = rep;
  e->pdfData = data;
  if ([PVImage isPDFPath: path])
    e->pdfPath = [path copy];
  e->pageLabel = [label copy];
  e->sourceFormat = [PVImage formatForPath: path];
  e->sourcePath = [path copy];
  [e buildWithName: [[path lastPathComponent] stringByDeletingPathExtension]
            folder: [path stringByDeletingLastPathComponent]];
  /* Over the top of the window's pages, under its toolbar, as a sheet
     is: the content view starts below the toolbar. */
  [e->panel setFrameTopLeftPoint:
              NSMakePoint (NSMidX (f) - [e->panel frame].size.width / 2,
                           NSMinY (f)
                           + NSMaxY ([[window contentView] frame]))];
  [e->panel makeFirstResponder: e->nameField];
  for (;;)
    {
      if ([NSApp runModalForWindow: e->panel] != NSOKButton)
        break;
      if ([e save])
        break;
    }
  [e->panel orderOut: nil];
}

@end
