/* t_PathBar.m - the path above the list is a standard path control: it
 * shows the folders from the scanned one down to the one shown, and a click
 * on one of them shows that folder.  Needs a display.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "GSTestPlainTheme.h"
#import "STWindowController.h"
#include "../Unit/STTestTree.h"

static NSString * const kTitle = @"The scanned folder";

@interface STWindowController (PathBarTest)
- (void)goToNames:(NSArray *)names;
@end

@interface NSPathCell (PathBarTest)
- (void)_setClickedPathComponentCell:(NSPathComponentCell *)cell;
@end

static NSPathControl *pathControlIn(NSView *view)
{
    if ([view isKindOfClass:[NSPathControl class]]) {
        return (NSPathControl *)view;
    }
    for (NSView *sub in [view subviews]) {
        NSPathControl *found = pathControlIn(sub);
        if (found != nil) {
            return found;
        }
    }
    return nil;
}

/* The names the path shows, outermost first. */
static NSArray *namesIn(NSPathControl *control)
{
    NSMutableArray *names = [NSMutableArray array];
    for (NSPathComponentCell *cell in [control pathComponentCells]) {
        NSString *title = [cell stringValue];
        [names addObject:[title length] > 0 ? title : [[[cell URL] path] lastPathComponent]];
    }
    return names;
}

/* What the control does once it knows the component.  Which component a
 * point belongs to is the control's and the theme's business, and is tested
 * there. */
static void clickComponent(NSPathControl *control, NSUInteger index)
{
    NSPathComponentCell *cell = index == NSNotFound ? nil : [[control pathComponentCells] objectAtIndex:index];
    [[control cell] _setClickedPathComponentCell:cell];
    [control sendAction:[control action] to:[control target]];
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    char *root = st_make_scratch("storage-path");
    NSString *path = [NSString stringWithUTF8String:root];
    NSArray *below = [NSArray arrayWithObjects:@"Outer folder", @"inner", @"innermost", nil];
    NSArray *all = [[NSArray arrayWithObject:kTitle] arrayByAddingObjectsFromArray:below];
    NSString *deepest = [path stringByAppendingPathComponent:[below componentsJoinedByString:@"/"]];

    GSTestUsePlainTheme();
    [NSApplication sharedApplication];
    [[NSFileManager defaultManager] createDirectoryAtPath:deepest
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];

    START_SET("clicking the path")
    STWindowController *controller = [[STWindowController alloc] init];
    [controller showWindow];
    [controller scanPath:path title:kTitle];
    NSPathControl *control = pathControlIn([[controller window] contentView]);
    PASS(control != nil, "the path above the list is a path control");

    int tries;
    for (tries = 0; tries < 100 && ![namesIn(control) isEqual:all]; tries++) {
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
        [controller goToNames:below];
        if (control == nil) {
            break;
        }
    }
    PASS_EQUAL(namesIn(control), all, "it shows the scanned folder first and the shown one last");

    NSArray *cells = [control pathComponentCells];
    BOOL icons = [cells count] > 0;
    for (NSPathComponentCell *cell in cells) {
        icons = icons && [cell image] != nil;
    }
    PASS(icons, "every folder has its icon");
    PASS_EQUAL([[[cells lastObject] URL] path], deepest, "a component knows its folder");

    if ([cells count] == [all count]) {
        clickComponent(control, NSNotFound);
        PASS_EQUAL(namesIn(control), all, "a click beside the path changes nothing");
        clickComponent(control, 1);
        PASS_EQUAL(namesIn(control), [all subarrayWithRange:NSMakeRange(0, 2)],
                   "a click on a folder shows that folder");
        clickComponent(control, 0);
        PASS_EQUAL(namesIn(control), [all subarrayWithRange:NSMakeRange(0, 1)],
                   "a click on the first goes back to the scanned folder");
    }
    PASS([control acceptsFirstMouse:nil], "a click counts while another window is in front");
    PASS(control != nil && ![control acceptsFirstResponder], "a click leaves the keyboard with the list");
    [controller showDisks:nil];
    [controller release];
    END_SET("clicking the path")

    st_remove_scratch(root);
    free(root);
    [arp release];
    return 0;
}
