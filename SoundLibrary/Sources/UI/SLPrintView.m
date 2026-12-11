/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLPrintView.h"
#import "SLPrintout.h"

static const CGFloat kTitleHeight = 22;
static const CGFloat kTotalsHeight = 22;
static const CGFloat kHeaderHeight = 16;
static const CGFloat kRowHeight = 13;
// GNUstep's PDF output does not place the page inside the print info's
// margins consistently, so the view keeps its own
static const CGFloat kMargin = 36;

// Left and right edge of each column as a share of the page width, so
// that Letter and A4 both fit; the number and time are right-aligned
static const CGFloat kColumns[5][2] = {
    {0.00, 0.045}, {0.06, 0.48}, {0.48, 0.56}, {0.60, 0.79}, {0.81, 1.00}
};

@implementation SLPrintView {
    NSString *_title;
    NSString *_totals;
    NSArray *_rows;
    NSSize _page;     // the area inside the margins
    NSSize _paper;
    NSUInteger _firstPageRows;
    NSUInteger _rowsPerPage;
    NSUInteger _pages;
}

- (instancetype)initWithTitle:(NSString *)title tracks:(NSArray *)tracks
{
    self = [super initWithFrame:NSMakeRect(0, 0, 500, 700)];
    if (self) {
        _title = [title copy];
        _totals = SLPrintoutTotals(tracks);
        _rows = SLPrintoutRows(tracks);
        [self layoutForPaper:NSMakeSize(595, 842)];
    }
    return self;
}

- (BOOL)isFlipped
{
    return YES;
}

- (void)layoutForPaper:(NSSize)paper
{
    _paper = paper;
    _page = NSMakeSize(paper.width - 2 * kMargin, paper.height - 2 * kMargin);
    CGFloat below = _page.height - kHeaderHeight;
    _rowsPerPage = MAX((NSUInteger)1, (NSUInteger)floor(below / kRowHeight));
    _firstPageRows = MAX((NSUInteger)1, (NSUInteger)floor((below - kTitleHeight - kTotalsHeight) / kRowHeight));
    NSUInteger rest = [_rows count] > _firstPageRows ? [_rows count] - _firstPageRows : 0;
    _pages = 1 + (rest + _rowsPerPage - 1) / _rowsPerPage;
    [self setFrame:NSMakeRect(0, 0, paper.width, paper.height * _pages)];
}

- (BOOL)knowsPageRange:(NSRangePointer)range
{
    // The paper can change in the print panel, so measure it each time
    NSPrintInfo *info = [[NSPrintOperation currentOperation] printInfo];
    if (info != nil) {
        [self layoutForPaper:[info paperSize]];
    }
    *range = NSMakeRange(1, _pages);
    return YES;
}

- (NSRect)rectForPage:(NSInteger)page
{
    return NSMakeRect(0, _paper.height * (page - 1), _paper.width, _paper.height);
}

- (void)drawRow:(NSArray *)cells atY:(CGFloat)y attributes:(NSDictionary *)attributes
{
    NSMutableParagraphStyle *right = [[NSMutableParagraphStyle alloc] init];
    [right setAlignment:NSRightTextAlignment];
    NSMutableDictionary *rightAttributes = [attributes mutableCopy];
    rightAttributes[NSParagraphStyleAttributeName] = right;
    for (NSUInteger i = 0; i < [cells count] && i < 5; i++) {
        NSRect cell = NSMakeRect(kMargin + _page.width * kColumns[i][0], y,
                                 _page.width * (kColumns[i][1] - kColumns[i][0]), kRowHeight);
        BOOL alignRight = i == 0 || i == 2;
        [NSGraphicsContext saveGraphicsState];
        NSRectClip(cell);
        [cells[i] drawInRect:cell withAttributes:alignRight ? rightAttributes : attributes];
        [NSGraphicsContext restoreGraphicsState];
    }
}

- (void)drawRect:(NSRect)dirty
{
    NSDictionary *body = @{NSFontAttributeName: [NSFont systemFontOfSize:9],
                           NSForegroundColorAttributeName: [NSColor blackColor]};
    NSDictionary *head = @{NSFontAttributeName: [NSFont boldSystemFontOfSize:9],
                           NSForegroundColorAttributeName: [NSColor blackColor]};
    NSUInteger row = 0;
    for (NSUInteger page = 0; page < _pages; page++) {
        CGFloat top = _paper.height * page;
        NSUInteger count = page == 0 ? _firstPageRows : _rowsPerPage;
        if (!NSIntersectsRect(dirty, NSMakeRect(0, top, _paper.width, _paper.height))) {
            row += count;
            continue;
        }
        CGFloat y = top + kMargin;
        if (page == 0) {
            [_title drawAtPoint:NSMakePoint(kMargin, y)
                 withAttributes:@{NSFontAttributeName: [NSFont boldSystemFontOfSize:14],
                                  NSForegroundColorAttributeName: [NSColor blackColor]}];
            y += kTitleHeight;
            [_totals drawAtPoint:NSMakePoint(kMargin, y) withAttributes:body];
            y += kTotalsHeight;
        }
        [self drawRow:SLPrintoutColumnTitles() atY:y attributes:head];
        y += kHeaderHeight;
        for (NSUInteger i = 0; i < count && row < [_rows count]; i++, row++) {
            [self drawRow:_rows[row] atY:y attributes:body];
            y += kRowHeight;
        }
    }
}

@end
