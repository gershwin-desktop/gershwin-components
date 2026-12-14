/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PaneL10n.h"
#import "BootConfigController.h"
#import <unistd.h>
#import <errno.h>
#import <stdlib.h>
#import <string.h>
#import "MainView.h"
#import "BEBectlList.h"
#import "BEUpdateSettings.h"
#import "AppearanceMetrics.h"

@interface BootConfigController ()
- (NSDictionary *)selectedEnvironment;
- (void)showKeptVersions;
- (NSString *)askForNameWithTitle:(NSString *)title message:(NSString *)message
                          initial:(NSString *)initial button:(NSString *)buttonTitle;
@end

@implementation BootConfigController

- (id)init {
    if (self = [super init]) {
        bootEnvironments = [[NSArray alloc] init];
    }
    return self;
}

- (void)dealloc {
    [bootEnvironments release];
    [mainView release];
    [super dealloc];
}

- (NSView *)createMainView {
    MainView *mv = [[MainView alloc] initWithFrame:NSMakeRect(0, 0, 600, 400)];
    mainView = mv;

    mv.tableView.delegate = self;
    mv.tableView.dataSource = self;
    configTableView = mv.tableView;
    [configTableView setTarget:self];
    [configTableView setDoubleAction:@selector(renameBootEnvironment:)];

    [mv.createButton setTarget:self];
    [mv.createButton setAction:@selector(createBootEnvironment:)];
    [mv.deleteButton setTarget:self];
    [mv.deleteButton setAction:@selector(deleteBootEnvironment:)];
    [mv.editButton setTarget:self];
    [mv.editButton setAction:@selector(renameBootEnvironment:)];
    [mv.setActiveButton setTarget:self];
    [mv.setActiveButton setAction:@selector(activateBootEnvironment:)];
    [mv.mountButton setTarget:self];
    [mv.mountButton setAction:@selector(mountBootEnvironment:)];
    [mv.unmountButton setTarget:self];
    [mv.unmountButton setAction:@selector(unmountBootEnvironment:)];
    [mv.startOnceButton setTarget:self];
    [mv.startOnceButton setAction:@selector(startBootEnvironmentOnce:)];

    /* Only NextBSD's updater makes versions of its own and removes the
       oldest; bectl alone does neither. */
    if ([[NSFileManager defaultManager] isExecutableFileAtPath:BEBootenvUpdatePath]) {
        [mv showNextBSDUpdateControls];
        [mv.keepPopUp setTarget:self];
        [mv.keepPopUp setAction:@selector(changeKeptVersions:)];
        [self showKeptVersions];
    }
    [self updateSelectionButtons];

    return mv;
}

#pragma mark - bectl

/* nil when bectl succeeded, otherwise what it said went wrong.  Changes go
   through sudo -A unless the pane runs as root; reading the list needs no
   privileges. */
- (NSString *)runBectl:(NSArray *)arguments privileged:(BOOL)privileged output:(NSString **)output {
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:BEBectlPath]) {
        return @"bectl is not installed on this computer.";
    }
    NSTask *task = [[[NSTask alloc] init] autorelease];
    if (privileged && getuid() != 0) {
        [task setLaunchPath:@"/usr/bin/env"];
        [task setArguments:[@[@"sudo", @"-A", BEBectlPath] arrayByAddingObjectsFromArray:arguments]];
    } else {
        [task setLaunchPath:BEBectlPath];
        [task setArguments:arguments];
    }
    NSPipe *outPipe = [NSPipe pipe];
    NSPipe *errPipe = [NSPipe pipe];
    [task setStandardOutput:outPipe];
    [task setStandardError:errPipe];
    NSData *outData = nil;
    NSData *errData = nil;
    @try {
        [task launch];
        outData = [[outPipe fileHandleForReading] readDataToEndOfFile];
        errData = [[errPipe fileHandleForReading] readDataToEndOfFile];
        [task waitUntilExit];
    } @catch (NSException *exception) {
        return [exception reason];
    }
    if (output) {
        *output = [[[NSString alloc] initWithData:outData encoding:NSUTF8StringEncoding] autorelease];
    }
    if ([task terminationStatus] == 0) {
        return nil;
    }
    NSString *message = [[[NSString alloc] initWithData:errData encoding:NSUTF8StringEncoding] autorelease];
    message = [message stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return [message length] > 0 ? message : @"bectl reported an error.";
}

- (void)refreshConfigurations:(id)sender {
    NSString *output = nil;
    NSString *error = [self runBectl:@[@"list", @"-H"] privileged:NO output:&output];
    MainView *mv = (MainView *)mainView;
    NSArray *rows = error ? @[] : BEParseBectlList(output);

    /* Keep the selection on the same boot environment across refreshes. */
    NSString *selectedName = [[self selectedEnvironment] objectForKey:BENameKey];
    [bootEnvironments release];
    bootEnvironments = [rows retain];
    [configTableView reloadData];
    if (selectedName != nil) {
        NSUInteger index = [[bootEnvironments valueForKey:BENameKey] indexOfObject:selectedName];
        if (index != NSNotFound) {
            [configTableView selectRowIndexes:[NSIndexSet indexSetWithIndex:index] byExtendingSelection:NO];
        } else {
            [configTableView deselectAll:nil];
        }
    }

    if (error != nil) {
        [mv.statusLabel setStringValue:[NSString stringWithFormat:PPLocalizedString(@"The boot environments could not be read: %@"), error]];
    } else if ([bootEnvironments count] == 0) {
        [mv.statusLabel setStringValue:PPLocalizedString(@"There are no boot environments. Click + to make one from the running system.")];
    } else {
        [mv.statusLabel setStringValue:PPLocalizedString(@"The computer starts up from the boot environment that starts next.")];
    }
    [mv.createButton setEnabled:(error == nil)];
    [self showKeptVersions];
    [self updateSelectionButtons];
}

#pragma mark - Actions

- (NSDictionary *)selectedEnvironment {
    NSInteger row = [configTableView selectedRow];
    if (row < 0 || row >= (NSInteger)[bootEnvironments count]) {
        return nil;
    }
    return [bootEnvironments objectAtIndex:row];
}

/* Runs a change and shows what bectl said when it failed; the list itself
   shows the result of one that worked. */
- (void)change:(NSArray *)arguments failureTitle:(NSString *)title {
    NSString *error = [self runBectl:arguments privileged:YES output:NULL];
    if (error != nil) {
        [self showErrorDialog:title message:error];
    }
    [self refreshConfigurations:nil];
}

- (void)createBootEnvironment:(id)sender {
    NSString *name = [self askForNameWithTitle:PPLocalizedString(@"New Boot Environment")
                                       message:PPLocalizedString(@"The new boot environment starts as a copy of the system that is running now.")
                                       initial:@""
                                        button:PPLocalizedString(@"Create")];
    if (name != nil) {
        [self change:@[@"create", name] failureTitle:PPLocalizedString(@"The Boot Environment Was Not Created")];
    }
}

- (void)renameBootEnvironment:(id)sender {
    NSDictionary *environment = [self selectedEnvironment];
    if (environment == nil) {
        return;
    }
    NSString *oldName = [environment objectForKey:BENameKey];
    NSString *name = [self askForNameWithTitle:PPLocalizedString(@"Rename Boot Environment")
                                       message:[NSString stringWithFormat:PPLocalizedString(@"Enter a new name for %@."), oldName]
                                       initial:oldName
                                        button:PPLocalizedString(@"Rename")];
    if (name != nil && ![name isEqualToString:oldName]) {
        [self change:@[@"rename", oldName, name] failureTitle:PPLocalizedString(@"The Boot Environment Was Not Renamed")];
    }
}

- (void)deleteBootEnvironment:(id)sender {
    NSDictionary *environment = [self selectedEnvironment];
    if (environment == nil) {
        return;
    }
    NSString *name = [environment objectForKey:BENameKey];
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    [alert setMessageText:[NSString stringWithFormat:PPLocalizedString(@"Are you sure you want to delete %@?"), name]];
    [alert setInformativeText:PPLocalizedString(@"The boot environment and the files in it are removed. This cannot be undone.")];
    [alert addButtonWithTitle:PPLocalizedString(@"Delete")];
    [alert addButtonWithTitle:PPLocalizedString(@"Cancel")];
    if ([alert runModal] == NSAlertFirstButtonReturn) {
        [self change:@[@"destroy", @"-F", name] failureTitle:PPLocalizedString(@"The Boot Environment Was Not Deleted")];
    }
}

- (void)activateBootEnvironment:(id)sender {
    NSDictionary *environment = [self selectedEnvironment];
    if (environment != nil) {
        [self change:@[@"activate", [environment objectForKey:BENameKey]]
        failureTitle:PPLocalizedString(@"The Boot Environment Was Not Activated")];
    }
}

/* bectl clears this after the next startup, which then goes back to the
   boot environment that is active. */
- (void)startBootEnvironmentOnce:(id)sender {
    NSDictionary *environment = [self selectedEnvironment];
    if (environment != nil) {
        [self change:@[@"activate", @"-t", [environment objectForKey:BENameKey]]
        failureTitle:@"The Boot Environment Was Not Set to Start Once"];
    }
}

- (void)mountBootEnvironment:(id)sender {
    NSDictionary *environment = [self selectedEnvironment];
    if (environment != nil) {
        /* Without a mount point bectl makes a fresh directory; the list
           shows where. */
        [self change:@[@"mount", [environment objectForKey:BENameKey]]
        failureTitle:PPLocalizedString(@"The Boot Environment Was Not Mounted")];
    }
}

- (void)unmountBootEnvironment:(id)sender {
    NSDictionary *environment = [self selectedEnvironment];
    if (environment != nil) {
        [self change:@[@"unmount", [environment objectForKey:BENameKey]]
        failureTitle:PPLocalizedString(@"The Boot Environment Was Not Unmounted")];
    }
}

#pragma mark - Versions kept

/* nil when the file is not there; bootenv-update then keeps its default. */
- (NSString *)updateSettings {
    return [NSString stringWithContentsOfFile:BEBootenvUpdateConfPath encoding:NSUTF8StringEncoding error:NULL];
}

- (void)showKeptVersions {
    NSPopUpButton *popUp = ((MainView *)mainView).keepPopUp;
    if ([popUp isHidden]) {
        return;
    }
    NSInteger keep = BEKeptVersionsFromConf([self updateSettings]);
    /* A number set by hand that the menu does not offer is shown as it is. */
    NSMutableArray *choices = [[BEKeptVersionChoices() mutableCopy] autorelease];
    if (![choices containsObject:@(keep)]) {
        [choices addObject:@(keep)];
        [choices sortUsingSelector:@selector(compare:)];
    }
    if ([popUp numberOfItems] != (NSInteger)[choices count]) {
        [popUp removeAllItems];
        for (NSNumber *choice in choices) {
            [popUp addItemWithTitle:[choice stringValue]];
            [[popUp lastItem] setTag:[choice integerValue]];
        }
    }
    [popUp selectItemWithTag:keep];
}

/* The file belongs to root, so the new contents go through a file of the
   user's own and install(1) under sudo, which replaces the file in one
   step. */
- (void)changeKeptVersions:(id)sender {
    NSInteger keep = [[sender selectedItem] tag];
    NSString *contents = BEConfWithKeptVersions([self updateSettings], keep);
    NSString *template = [NSTemporaryDirectory() stringByAppendingPathComponent:@"bootenv-update.conf.XXXXXX"];
    char *path = strdup([template fileSystemRepresentation]);
    int fd = mkstemp(path);
    NSString *error = nil;
    if (fd < 0) {
        error = [NSString stringWithFormat:@"No temporary file: %s", strerror(errno)];
    } else {
        NSData *data = [contents dataUsingEncoding:NSUTF8StringEncoding];
        if (write(fd, [data bytes], [data length]) != (ssize_t)[data length]) {
            error = [NSString stringWithFormat:@"The temporary file could not be written: %s", strerror(errno)];
        }
        close(fd);
    }
    if (error == nil) {
        NSTask *task = [[[NSTask alloc] init] autorelease];
        NSArray *install = @[@"/usr/bin/install", @"-m", @"0644",
                             [NSString stringWithUTF8String:path], BEBootenvUpdateConfPath];
        if (getuid() != 0) {
            [task setLaunchPath:@"/usr/bin/env"];
            [task setArguments:[@[@"sudo", @"-A"] arrayByAddingObjectsFromArray:install]];
        } else {
            [task setLaunchPath:[install objectAtIndex:0]];
            [task setArguments:[install subarrayWithRange:NSMakeRange(1, [install count] - 1)]];
        }
        @try {
            [task launch];
            [task waitUntilExit];
            if ([task terminationStatus] != 0) {
                error = [NSString stringWithFormat:@"%@ could not be changed.", BEBootenvUpdateConfPath];
            }
        } @catch (NSException *exception) {
            error = [exception reason];
        }
    }
    if (fd >= 0) {
        unlink(path);
    }
    free(path);
    if (error != nil) {
        [self showErrorDialog:@"The Number of Versions Kept Was Not Changed" message:error];
    }
    [self showKeptVersions];
}

#pragma mark - Name panel

- (void)endNamePanel:(id)sender {
    [NSApp stopModalWithCode:[sender tag]];
}

/* nil when the user cancels. */
- (NSString *)askForNameWithTitle:(NSString *)title message:(NSString *)message
                          initial:(NSString *)initial button:(NSString *)buttonTitle {
    /* Two lines for the message, which says what the name is for. */
    const CGFloat messageH = 34;
    const CGFloat width = 420, height = 147;
    const CGFloat side = METRICS_CONTENT_SIDE_MARGIN;
    const CGFloat buttonW = METRICS_BUTTON_MIN_WIDTH, buttonH = METRICS_BUTTON_HEIGHT;
    const CGFloat labelW = 60;
    NSPanel *panel = [[[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, width, height)
                                                 styleMask:NSTitledWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO] autorelease];
    [panel setTitle:title];
    NSView *content = [panel contentView];

    CGFloat y = height - METRICS_CONTENT_TOP_MARGIN - messageH;
    NSTextField *text = [[[NSTextField alloc] initWithFrame:NSMakeRect(side, y, width - 2 * side, messageH)] autorelease];
    [text setStringValue:message];
    [[text cell] setWraps:YES];
    [text setBezeled:NO];
    [text setDrawsBackground:NO];
    [text setEditable:NO];
    [text setSelectable:NO];
    [content addSubview:text];

    y -= METRICS_TEXT_INPUT_FIELD_HEIGHT + METRICS_SPACE_16;
    NSTextField *label = [[[NSTextField alloc] initWithFrame:NSMakeRect(side, y + 3, labelW, 17)] autorelease];
    [label setStringValue:PPLocalizedString(@"Name:")];
    [label setAlignment:NSRightTextAlignment];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    [content addSubview:label];
    CGFloat fieldX = side + labelW + METRICS_SPACE_8;
    NSTextField *field = [[[NSTextField alloc] initWithFrame:
        NSMakeRect(fieldX, y, width - side - fieldX, METRICS_TEXT_INPUT_FIELD_HEIGHT)] autorelease];
    [field setStringValue:initial];
    [content addSubview:field];

    NSButton *ok = [[[NSButton alloc] initWithFrame:
        NSMakeRect(width - side - buttonW, METRICS_CONTENT_BOTTOM_MARGIN, buttonW, buttonH)] autorelease];
    [ok setTitle:buttonTitle];
    [ok setBezelStyle:NSRoundedBezelStyle];
    [ok setKeyEquivalent:@"\r"];
    [ok setTag:NSModalResponseOK];
    [ok setTarget:self];
    [ok setAction:@selector(endNamePanel:)];
    [content addSubview:ok];
    NSButton *cancel = [[[NSButton alloc] initWithFrame:
        NSMakeRect(NSMinX([ok frame]) - METRICS_SPACE_12 - buttonW, METRICS_CONTENT_BOTTOM_MARGIN, buttonW, buttonH)] autorelease];
    [cancel setTitle:PPLocalizedString(@"Cancel")];
    [cancel setBezelStyle:NSRoundedBezelStyle];
    [cancel setKeyEquivalent:@"\e"];
    [cancel setTag:NSModalResponseCancel];
    [cancel setTarget:self];
    [cancel setAction:@selector(endNamePanel:)];
    [content addSubview:cancel];

    [panel center];
    [panel makeFirstResponder:field];
    NSInteger response = [NSApp runModalForWindow:panel];
    [panel orderOut:nil];
    if (response != NSModalResponseOK) {
        return nil;
    }
    NSString *name = [[field stringValue] stringByTrimmingCharactersInSet:
                      [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return [name length] > 0 ? name : nil;
}

#pragma mark - Table

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView {
    return [bootEnvironments count];
}

- (id)tableView:(NSTableView *)tableView objectValueForTableColumn:(NSTableColumn *)tableColumn row:(NSInteger)row {
    return [[bootEnvironments objectAtIndex:row] objectForKey:[tableColumn identifier]];
}

/* Each action is offered only where bectl can carry it out: the running
   system cannot be deleted or unmounted, what starts next already is
   active, and what starts once next already does. */
- (void)updateSelectionButtons {
    MainView *mv = (MainView *)mainView;
    NSDictionary *environment = [self selectedEnvironment];
    BOOL running = [[environment objectForKey:BERunningKey] boolValue];
    BOOL next = [[environment objectForKey:BENextKey] boolValue];
    BOOL once = [[environment objectForKey:BEOnceKey] boolValue];
    BOOL mounted = [[environment objectForKey:BEMountPointKey] length] > 0;
    [mv.editButton setEnabled:environment != nil];
    [mv.deleteButton setEnabled:environment != nil && !running && !next && !once];
    [mv.mountButton setEnabled:environment != nil && !mounted];
    [mv.unmountButton setEnabled:environment != nil && mounted && !running];
    [mv.setActiveButton setEnabled:environment != nil && !next];
    [mv.startOnceButton setEnabled:environment != nil && !next && !once];
}

- (void)reloadTable {
    [configTableView reloadData];
    [self updateSelectionButtons];
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification {
    [self updateSelectionButtons];
}

- (void)showErrorDialog:(NSString *)title message:(NSString *)message {
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    [alert setMessageText:title];
    [alert setInformativeText:message];
    [alert addButtonWithTitle:@"OK"];
    [alert setAlertStyle:NSCriticalAlertStyle];
    [alert runModal];
}

@end
