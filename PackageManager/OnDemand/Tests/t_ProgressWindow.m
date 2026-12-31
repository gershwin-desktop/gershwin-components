/* t_ProgressWindow.m - while something is installed OnDemand shows the
   progress window of Build, with nothing of its own around it.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "Testing.h"
#import "OnDemandController.h"
#import "BWProgressPanel.h"

@interface OnDemandController (Tested)
- (void)installClicked:(id)sender;
- (void)showProgress:(id)sender;
- (BOOL)validateMenuItem:(NSMenuItem *)item;
@end

/* Installs nothing, and is asked before the application ends. */
@interface QuietController : OnDemandController
@property (nonatomic) NSUInteger installs;
@property (nonatomic) NSUInteger quits;
@end

@implementation QuietController
- (void)performInstallAndLaunch
{
    self.installs++;
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)application
{
    self.quits++;
    return NSTerminateCancel;
}
@end

static NSWindow *questionWindow(void)
{
    for (NSWindow *window in [NSApp windows]) {
        if ([[window title] isEqual:@"Sample"]) {
            return window;
        }
    }
    return nil;
}

static BWProgressPanel *progressPanel(void)
{
    for (NSWindow *window in [NSApp windows]) {
        if ([window isKindOfClass:[BWProgressPanel class]]) {
            return (BWProgressPanel *)window;
        }
    }
    return nil;
}

static NSString *samplePlist(void)
{
    NSString *folder = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
    NSString *path = [folder stringByAppendingPathComponent:@"Sample.plist"];
    /* The same on every system, since nothing is ever installed. */
    NSDictionary *plist = @{ @"packages" : @[ @"sample" ] };

    [[NSFileManager defaultManager] createDirectoryAtPath:folder
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    [plist writeToFile:path atomically:YES];
    return path;
}

int main(void)
{
    @autoreleasepool {
        START_SET("The progress window of OnDemand")
        [NSApplication sharedApplication];
        QuietController *controller = [[QuietController alloc] init];
        [NSApp setDelegate:controller];
        NSMenuItem *progressItem = [[NSMenuItem alloc] initWithTitle:@"Progress"
                                                              action:@selector(showProgress:)
                                                       keyEquivalent:@""];

        PASS([controller setupFromCustomPlistPath:samplePlist()], "the sample can be read");
        [controller showWindow];
        PASS([questionWindow() isVisible] && progressPanel() == nil, "first there is only the question");
        PASS(![controller validateMenuItem:progressItem], "and no progress to show");

        [controller installClicked:nil];
        BWProgressPanel *panel = progressPanel();
        BWProgressRow *row = [panel row];
        PASS([controller installs] == 1, "the answer starts the install");
        PASS([panel isVisible] && ![questionWindow() isVisible], "Build's window takes the place of the question");
        PASS(NSEqualSizes([[panel contentView] frame].size, [BWProgressRow preferredSize]) &&
                 [[[panel contentView] subviews] count] == 1,
             "it holds the row and nothing else");
        PASS_EQUAL([row title], @"Downloading Sample", "the row says what is downloaded");
        PASS([[row status] length] > 0 && [row maxValue] == 1.0 && ![row isIndeterminate], "the bar starts empty");

        [panel performClose:nil];
        PASS(![panel isVisible] && [controller quits] == 0 &&
                 ![controller applicationShouldTerminateAfterLastWindowClosed:NSApp],
             "closing only puts the window away");
        PASS([controller validateMenuItem:progressItem], "the menu can bring it back");
        [controller showProgress:nil];
        PASS([panel isVisible], "and does");

        [[row stopButton] performClick:nil];
        PASS([controller quits] == 1, "the Stop button ends OnDemand");
        END_SET("The progress window of OnDemand")
    }
    return 0;
}
