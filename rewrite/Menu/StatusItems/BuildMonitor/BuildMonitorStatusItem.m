/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The builds of chosen GitHub repositories: one icon on the bar for all
 * of them (failed, running, passed, unknown), and a menu with each
 * repository's state that opens its Actions page.  The checks run curl on
 * a thread of their own, only while the item shows, as often as GitHub's
 * hourly limit allows (BuildMonitorRuns). */

#import <AppKit/AppKit.h>
#import "StatusBar.h"
#import "StatusItemRefresh.h"
#import "BuildMonitorRuns.h"

static NSString *const RepositoriesKey = @"BuildMonitor.repos";
static NSString *const TokenKey = @"BuildMonitor.token";

/* What a running GNUstep application answers over Distributed Objects
   (the Workspace's services manager). */
@protocol BuildMonitorURLOpening
- (BOOL)application:(NSApplication *)application openURL:(NSURL *)url;
@end

@interface BuildMonitorStatusItem : NSObject
/* The repositories watched and their states from the last check (the
   tests set them). */
@property (nonatomic, copy) NSArray *repositories;
@property (nonatomic, copy) NSDictionary *states;
@end

@implementation BuildMonitorStatusItem
{
    NSStatusItem *_item;
    BOOL _filling;
    StatusItemRefresh *_refresh;
    NSString *_token;
    BOOL _checking, _checkAgain;
    NSPanel *_panel;
    NSTextView *_repositoriesView;
    NSSecureTextField *_tokenField;
}

- (instancetype)init
{
    self = [super init];
    NSStatusBar *bar = [NSStatusBar systemStatusBar];
    if (self == nil || bar == nil) {
        return nil;
    }
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSArray *ours = @[ @"desktop", @"components", @"developer", @"workspace", @"eau-theme",
                       @"windowmanager", @"textedit", @"systempreferences", @"terminal", @"system" ];
    NSMutableArray *watched = [NSMutableArray array];
    for (NSString *name in ours) {
        [watched addObject:[@"gershwin-desktop/gershwin-" stringByAppendingString:name]];
    }
    [defaults registerDefaults:@{ RepositoriesKey: watched }];
    _repositories = [defaults arrayForKey:RepositoriesKey] ?: @[];
    _token = [defaults stringForKey:TokenKey];
    _states = @{};
    _item = [bar statusItemWithLength:NSVariableStatusItemLength];
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"BuildMonitor"];
    [menu setAutoenablesItems:NO];
    /* GNUstep declares every delegate method required; only
       menuNeedsUpdate: is used. */
    [menu setDelegate:(id<NSMenuDelegate>)self];
    [_item setMenu:menu];
    [self show];
    [self schedule];
    return self;
}

- (void)dealloc
{
    [_refresh stop];
}

/* Nothing to watch, nothing to check; saving a list starts it again
   (ARCHITECTURE "Timers": Build monitor check). */
- (void)schedule
{
    [_refresh stop];
    _refresh = nil;
    if ([_repositories count] > 0) {
        __weak BuildMonitorStatusItem *weakSelf = self;
        _refresh = [[StatusItemRefresh alloc]
            initWithItem:_item interval:BMPollInterval([_repositories count], [_token length] > 0)
                  action:^{ [weakSelf check:nil]; }];
    }
}

- (void)show
{
    NSImage *image = StatusItemImage([self class], BMIconName(_repositories, _states));
    if ([[_item button] image] != image) {
        [[_item button] setImage:image];
    }
}

#pragma mark - Checking

/* A check still running fetched the old list: it finishes and the next
   one starts with the current list, so two never interleave. */
- (void)check:(id)sender
{
    if (_checking) {
        _checkAgain = YES;
        return;
    }
    if ([_repositories count] == 0) {
        return;
    }
    _checking = YES;
    NSArray *repositories = [_repositories copy];
    NSString *token = [_token copy];
    /* Resolving a host blocks: never on the thread that draws the bar. */
    [NSThread detachNewThreadWithBlock:^{
        NSMutableDictionary *states = [NSMutableDictionary dictionary];
        BOOL limited = NO;
        for (NSString *repository in repositories) {
            @autoreleasepool {
                if ([[repository componentsSeparatedByString:@"/"] count] != 2) {
                    continue;
                }
                NSInteger code = 0;
                NSData *body = [BuildMonitorStatusItem fetch:[NSString stringWithFormat:
                    @"https://api.github.com/repos/%@/actions/runs?per_page=5", repository]
                                                       token:token status:&code];
                BOOL refused = NO;
                states[repository] = BMRepositoryStatus(body, code, &refused);
                limited = limited || refused;
            }
        }
        if (limited) {
            /* The icon already says so; a modal alert would hold up the
               bar until someone answered it, and a session without anyone
               never does. */
            NSLog(@"BuildMonitor: GitHub's rate limit is reached, checks wait until it resets");
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [self checked:states];
        });
    }];
}

- (void)checked:(NSDictionary *)states
{
    _checking = NO;
    if (_checkAgain) {
        _checkAgain = NO;
        [self check:nil];
        return;
    }
    _states = states;
    [self show];
}

/* curl, found once: the toolkit's TLS for NSURLConnection kept about
   19 MB of trust store in this resident process.  The token goes in on
   standard input, never in the process list. */
+ (NSData *)fetch:(NSString *)url token:(NSString *)token status:(NSInteger *)status
{
    static NSString *curl;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *path = [[NSProcessInfo processInfo] environment][@"PATH"] ?: @"";
        for (NSString *folder in [[path componentsSeparatedByString:@":"]
                                     arrayByAddingObjectsFromArray:@[ @"/usr/local/bin", @"/usr/bin", @"/bin" ]]) {
            NSString *candidate = [folder stringByAppendingPathComponent:@"curl"];
            if (curl == nil && [folder length] > 0
                && [[NSFileManager defaultManager] isExecutableFileAtPath:candidate]) {
                curl = candidate;
            }
        }
    });
    if (curl == nil) {
        return nil;
    }
    NSTask *task = [[NSTask alloc] init];
    NSPipe *output = [NSPipe pipe];
    NSPipe *input = [NSPipe pipe];
    [task setLaunchPath:curl];
    [task setArguments:@[ @"--silent", @"--max-time", @"30", @"--user-agent", @"BuildMonitorExtra/1.0",
                          @"--write-out", @"\n%{http_code}", @"--config", @"-", url ]];
    [task setStandardOutput:output];
    [task setStandardInput:input];
    [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    NSData *raw = nil;
    @try {
        [task launch];
        if ([token length] > 0) {
            [[input fileHandleForWriting] writeData:[[NSString stringWithFormat:
                @"header = \"Authorization: token %@\"\n", token] dataUsingEncoding:NSUTF8StringEncoding]];
        }
        [[input fileHandleForWriting] closeFile];
        raw = [[output fileHandleForReading] readDataToEndOfFile];
        [task waitUntilExit];
    } @catch (NSException *exception) {
        NSLog(@"BuildMonitor: curl did not run: %@", exception);
        return nil;
    }
    /* The body, then "\n<HTTP status>". */
    NSRange newline = [raw rangeOfData:[NSData dataWithBytes:"\n" length:1]
                               options:NSDataSearchBackwards range:NSMakeRange(0, [raw length])];
    if ([task terminationStatus] != 0 || newline.location == NSNotFound) {
        return nil;
    }
    NSData *code = [raw subdataWithRange:NSMakeRange(NSMaxRange(newline), [raw length] - NSMaxRange(newline))];
    *status = [[[NSString alloc] initWithData:code encoding:NSUTF8StringEncoding] integerValue];
    return [raw subdataWithRange:NSMakeRange(0, newline.location)];
}

#pragma mark - Menu

- (NSMenuItem *)addTo:(NSMenu *)menu title:(NSString *)title action:(SEL)action
{
    NSMenuItem *item = (NSMenuItem *)[menu addItemWithTitle:title action:action keyEquivalent:@""];
    [item setTarget:self];
    [item setEnabled:action != NULL];
    return item;
}

/* The toolkit asks again whenever an item of the menu changes, filling
   it included: one filling at a time. */
- (void)menuNeedsUpdate:(NSMenu *)menu
{
    if (!_filling) {
        _filling = YES;
        [self fillMenu:menu];
        _filling = NO;
    }
}

- (void)fillMenu:(NSMenu *)menu
{
    [menu removeAllItems];
    NSString *choose = NSLocalizedString(@"Choose Repositories...", @"Build monitor: open the settings panel");
    if ([_repositories count] == 0) {
        [self addTo:menu title:NSLocalizedString(@"No Repositories Watched", @"Build monitor: nothing configured")
             action:NULL];
        [menu addItem:[NSMenuItem separatorItem]];
        [self addTo:menu title:choose action:@selector(showPanel:)];
        return;
    }
    if ([[_states allValues] containsObject:@"error"]) {
        [self addTo:menu title:NSLocalizedString(@"Some Repositories Could Not Be Checked",
                                                 @"Build monitor: a request failed")
             action:NULL];
    }
    NSDictionary *marks = @{ @"failure": @"!", @"running": @"○", @"success": @"✓",
                             @"error": @"?" };
    for (NSString *repository in _repositories) {
        NSString *mark = marks[_states[repository] ?: @""] ?: @"-";
        [[self addTo:menu title:[NSString stringWithFormat:@"%@ %@", mark, repository]
              action:@selector(openActions:)] setRepresentedObject:repository];
    }
    [menu addItem:[NSMenuItem separatorItem]];
    [self addTo:menu title:NSLocalizedString(@"Refresh Now", @"Build monitor: check the builds now")
         action:@selector(check:)];
    [self addTo:menu title:choose action:@selector(showPanel:)];
}

/* Through the running Workspace, which knows the person's browser
   (NSWorkspace would start it with an argument browsers ignore); on a
   thread, as the Workspace may answer slowly or show an alert. */
- (void)openActions:(NSMenuItem *)sender
{
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://github.com/%@/actions",
                                                                 [sender representedObject]]];
    [NSThread detachNewThreadWithBlock:^{
        BOOL opened = NO;
        @try {
            id<BuildMonitorURLOpening> workspace = (id)[NSConnection
                rootProxyForConnectionWithRegisteredName:@"Workspace" host:@""];
            opened = [workspace application:nil openURL:url];
        } @catch (NSException *exception) {
            NSLog(@"BuildMonitor: the Workspace did not open %@: %@", url, exception);
        }
        if (!opened) {
            NSLog(@"BuildMonitor: could not open %@ through the Workspace", url);
            NSBeep();
        }
    }];
}

#pragma mark - Settings panel

- (NSTextField *)label:(NSString *)text frame:(NSRect)frame
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:frame];
    [label setStringValue:text];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    return label;
}

- (NSButton *)button:(NSString *)title frame:(NSRect)frame action:(SEL)action
{
    NSButton *button = [[NSButton alloc] initWithFrame:frame];
    [button setTitle:title];
    [button setBezelStyle:NSRoundedBezelStyle];
    [button setTarget:self];
    [button setAction:action];
    return button;
}

- (void)showPanel:(id)sender
{
    if (_panel == nil) {
        const CGFloat w = 380, h = 340, pad = 12, inner = w - 2 * pad;
        _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, w, h)
                                            styleMask:NSTitledWindowMask | NSClosableWindowMask
                                              backing:NSBackingStoreBuffered defer:NO];
        [_panel setTitle:NSLocalizedString(@"Build Monitor Repositories", @"Build monitor: settings panel title")];
        [_panel setBecomesKeyOnlyIfNeeded:NO];
        [_panel setReleasedWhenClosed:NO];
        NSView *content = [_panel contentView];
        [content addSubview:[self label:NSLocalizedString(@"Repositories to watch, one owner/name per line:",
                                                          @"Build monitor: settings panel")
                                  frame:NSMakeRect(pad, h - 24, inner, 18)]];
        NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(pad, 104, inner, h - 140)];
        [scroll setHasVerticalScroller:YES];
        [scroll setBorderType:NSBezelBorder];
        _repositoriesView = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, inner, h - 140)];
        [_repositoriesView setMinSize:NSMakeSize(0, h - 140)];
        [_repositoriesView setMaxSize:NSMakeSize(FLT_MAX, FLT_MAX)];
        [_repositoriesView setVerticallyResizable:YES];
        [_repositoriesView setAutoresizingMask:NSViewWidthSizable];
        [_repositoriesView setFont:[NSFont userFixedPitchFontOfSize:12]];
        [scroll setDocumentView:_repositoriesView];
        [content addSubview:scroll];
        [content addSubview:[self label:NSLocalizedString(@"Access Token (needed only for private repositories):",
                                                          @"Build monitor: settings panel")
                                  frame:NSMakeRect(pad, 80, inner, 18)]];
        _tokenField = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(pad, 52, inner, 22)];
        [content addSubview:_tokenField];
        [content addSubview:[self button:NSLocalizedString(@"Save", @"Build monitor: settings panel button")
                                   frame:NSMakeRect(w - 102, 15, 80, 24) action:@selector(save:)]];
        [content addSubview:[self button:NSLocalizedString(@"Cancel", nil)
                                   frame:NSMakeRect(w - 190, 15, 80, 24) action:@selector(cancel:)]];
        [_panel center];
    }
    [_repositoriesView setString:[_repositories componentsJoinedByString:@"\n"]];
    [_tokenField setStringValue:_token ?: @""];
    [_panel setInitialFirstResponder:_repositoriesView];
    [_panel makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
    /* The window manager may hand the focus back to the program that had
       it once the menu closed; asking again a moment later keeps the
       panel's text in front of the keyboard. */
    for (NSNumber *delay in @[ @0.05, @0.2 ]) {
        [self performSelector:@selector(focusPanel) withObject:nil afterDelay:[delay doubleValue]
                      inModes:@[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]];
    }
}

- (void)focusPanel
{
    [_panel makeKeyWindow];
    [_panel makeFirstResponder:_repositoriesView];
}

- (void)save:(id)sender
{
    _repositories = BMRepositoriesFromText([[_repositoriesView textStorage] string]);
    _token = [_tokenField stringValue];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:_repositories forKey:RepositoriesKey];
    if ([_token length] > 0) {
        [defaults setObject:_token forKey:TokenKey];
    } else {
        [defaults removeObjectForKey:TokenKey];
    }
    [_panel close];
    _states = @{};
    [self show];
    [self schedule];
}

- (void)cancel:(id)sender
{
    [_panel close];
}

@end
