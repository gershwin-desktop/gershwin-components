/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The window itself, with a made-up list; needs a display. */

#import <AppKit/AppKit.h>
#import "ObjectTesting.h"
#import "BTListController.h"
#import "BTTestStore.h"
#import "BWListEntry.h"

@interface BTListController (Tests)
- (NSWindow *)window;
- (NSTableView *)table;
- (NSTextField *)filterField;
- (NSString *)status;
- (NSString *)size;
- (NSString *)message;
- (NSButton *)retryButton;
- (NSButton *)installButton;
- (NSButton *)openButton;
@end

@implementation BTListController (Tests)
- (NSWindow *)window
{
    return _window;
}
- (NSTableView *)table
{
    return _table;
}
- (NSTextField *)filterField
{
    return _filterField;
}
- (NSString *)status
{
    return [_statusLabel stringValue];
}
- (NSString *)size
{
    return [_sizeLabel stringValue];
}
- (NSString *)message
{
    return [_messageTitle isHidden] ? nil : [_messageTitle stringValue];
}
- (NSButton *)retryButton
{
    return _retryButton;
}
- (NSButton *)installButton
{
    return _installButton;
}
- (NSButton *)openButton
{
    return _openButton;
}
@end

@interface Listener : NSObject <BTListControllerDelegate>
{
@public
    NSMutableString *_heard;
}
@end

@implementation Listener
- (id)init
{
    self = [super init];
    _heard = [[NSMutableString alloc] init];
    return self;
}
- (void)dealloc
{
    [_heard release];
    [super dealloc];
}
- (void)listController:(BTListController *)controller install:(BTCatalogEntry *)entry
{
    (void)controller;
    [_heard appendFormat:@"install %@;", [entry identifier]];
}
- (void)listControllerOpenFile:(BTListController *)controller
{
    (void)controller;
    [_heard appendString:@"open;"];
}
- (void)listControllerDidClose:(BTListController *)controller
{
    (void)controller;
    [_heard appendString:@"closed;"];
}
@end

static void Type(BTListController *controller, NSString *text)
{
    [[controller filterField] setStringValue:text];
    [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification
                                                        object:[controller filterField]];
}

static id<BWListEntry> Row(BTListController *controller, NSInteger row)
{
    return [controller tableView:[controller table] objectValueForTableColumn:nil row:row];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [[NSProcessInfo processInfo] globallyUniqueString]];
    [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *path = [folder stringByAppendingPathComponent:@"Descriptions.plist"];
    NSString *feed = [folder stringByAppendingPathComponent:@"feed.json"];
    [@"{\"items\": [{\"name\": \"Alpha_Native\", \"links\": [{\"type\": \"GitHub\", \"url\": \"maker/alpha\"}]}]}"
        writeToFile:feed atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    NSArray *programs = @[Entry(@"Maker.Alpha", @"Alpha", nil, @"first"), Entry(@"Maker.Beta", @"Beta", nil, @"second"),
        Entry(@"Maker.Gamma", @"Gamma", nil, @"alphabet")];

    START_SET("first launch")
        BTTestStore *store = [[[BTTestStore alloc] initWithDirectory:folder] autorelease];
        Listener *listener = [[[Listener alloc] init] autorelease];
        BTListController *controller = [[BTListController alloc] initWithStore:store descriptionsPath:path
            nativePath:feed hasAppGarden:YES sizeFinder:nil];
        [controller setDelegate:listener];
        [store setFails:YES];
        [[store gate] lock];
        [controller showWindow];
        PASS([[controller message] length] > 0 && [[controller retryButton] isHidden], "says that the list is fetched");
        PASS(![[controller installButton] isEnabled], "nothing can be installed yet");
        [[store gate] unlock];
        PASS(WaitUntil(^BOOL { return ![[controller retryButton] isHidden]; }), "a failure offers to try again");
        PASS([[controller message] length] > 0, "and says so in the window");
        PASS([[controller table] numberOfRows] == 0, "there is nothing in the list");

        [store setFails:NO];
        [store setNewerPrograms:programs];
        [[controller retryButton] performClick:nil];
        PASS(WaitUntil(^BOOL { return [[controller table] numberOfRows] == 3; }), "the next try brings the list");
        PASS([controller message] == nil && [[controller retryButton] isHidden], "the message is gone");
        PASS([[controller table] selectedRow] == -1 && ![[controller installButton] isEnabled],
             "without a filter no program is chosen, so Return installs none");
        PASS_EQUAL([Row(controller, 0) desc], @"Maker - first", "maker and tags are there at once");
        PASS(WaitUntil(^BOOL { return [[store asked] count] == 3; }), "visible rows get their descriptions");
        PASS(WaitUntil(^BOOL { return [[Row(controller, 2) desc] isEqual:@"What Gamma does."]; }), "which replace them");

        Type(controller, @"alpha");
        PASS([[controller table] numberOfRows] == 2 && [[controller table] selectedRow] == 0
             && [[controller installButton] isEnabled], "typing filters and selects the first match");
        PASS([[controller status] rangeOfString:@"Alpha Native"].location != NSNotFound, "it has a native version");
        [[controller table] selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
        PASS([[controller status] rangeOfString:@"Alpha Native"].location == NSNotFound, "the next one has none");
        [[controller installButton] performClick:nil];
        [[controller openButton] performClick:nil];
        Type(controller, @"nothing like it");
        PASS([[controller message] length] > 0 && ![[controller installButton] isEnabled], "no match is said");
        Type(controller, @"");
        PASS([controller message] == nil && [[controller table] numberOfRows] == 3, "an empty filter shows all");
        [[controller window] close];
        PASS_EQUAL(listener->_heard, @"install Maker.Gamma;open;closed;", "the delegate hears of each");
        [controller release];
    END_SET("first launch")

    START_SET("a list that is there")
        BTTestStore *store = [[[BTTestStore alloc] initWithDirectory:folder] autorelease];
        BTListController *controller = [[BTListController alloc] initWithStore:store descriptionsPath:path
            nativePath:feed hasAppGarden:NO sizeFinder:nil];
        [store setPrograms:programs];
        [[store gate] lock];
        [controller showWindow];
        PASS(WaitUntil(^BOOL { return [[controller table] numberOfRows] == 3; }), "is shown before the refresh ends");
        PASS([controller message] == nil, "without a message in its place");
        Type(controller, @"maker");
        [[controller table] selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
        PASS([[controller status] rangeOfString:@"Alpha Native"].location == NSNotFound,
             "a system without AppGarden does not name it");
        [store setNewerPrograms:[@[Entry(@"Maker.Aaron", @"Aaron", nil, nil)] arrayByAddingObjectsFromArray:programs]];
        [[store gate] unlock];
        PASS(WaitUntil(^BOOL { return [[controller table] numberOfRows] == 4; }), "a newer list takes its place");
        PASS([[controller table] selectedRow] == 2, "and the same program stays selected");
        [[controller window] close];
        [controller release];

        store = [[[BTTestStore alloc] initWithDirectory:folder] autorelease];
        controller = [[BTListController alloc] initWithStore:store descriptionsPath:path
            nativePath:feed hasAppGarden:NO sizeFinder:nil];
        [store setPrograms:programs];
        [store setFails:YES];
        [controller showWindow];
        PASS(WaitUntil(^BOOL { return ![[controller retryButton] isHidden]; }), "without a network it offers to try again");
        PASS([[controller table] numberOfRows] == 3 && [controller message] == nil, "and stays usable");
        NSSize least = [[controller window] contentMinSize];
        PASS(NSMaxX([[controller retryButton] frame]) - NSMinX([[controller openButton] frame])
             + [[[controller window] contentView] frame].size.width <= least.width, "the smallest window has room for all buttons");
        [[controller window] close];
        [controller release];
    END_SET("a list that is there")

    START_SET("download sizes")
        BTTestStore *store = [[[BTTestStore alloc] initWithDirectory:folder] autorelease];
        NSLock *server = [[[NSLock alloc] init] autorelease];
        __block int asked = 0;
        BTListController *controller = [[BTListController alloc] initWithStore:store descriptionsPath:path
            nativePath:feed hasAppGarden:NO sizeFinder:^BTDownloadSize *(BTCatalogEntry *entry) {
                asked++;
                [server lock];
                [server unlock];
                long long size = [[entry name] isEqual:@"Alpha"] ? 111000000 : 222000000;
                return [[[BTDownloadSize alloc] initWithProgram:size support:0 parts:0] autorelease];
            }];
        [store setPrograms:programs];
        [controller setFailedIdentifiers:@[[[programs objectAtIndex:0] identifier]]];
        [controller showWindow];
        PASS(WaitUntil(^BOOL { return [[controller table] numberOfRows] == 3
                                   && [[controller installButton] isEnabled] == NO; }), "a list");
        /* The rows are there before the refresh ends, which says so below them. */
        PASS(WaitUntil(^BOOL { return [[controller status] hasPrefix:@"These programs are not tested."]; }),
             "no program, no verdict");
        Type(controller, [[programs objectAtIndex:0] name]);
        PASS_EQUAL([controller status], @"This program did not work in our test.", "the program is one that failed");
        Type(controller, @"");
        PASS_EQUAL([controller size], @"", "no program, no size");
        [server lock];
        Type(controller, @"alpha");
        PASS(WaitUntil(^BOOL { return asked == 1; }), "the server of the chosen program is asked");
        PASS([[controller installButton] isEnabled] && [[controller size] length] == 0, "installing does not wait for it");
        Type(controller, @"beta");
        [server unlock];
        PASS(WaitUntil(^BOOL { return [[controller size] isEqual:@"Download: at least 222 MB"]; }),
             "an answer for another program is not shown for this one");
        Type(controller, @"alpha");
        PASS_EQUAL([controller size], @"Download: at least 111 MB", "but it was kept");
        [controller forgetSizes];
        PASS_EQUAL([controller size], @"", "after an installation it is out of date");
        PASS(WaitUntil(^BOOL { return [[controller size] length] > 0 && asked == 3; }), "and asked for again");
        [[controller window] close];
        [controller release];
    END_SET("download sizes")

    [fm removeItemAtPath:folder error:NULL];
    [pool release];
    return 0;
}
