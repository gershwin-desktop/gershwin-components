#import "BuildMonitorExtra.h"
#import "GSMenuExtraContext.h"

#define CONFIG_PREFIX @"BuildMonitor."

/* GitHub's hourly API limits; every poll costs one request per repository. */
static const double kRequestsPerHourWithoutToken = 60.0;
static const double kRequestsPerHourWithToken = 5000.0;
static const NSTimeInterval kMinimumPollInterval = 60.0;

static NSString *ConfigKey(NSString *key)
{
    return [CONFIG_PREFIX stringByAppendingString: key];
}

@interface BuildMonitorExtra () <NSWindowDelegate>
{
    GSMenuExtraContext *_context;

    NSArray *_repos;
    int _repoCount;
    NSString *_token;
    NSMutableDictionary *_lastFailures;

    NSMutableDictionary *_repoStatuses;
    BOOL _hasAnyFailure;
    BOOL _hasAnyRunning;
    BOOL _fetchError;
    BOOL _anyNewFailure;
    BOOL _rateLimited;

    NSPanel *_configPanel;
    NSTextView *_reposTextView;
    NSSecureTextField *_tokenField;

    NSTimer *_pollTimer;
    BOOL _polling;
    BOOL _pollAgain;
    BOOL _running;
}
@end

@implementation BuildMonitorExtra

- (void)dealloc
{
    [self menuExtraWillUnload];
#if !__has_feature(objc_arc)
    [super dealloc];
#endif
}

#pragma mark - Configuration

- (void)loadConfig
{
    NSUserDefaults *defs = [NSUserDefaults standardUserDefaults];
    _repos = [defs arrayForKey: ConfigKey(@"repos")] ?: @[];
    _repoCount = (int)[_repos count];
    _token = [defs stringForKey: ConfigKey(@"token")];
    NSDictionary *failures = [defs dictionaryForKey: ConfigKey(@"lastFailures")];
    _lastFailures = failures ? [failures mutableCopy] : [NSMutableDictionary dictionary];
}

- (void)saveConfig
{
    NSUserDefaults *defs = [NSUserDefaults standardUserDefaults];
    [defs setObject: _repos forKey: ConfigKey(@"repos")];
    if (_token) [defs setObject: _token forKey: ConfigKey(@"token")];
    else [defs removeObjectForKey: ConfigKey(@"token")];
    [defs setObject: _lastFailures forKey: ConfigKey(@"lastFailures")];
}

#pragma mark - GitHub API

- (void)pollGitHub
{
    @try {
        if (!_running) return;

        /* A poll still in flight fetched the old repository list; let it
           finish and start over with the current one instead of running two
           fetches whose results would interleave. */
        if (_polling) {
            _pollAgain = YES;
            return;
        }

        _hasAnyFailure = NO;
        _hasAnyRunning = NO;
        _fetchError = NO;
        _anyNewFailure = NO;
        _rateLimited = NO;

        if (_repoCount == 0) {
            [_context invalidatePresentation];
            return;
        }

        if (!_repoStatuses) _repoStatuses = [NSMutableDictionary dictionary];

        NSArray *repos = [_repos copy];
        NSString *token = [_token copy];
        _polling = YES;

        /* NSURLConnection resolves the host, including a slow reverse lookup
           of every address, synchronously in the calling thread. On the main
           thread that froze the whole menu bar for up to a minute per poll,
           so the fetch runs on its own thread and only the results come back
           to the main thread. */
        [NSThread detachNewThreadWithBlock: ^{
            NSDictionary *results = [BuildMonitorExtra fetchRunsForRepos: repos
                                                                   token: token];
            [self performSelectorOnMainThread: @selector(applyPollResults:)
                                   withObject: results
                                waitUntilDone: NO];
        }];
    } @catch (NSException *e) {
        NSLog(@"BuildMonitorExtra: exception in pollGitHub: %@", e);
        _polling = NO;
    }
}

/* Runs on the fetch thread, so it touches no instance state. A result
   without "data" means the request itself failed. */
+ (NSDictionary *)fetchRunsForRepos:(NSArray *)repos token:(NSString *)token
{
    NSMutableDictionary *results = [NSMutableDictionary dictionary];

    for (NSString *repoStr in repos) {
        @autoreleasepool {
            NSArray *parts = [repoStr componentsSeparatedByString: @"/"];
            if ([parts count] != 2) continue;

            NSString *urlStr = [NSString stringWithFormat: @"https://api.github.com/repos/%@/%@/actions/runs?per_page=5",
                                 parts[0], parts[1]];

            NSInteger statusCode = 0;
            NSData *data = [BuildMonitorExtra curlBodyForURL: urlStr
                                                       token: token
                                                  statusCode: &statusCode];

            NSMutableDictionary *result = [NSMutableDictionary dictionary];
            [result setObject: @(statusCode) forKey: @"statusCode"];
            if (data) [result setObject: data forKey: @"data"];
            [results setObject: result forKey: repoStr];
        }
    }
    return results;
}

/* Where curl is, looked up once: going through /usr/bin/env made every poll
   try each folder of the session's long PATH in turn. */
+ (NSString *)curlPath
{
    static NSString *path = nil;
    static dispatch_once_t once;
    /* Polls run on threads of their own. */
    dispatch_once(&once, ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *pathEnv = [[[NSProcessInfo processInfo] environment] objectForKey: @"PATH"];
        NSMutableArray *dirs = [NSMutableArray arrayWithArray:
            [pathEnv componentsSeparatedByString: @":"] ?: @[]];
        [dirs addObjectsFromArray: @[@"/usr/local/bin", @"/usr/bin", @"/bin"]];
        for (NSString *dir in dirs) {
            if ([dir length] == 0) {
                continue;
            }
            NSString *candidate = [dir stringByAppendingPathComponent: @"curl"];
            if ([fm isExecutableFileAtPath: candidate]) {
                path = [candidate copy];
                break;
            }
        }
    });
    return path;
}

/* Runs curl as a short-lived child instead of NSURLConnection: the TLS stack
   behind NSURLConnection loads the system trust store into about 19 MB of
   heap that this resident menu bar process would keep for the whole session.
   The token goes through stdin so it never shows up in the process list. */
+ (NSData *)curlBodyForURL:(NSString *)urlStr
                     token:(NSString *)token
                statusCode:(NSInteger *)statusCode
{
    *statusCode = 0;

    NSTask *task = [[NSTask alloc] init];
    NSPipe *out = [NSPipe pipe];
    NSPipe *in = [NSPipe pipe];
    NSString *curl = [self curlPath];
    if (curl == nil) {
        return nil;
    }
    [task setLaunchPath: curl];
    [task setArguments: @[@"--silent", @"--max-time", @"30",
                          @"--user-agent", @"BuildMonitorExtra/1.0",
                          @"--write-out", @"\n%{http_code}",
                          @"--config", @"-", urlStr]];
    [task setStandardOutput: out];
    [task setStandardInput: in];
    [task setStandardError: [NSFileHandle fileHandleWithNullDevice]];

    NSData *raw = nil;
    @try {
        [task launch];
        if ([token length] > 0) {
            NSString *cfg = [NSString stringWithFormat:
                @"header = \"Authorization: token %@\"\n", token];
            [[in fileHandleForWriting] writeData: [cfg dataUsingEncoding: NSUTF8StringEncoding]];
        }
        [[in fileHandleForWriting] closeFile];
        raw = [[out fileHandleForReading] readDataToEndOfFile];
        [task waitUntilExit];
    } @catch (NSException *e) {
        NSLog(@"BuildMonitorExtra: could not run curl: %@", e);
        raw = nil;
    }
    int rc = (raw != nil) ? [task terminationStatus] : -1;
    if (rc != 0) return nil;

    /* The body is followed by "\n<http code>". */
    NSRange nl = [raw rangeOfData: [NSData dataWithBytes: "\n" length: 1]
                          options: NSDataSearchBackwards
                            range: NSMakeRange(0, [raw length])];
    if (nl.location == NSNotFound) return nil;
    NSString *code = [[NSString alloc] initWithData:
        [raw subdataWithRange: NSMakeRange(NSMaxRange(nl), [raw length] - NSMaxRange(nl))]
                                           encoding: NSUTF8StringEncoding];
    *statusCode = [code integerValue];
    return [raw subdataWithRange: NSMakeRange(0, nl.location)];
}

- (void)applyPollResults:(NSDictionary *)results
{
    _polling = NO;
    if (!_running) return;

    if (_pollAgain) {
        _pollAgain = NO;
        [self pollGitHub];
        return;
    }

    for (NSString *repoStr in _repos) {
        NSDictionary *result = [results objectForKey: repoStr];
        if (!result) continue;  // not in owner/repo form, never fetched
        [self applyResponseData: [result objectForKey: @"data"]
                     statusCode: [[result objectForKey: @"statusCode"] integerValue]
                        forRepo: repoStr];
    }
    [self finishPoll];
}

- (void)applyResponseData:(NSData *)data
               statusCode:(NSInteger)statusCode
                  forRepo:(NSString *)repoStr
{
    if (data) {
        NSError *err = nil;
        NSDictionary *dict = [NSJSONSerialization JSONObjectWithData: data options: 0 error: &err];
        if (dict && [dict isKindOfClass: [NSDictionary class]]) {
            NSArray *runs = [dict objectForKey: @"workflow_runs"];
            if (runs) {
                BOOL repoHasRunning = NO;
                BOOL repoHasFailure = NO;
                BOOL repoHasSuccess = NO;
                NSMutableArray *currentFailureIDs = [NSMutableArray array];
                NSMutableSet *seenWorkflows = [NSMutableSet set];

                for (NSDictionary *run in runs) {
                    NSNumber *wfID = [run objectForKey: @"workflow_id"];
                    if (wfID) {
                        if ([seenWorkflows containsObject: wfID]) continue;
                        [seenWorkflows addObject: wfID];
                    }

                    NSString *status = [run objectForKey: @"status"];
                    NSString *conclusion = [run objectForKey: @"conclusion"];

                    if ([status isEqualToString: @"in_progress"] || [status isEqualToString: @"queued"]) {
                        repoHasRunning = YES;
                    } else if ([status isEqualToString: @"completed"]) {
                        if ([conclusion isEqualToString: @"failure"]) {
                            repoHasFailure = YES;
                            NSNumber *runID = [run objectForKey: @"id"];
                            [currentFailureIDs addObject: [runID stringValue]];
                        } else if ([conclusion isEqualToString: @"success"]) {
                            repoHasSuccess = YES;
                        }
                    }
                }

                if (repoHasRunning) _hasAnyRunning = YES;
                if (repoHasFailure) _hasAnyFailure = YES;

                NSString *status;
                if (repoHasFailure) status = @"failure";
                else if (repoHasRunning) status = @"running";
                else if (repoHasSuccess) status = @"success";
                else status = @"unknown";
                [_repoStatuses setObject: status forKey: repoStr];

                NSString *prevIDs = [_lastFailures objectForKey: repoStr] ?: @"";
                NSArray *prevIDList = [prevIDs length] > 0 ? [prevIDs componentsSeparatedByString: @";"] : @[];
                for (NSString *fid in currentFailureIDs) {
                    if (![prevIDList containsObject: fid]) {
                        _anyNewFailure = YES;
                        break;
                    }
                }

                NSString *joined = [currentFailureIDs componentsJoinedByString: @";"];
                if ([joined length] > 0) {
                    [_lastFailures setObject: joined forKey: repoStr];
                } else {
                    [_lastFailures removeObjectForKey: repoStr];
                }
                return;
            }

            if ((statusCode == 403 || statusCode == 429) &&
                [[dict objectForKey: @"message"] rangeOfString: @"rate limit"].location != NSNotFound) {
                _rateLimited = YES;
            }
        }
    }

    [_repoStatuses setObject: @"error" forKey: repoStr];
    _fetchError = YES;
}

- (void)finishPoll
{
    @try {
        if (!_running) return;
        /* A poll only changes the failures it remembers; written every
           time, they made the defaults be saved again after every poll. */
        NSUserDefaults *defs = [NSUserDefaults standardUserDefaults];
        if (![_lastFailures isEqualToDictionary:[defs dictionaryForKey: ConfigKey(@"lastFailures")] ?: @{}]) {
            [defs setObject: _lastFailures forKey: ConfigKey(@"lastFailures")];
        }
        [_context invalidatePresentation];

        if (_anyNewFailure) {
            [self showFailureAlert];
        }
        if (_rateLimited) {
            [self showRateLimitAlert];
        }
    } @catch (NSException *e) {
        NSLog(@"BuildMonitorExtra: exception in finishPoll: %@", e);
    }
}

- (void)showFailureAlert
{
    /* Commented out: no dialog on build failure.
    NSMutableArray *failedRepos = [NSMutableArray array];
    for (NSString *repoStr in _repos) {
        NSString *status = [_repoStatuses objectForKey: repoStr];
        if ([status isEqualToString: @"failure"]) {
            [failedRepos addObject: repoStr];
        }
    }
    if ([failedRepos count] == 0) return;

    NSString *msg;
    if ([failedRepos count] == 1) {
        msg = [NSString stringWithFormat: @"Repository %@ has failing builds.", failedRepos[0]];
    } else {
        msg = [NSString stringWithFormat: @"%ld repositories have failing builds:\n%@",
                (long)[failedRepos count], [failedRepos componentsJoinedByString: @"\n"]];
    }

    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText: @"Build Failed"];
    [alert setInformativeText: msg];
    [alert addButtonWithTitle: @"View on GitHub"];
    [alert addButtonWithTitle: @"Dismiss"];

    NSInteger result = [alert runModal];
    if (result == NSAlertFirstButtonReturn) {
        NSString *first = failedRepos[0];
        NSArray *parts = [first componentsSeparatedByString: @"/"];
        if ([parts count] == 2) {
            NSString *urlStr = [NSString stringWithFormat:
                @"https://github.com/%@/%@/actions", parts[0], parts[1]];
            [[NSWorkspace sharedWorkspace] openURL: [NSURL URLWithString: urlStr]];
        }
    }
    */
}

- (void)showRateLimitAlert
{
    /* The rate-limit state is already visible in the extra's status (its icon
     * and tooltip), so a blocking modal here would freeze Menu.app's main
     * thread until a user clicks it.  On a headless or CI session there is no
     * user, so the alert never gets dismissed, Menu.app stops servicing its
     * DO menu server, and the Workspace - which waits on that connection
     * during startup - hangs with it, making the whole desktop unresponsive.
     * Log instead of blocking; do not raise a modal. */
    NSLog(@"BuildMonitorExtra: GitHub API rate limit exceeded - build status "
          @"updates paused until the rate limit resets.");
}

#pragma mark - Config Panel

- (void)showConfigPanel
{
    if (_configPanel) {
        [_configPanel setInitialFirstResponder: _reposTextView];
        [_configPanel makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self->_configPanel makeKeyWindow];
            [self->_configPanel makeFirstResponder: self->_reposTextView];
        });
        return;
    }

    const CGFloat w = 380;
    const CGFloat h = 340;
    const CGFloat pad = 12;
    const CGFloat sw = w - pad * 2;

    NSRect contentRect = NSMakeRect(0, 0, w, h);
    _configPanel = [[NSPanel alloc] initWithContentRect: contentRect
                                             styleMask: NSTitledWindowMask | NSClosableWindowMask
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
    [_configPanel setTitle: NSLocalizedString(@"Build Monitor Repositories", @"Build monitor: settings panel title")];
    [_configPanel setBecomesKeyOnlyIfNeeded: NO];
    [_configPanel setDelegate: self];

    NSView *content = [[NSView alloc] initWithFrame: contentRect];

    NSTextField *label;

    label = [[NSTextField alloc] initWithFrame: NSMakeRect(pad, h - 24, sw, 18)];
    [label setStringValue: NSLocalizedString(@"Repositories to watch, one owner/name per line:", @"Build monitor: settings panel")];
    [label setBezeled: NO];
    [label setDrawsBackground: NO];
    [label setEditable: NO];
    [label setSelectable: NO];
    [content addSubview: label];

    NSRect scrollFrame = NSMakeRect(pad, 104, sw, h - 140);
    NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame: scrollFrame];
    [scrollView setHasVerticalScroller: YES];
    [scrollView setBorderType: NSBezelBorder];
    [scrollView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];

    _reposTextView = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, sw, h - 140)];
    [_reposTextView setMinSize: NSMakeSize(0, h - 140)];
    [_reposTextView setMaxSize: NSMakeSize(FLT_MAX, FLT_MAX)];
    [_reposTextView setVerticallyResizable: YES];
    [_reposTextView setAutoresizingMask: NSViewWidthSizable];
    [_reposTextView setEditable: YES];
    [_reposTextView setSelectable: YES];
    [_reposTextView setFont: [NSFont userFixedPitchFontOfSize: 12]];
    [scrollView setDocumentView: _reposTextView];
    [content addSubview: scrollView];

    if ([_repos count] > 0) {
        [_reposTextView setString: [_repos componentsJoinedByString: @"\n"]];
    }

    label = [[NSTextField alloc] initWithFrame: NSMakeRect(pad, 80, sw, 18)];
    [label setStringValue: NSLocalizedString(@"Access Token (needed only for private repositories):", @"Build monitor: settings panel")];
    [label setBezeled: NO];
    [label setDrawsBackground: NO];
    [label setEditable: NO];
    [label setSelectable: NO];
    [content addSubview: label];

    _tokenField = [[NSSecureTextField alloc] initWithFrame: NSMakeRect(pad, 52, sw, 22)];
    [_tokenField setStringValue: _token ?: @""];
    [content addSubview: _tokenField];

    NSButton *saveBtn = [[NSButton alloc] initWithFrame: NSMakeRect(w - 102, 15, 80, 24)];
    [saveBtn setTitle: NSLocalizedString(@"Save", @"Build monitor: settings panel button")];
    [saveBtn setButtonType: NSMomentaryPushInButton];
    [saveBtn setBezelStyle: NSRoundedBezelStyle];
    [saveBtn setTarget: self];
    [saveBtn setAction: @selector(saveConfigPanel:)];
    [content addSubview: saveBtn];

    NSButton *cancelBtn = [[NSButton alloc] initWithFrame: NSMakeRect(w - 190, 15, 80, 24)];
    [cancelBtn setTitle: NSLocalizedString(@"Cancel", nil)];
    [cancelBtn setButtonType: NSMomentaryPushInButton];
    [cancelBtn setBezelStyle: NSRoundedBezelStyle];
    [cancelBtn setTarget: self];
    [cancelBtn setAction: @selector(closeConfigPanel:)];
    [content addSubview: cancelBtn];

    [_configPanel setContentView: content];
    [_configPanel recalculateKeyViewLoop];
    [_configPanel setInitialFirstResponder: _reposTextView];
    [_configPanel center];
    [_configPanel makeKeyAndOrderFront: nil];
    [NSApp activateIgnoringOtherApps: YES];

    [self performSelector:@selector(focusConfigPanel)
               withObject:nil
               afterDelay:0.05
                  inModes:@[NSDefaultRunLoopMode, NSModalPanelRunLoopMode]];
    [self performSelector:@selector(focusConfigPanel)
               withObject:nil
               afterDelay:0.2
                  inModes:@[NSDefaultRunLoopMode, NSModalPanelRunLoopMode]];
}

- (void)focusConfigPanel
{
    if (_configPanel) {
        [_configPanel makeKeyWindow];
        [_configPanel makeFirstResponder: _reposTextView];
    }
}

- (void)saveConfigPanel:(id)sender
{
    NSString *text = [[_reposTextView textStorage] string];
    NSArray *lines = [text componentsSeparatedByString: @"\n"];
    NSMutableArray *repos = [NSMutableArray array];
    for (NSString *line in lines) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:
                             [NSCharacterSet whitespaceCharacterSet]];
        if ([trimmed length] > 0) {
            [repos addObject: trimmed];
        }
    }
    _repos = [repos copy];
    _repoCount = (int)[_repos count];
    _token = [_tokenField stringValue];

    NSMutableDictionary *newFailures = [NSMutableDictionary dictionary];
    for (NSString *repoStr in _repos) {
        NSString *old = [_lastFailures objectForKey: repoStr];
        if (old) {
            [newFailures setObject: old forKey: repoStr];
        }
    }
    _lastFailures = newFailures;

    [self saveConfig];
    [_configPanel close];
    _configPanel = nil;

    [_repoStatuses removeAllObjects];
    _hasAnyFailure = NO;
    _hasAnyRunning = NO;
    _fetchError = NO;

    [self schedulePollTimer];
    [self pollGitHub];
}

- (void)closeConfigPanel:(id)sender
{
    [_configPanel close];
    _configPanel = nil;
}

- (void)windowWillClose:(NSNotification *)notification
{
    if ([notification object] == _configPanel) {
        _configPanel = nil;
    }
}


#pragma mark - GSMenuExtra

- (void)setContext:(GSMenuExtraContext *)context
{
    _context = context;
}

- (void)menuExtraDidLoad
{
    @try {
        _running = YES;
        NSUserDefaults *defs = [NSUserDefaults standardUserDefaults];
        [defs registerDefaults: @{
            ConfigKey(@"repos"): @[@"gershwin-desktop/gershwin-desktop",
                                    @"gershwin-desktop/gershwin-components",
                                    @"gershwin-desktop/gershwin-developer",
                                    @"gershwin-desktop/gershwin-workspace",
                                    @"gershwin-desktop/gershwin-eau-theme",
                                    @"gershwin-desktop/gershwin-windowmanager",
                                    @"gershwin-desktop/gershwin-textedit",
                                    @"gershwin-desktop/gershwin-systempreferences",
                                    @"gershwin-desktop/gershwin-terminal",
                                    @"gershwin-desktop/gershwin-system"]
        }];

        [self loadConfig];

        if ([_repos count] > 0) {
            [self pollGitHub];
        }
        [self schedulePollTimer];
    } @catch (NSException *e) {
        NSLog(@"BuildMonitorExtra: exception in menuExtraDidLoad: %@", e);
        _running = NO;
        _context = nil;
        _repos = nil;
        _repoCount = 0;
        _token = nil;
        _lastFailures = nil;
        _repoStatuses = nil;
        _configPanel = nil;
        _reposTextView = nil;
        _tokenField = nil;
    }
}

/* Polling faster than the hourly request limit allows only earns rate-limit
   errors, and without a token that limit is small enough to matter. */
- (NSTimeInterval)pollInterval
{
    double perHour = [_token length] > 0 ? kRequestsPerHourWithToken
                                         : kRequestsPerHourWithoutToken;
    return MAX(kMinimumPollInterval, _repoCount * 3600.0 / perHour);
}

- (void)schedulePollTimer
{
    [_pollTimer invalidate];
    _pollTimer = nil;
    /* Nothing to watch, nothing to poll; saving a list starts it again. */
    if (_repoCount == 0) return;
    _pollTimer = [NSTimer scheduledTimerWithTimeInterval: [self pollInterval]
                                                  target: self
                                                selector: @selector(pollGitHub)
                                                userInfo: nil
                                                 repeats: YES];
}

- (void)menuExtraWillUnload
{
    _running = NO;
    /* The timer retains its target, so it must go before the extra can. */
    [_pollTimer invalidate];
    _pollTimer = nil;
}

- (NSMenu *)menu
{
    NSMenu *m = [[NSMenu alloc] initWithTitle: @"BuildMonitor"];

    if (_repoCount == 0) {
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle: NSLocalizedString(@"No Repositories Watched", @"Build monitor: nothing configured")
                                                      action: NULL
                                               keyEquivalent: @""];
        [item setEnabled: NO];
        [m addItem: item];
        [m addItem: [NSMenuItem separatorItem]];
        NSMenuItem *cfg = [[NSMenuItem alloc] initWithTitle: NSLocalizedString(@"Choose Repositories...", @"Build monitor: open the settings panel")
                                                     action: @selector(showConfigPanel)
                                              keyEquivalent: @""];
        [cfg setTarget: self];
        [m addItem: cfg];
        return m;
    }

    if (_fetchError) {
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle: NSLocalizedString(@"Some Repositories Could Not Be Checked", @"Build monitor: a request failed")
                                                      action: NULL
                                               keyEquivalent: @""];
        [item setEnabled: NO];
        [m addItem: item];
    }

    for (NSString *repoStr in _repos) {
        NSString *status = [_repoStatuses objectForKey: repoStr] ?: @"unknown";
        NSString *icon;
        if ([status isEqualToString: @"failure"]) {
            icon = @"!";
        } else if ([status isEqualToString: @"running"]) {
            icon = [NSString stringWithUTF8String: "\xE2\x97\x8B"]; // ○
        } else if ([status isEqualToString: @"success"]) {
            icon = [NSString stringWithUTF8String: "\xE2\x9C\x93"]; // ✓
        } else if ([status isEqualToString: @"error"]) {
            icon = @"?";
        } else {
            icon = @"-";
        }

        NSString *title = [NSString stringWithFormat: @"%@ %@", icon, repoStr];
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle: title
                                                      action: @selector(openRepoActions:)
                                               keyEquivalent: @""];
        [item setTarget: self];
        [item setRepresentedObject: repoStr];
        [m addItem: item];
    }

    [m addItem: [NSMenuItem separatorItem]];

    NSMenuItem *refreshItem = [[NSMenuItem alloc] initWithTitle: NSLocalizedString(@"Refresh Now", @"Build monitor: check the builds now")

                                                         action: @selector(pollGitHub)
                                                  keyEquivalent: @""];
    [refreshItem setTarget: self];
    [m addItem: refreshItem];

    NSMenuItem *configureItem = [[NSMenuItem alloc] initWithTitle: NSLocalizedString(@"Choose Repositories...", @"Build monitor: open the settings panel")
                                                          action: @selector(showConfigPanel)
                                                   keyEquivalent: @""];
    [configureItem setTarget: self];
    [m addItem: configureItem];

    return m;
}

/* The status glyphs are icons in Menu's resources rather than drawn text, so
   they sit on the menu bar pixel grid with the weight of the text next to
   them and stay sharp at every scale factor. */
- (NSString *)statusIconName
{
    if (_repoCount == 0) return @"build-unknown";
    if (_fetchError) return @"build-unknown";
    if (_hasAnyFailure) return @"build-failed";
    if (_hasAnyRunning) return @"build-running";
    return @"build-passed";
}

- (NSImage *)image
{
    return [NSImage imageNamed: [self statusIconName]];
}

- (NSString *)title
{
    return @"";
}

- (void)openRepoActions:(id)sender
{
    NSString *repoStr = [sender representedObject];
    NSArray *parts = [repoStr componentsSeparatedByString: @"/"];
    if ([parts count] == 2) {
        NSString *urlStr = [NSString stringWithFormat: @"https://github.com/%@/%@/actions",
                             parts[0], parts[1]];
        [self openURLInBrowser: [NSURL URLWithString: urlStr]];
    }
}

/* Open a URL in the default browser without blocking the menu and without
   popping an alert.  NSWorkspace openURL: makes a blocking DO connection to
   the handler app and, when none is found, calls NSRunAlertPanel - which must
   run on the main thread or the alert buttons never become clickable (and the
   Eau theme can crash).  Instead resolve the browser ourselves and launch it
   with NSTask: the task launch returns immediately, so the menu never freezes
   while the browser runs, and no alert is ever shown.  This mirrors the
   NetworkBrowser pattern and works on Linux and the BSDs. */
- (void)openURLInBrowser:(NSURL *)url
{
    if (!url) return;

    NSWorkspace *ws = [NSWorkspace sharedWorkspace];
    NSString *appName = [ws getBestAppInRole: nil forScheme: [url scheme]];

    NSString *launchPath = nil;
    if (appName != nil) {
        if ([appName isAbsolutePath]) {
            if ([[NSFileManager defaultManager] isExecutableFileAtPath: appName]) {
                launchPath = appName;
            }
        } else {
            launchPath = [ws locateApplicationBinary: appName];
        }
    }

    /* Fall back to a known browser when GNUstep has no registered handler
       (make_services does not index plain /usr/bin browsers).  Search the
       PATH directories directly - locateApplicationBinary: only consults the
       make_services app cache and misses /usr/bin browsers. */
    if (launchPath == nil) {
        NSArray *candidates = @[@"firefox", @"firefox-esr", @"google-chrome",
                                @"google-chrome-stable", @"chromium",
                                @"chromium-browser", @"epiphany", @"midori"];
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *pathEnv = [[[NSProcessInfo processInfo] environment]
            objectForKey: @"PATH"];
        NSArray *pathDirs = [pathEnv componentsSeparatedByString: @":"];
        for (NSString *name in candidates) {
            for (NSString *dir in pathDirs) {
                if ([dir length] == 0) continue;
                NSString *candidate = [dir stringByAppendingPathComponent: name];
                if ([fm isExecutableFileAtPath: candidate]) {
                    launchPath = candidate;
                    break;
                }
            }
            if (launchPath != nil) break;
        }
    }

    if (launchPath == nil) {
        NSLog(@"BuildMonitorExtra: no browser found to open %@", [url absoluteString]);
        NSBeep();
        return;
    }

    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath: launchPath];
    [task setArguments: [NSArray arrayWithObject: [url absoluteString]]];
    [task setStandardInput: [NSFileHandle fileHandleWithNullDevice]];
    [task setStandardOutput: [NSFileHandle fileHandleWithNullDevice]];
    [task setStandardError: [NSFileHandle fileHandleWithNullDevice]];
    @try {
        [task launch];
    } @catch (NSException *e) {
        NSLog(@"BuildMonitorExtra: failed to launch browser %@: %@", launchPath, e);
    }
}

@end
