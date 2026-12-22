/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/* What the Users pane shows for a directory, a selection, the
   lock and the last result: rows, selection fallbacks, enabled controls,
   labels. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "UGDirectory.h"
#import "UGPaneViewState.h"

static UGDirectory *Sample(void)
{
    NSDictionary *users = @{
        @"admin": @{ @"uid": @5000, @"gid": @5000, @"realName": @"Administrator", @"noPassword": @YES },
        @"jdoe": @{ @"uid": @5001, @"gid": @5001, @"realName": @"Jane Doe", @"hasPassword": @YES },
        @"kid": @{ @"uid": @5002, @"gid": @5002, @"realName": @"Kid" }
    };
    NSDictionary *groups = @{
        @"admin": @{ @"gid": @5000, @"members": @[ @"admin" ] },
        @"jdoe": @{ @"gid": @5001, @"members": @[ @"jdoe" ] },
        @"kid": @{ @"gid": @5002, @"members": @[ @"kid" ] },
        @"family": @{ @"gid": @5010, @"members": @[ @"jdoe", @"kid" ] },
        @"music": @{ @"gid": @5011 }
    };
    return [UGDirectory directoryWithUserRecords:users groupRecords:groups];
}

static UGPaneInput *Input(UGDirectory *d, UGSelection *sel, BOOL unlocked)
{
    UGPaneInput *in = [[[UGPaneInput alloc] init] autorelease];
    in.directory = d;
    in.selection = sel;
    in.currentUserName = @"admin";
    in.unlocked = unlocked;
    return in;
}

static UGPaneViewState *View(UGPaneInput *in)
{
    return [UGPaneViewState viewStateWithInput:in];
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    UGDirectory *d = Sample();

    START_SET("directory unreadable")
    UGPaneInput *in = Input(nil, nil, YES);
    in.directoryError = @"The accounts cannot be read.";
    UGPaneViewState *v = View(in);
    PASS([v.rows count] == 0 && v.selectedRow == -1, "no rows, no selection");
    PASS(v.detailKind == UGItemNone, "no details");
    PASS(!v.canAdd && !v.canRemove, "nothing can be added or removed");
    PASS_EQUAL(v.statusText, @"The accounts cannot be read.", "the status says why");
    PASS(v.statusIsError, "as an error");
    END_SET("directory unreadable")

    START_SET("rows")
    UGPaneViewState *v = View(Input(d, nil, NO));
    NSMutableArray *titles = [NSMutableArray array];
    NSMutableArray *headers = [NSMutableArray array];
    for (UGListRow *row in v.rows) {
        [titles addObject:row.title];
        [headers addObject:@(row.isHeader)];
    }
    PASS_EQUAL(titles, (@[ @"My Account", @"Administrator", @"Other Accounts", @"Jane Doe", @"Kid",
                           @"Groups", @"family", @"music", @"Login Options" ]),
               "my account first, then the others, the shared groups and the login options");
    PASS_EQUAL(headers, (@[ @YES, @NO, @YES, @NO, @NO, @YES, @NO, @NO, @NO ]), "three headers");
    PASS_EQUAL([[v.rows objectAtIndex:1] detail], @"Administrator", "an administrator's row says so");
    PASS_EQUAL([[v.rows objectAtIndex:4] detail], @"Standard", "a standard account's row");
    PASS_EQUAL([[v.rows objectAtIndex:6] detail], @"2 members", "a group's row counts members");
    PASS_EQUAL([[v.rows objectAtIndex:7] detail], @"No members", "an empty group");
    PASS([[(UGListRow *)[v.rows objectAtIndex:6] item] kind] == UGItemGroup, "a group row selects the group");
    PASS([[(UGListRow *)[v.rows lastObject] item] kind] == UGItemLoginOptions, "the last row selects the login options");
    END_SET("rows")

    START_SET("selection")
    UGPaneViewState *v = View(Input(d, nil, NO));
    PASS(v.selectedRow == 1 && v.selection.kind == UGItemUser && [v.selection.name isEqualToString:@"admin"],
         "without a selection my account is selected");
    v = View(Input(d, [UGSelection userNamed:@"gone"], NO));
    PASS(v.selectedRow == 1, "a deleted account falls back to my account");
    v = View(Input(d, [UGSelection groupNamed:@"music"], NO));
    PASS(v.selectedRow == 7 && v.detailKind == UGItemGroup, "a group stays selected");
    v = View(Input(d, [UGSelection groupNamed:@"kid"], NO));
    PASS(v.selectedRow == 1, "an account's own group is not listed, so it is not selected");
    UGPaneInput *in = Input(d, nil, NO);
    in.currentUserName = @"root";
    v = View(in);
    PASS_EQUAL([[v.rows objectAtIndex:0] title], @"Accounts", "someone without an account sees one list");
    PASS(v.selectedRow == 1 && [v.selection.name isEqualToString:@"admin"], "with the first account selected");
    END_SET("selection")

    START_SET("locked")
    UGPaneViewState *v = View(Input(d, [UGSelection userNamed:@"kid"], NO));
    PASS(!v.unlocked && v.canToggleLock, "locked, and the lock can be opened");
    PASS_EQUAL(v.lockText, @"Click the lock and authenticate as an administrator to make changes.",
               "the lock says what it is for");
    PASS(!v.canAdd && !v.canRemove && !v.canEditRealName && !v.canSetPassword && !v.canClearPassword
         && !v.canChangeAdministrator, "nothing changes while locked");
    BOOL anyEnabled = NO;
    for (UGCheckRow *row in v.membershipRows) {
        anyEnabled = anyEnabled || row.enabled;
    }
    PASS(!anyEnabled, "and no membership checkbox works");
    END_SET("locked")

    START_SET("an account")
    UGPaneViewState *v = View(Input(d, [UGSelection userNamed:@"kid"], YES));
    PASS(v.detailKind == UGItemUser, "account details");
    PASS_EQUAL(v.lockText, @"Click the lock to prevent further changes.", "the open lock");
    PASS_EQUAL(v.userTitle, @"Kid", "the title is the real name");
    PASS_EQUAL(v.userSubtitle, @"Standard account", "a standard account");
    PASS_EQUAL(v.userName, @"kid", "the user name");
    PASS_EQUAL(v.realName, @"Kid", "the real name to edit");
    PASS(v.canEditRealName && v.canAdd && v.canRemove, "editable, and it can be deleted");
    PASS_EQUAL(v.passwordText, @"No password is set, so nobody can log in to this account.",
               "an account without any password");
    PASS_EQUAL(v.setPasswordTitle, @"Set Password...", "a password can be set");
    PASS(v.canSetPassword, "now");
    PASS(v.canClearPassword, "and it can be made to log in without one");
    PASS(!v.isAdministrator && v.canChangeAdministrator && v.administratorNote == nil,
         "it can become an administrator");
    PASS([v.membershipRows count] == 2, "both shared groups are offered");
    UGCheckRow *family = [v.membershipRows objectAtIndex:0];
    UGCheckRow *music = [v.membershipRows objectAtIndex:1];
    PASS([family.name isEqualToString:@"family"] && family.checked && family.enabled, "a member of family");
    PASS([music.name isEqualToString:@"music"] && !music.checked && music.enabled, "not of music");

    UGPaneInput *in = Input(d, [UGSelection userNamed:@"kid"], YES);
    in.systemGroupsOfUser = ^NSArray *(NSString *name) {
        return [name isEqualToString:@"kid"] ? @[ @"video", @"kid", @"family", @"audio", @"admin" ] : @[];
    };
    v = View(in);
    PASS_EQUAL([v.membershipRows valueForKey:@"title"],
               (@[ @"family", @"music", @"audio (from the system)", @"video (from the system)" ]),
               "the groups the system adds follow, sorted, without the directory's own groups");
    UGCheckRow *audio = [v.membershipRows objectAtIndex:2];
    PASS([audio.name isEqualToString:@"audio"] && audio.checked && !audio.enabled,
         "they are shown as memberships that cannot be changed here");

    v = View(Input(d, [UGSelection userNamed:@"jdoe"], YES));
    PASS_EQUAL(v.passwordText, @"This account has a password.", "a password is set");
    PASS_EQUAL(v.setPasswordTitle, @"Change Password...", "it can be changed");
    PASS(v.canClearPassword, "or cleared");
    END_SET("an account")

    START_SET("my account, the only administrator")
    UGPaneViewState *v = View(Input(d, nil, YES));
    PASS_EQUAL(v.userSubtitle, @"Administrator", "an administrator");
    PASS(!v.canRemove, "my own account cannot be deleted");
    PASS_EQUAL(v.passwordText, @"Logs in without a password.", "a passwordless account");
    PASS(!v.canClearPassword, "there is no password to clear");
    PASS(v.isAdministrator && !v.canChangeAdministrator, "the only administrator stays one");
    PASS_EQUAL(v.administratorNote, @"The computer needs at least one administrator.", "and says why");
    END_SET("my account, the only administrator")

    START_SET("two administrators")
    NSDictionary *users = @{
        @"admin": @{ @"uid": @5000, @"gid": @5000 },
        @"boss": @{ @"uid": @5001, @"gid": @5001, @"hasPassword": @YES }
    };
    NSDictionary *groups = @{ @"admin": @{ @"gid": @5000, @"members": @[ @"admin", @"boss" ] } };
    UGDirectory *two = [UGDirectory directoryWithUserRecords:users groupRecords:groups];
    UGPaneViewState *v = View(Input(two, [UGSelection userNamed:@"boss"], YES));
    PASS(v.isAdministrator && v.canChangeAdministrator, "one of two administrators can become standard");
    PASS(v.canRemove, "and can be deleted");
    v = View(Input(two, [UGSelection userNamed:@"admin"], YES));
    PASS(!v.canRemove, "the built-in admin account is never deleted");
    END_SET("two administrators")

    START_SET("someone else's built-in admin")
    UGPaneInput *in = Input(d, [UGSelection userNamed:@"admin"], YES);
    in.currentUserName = @"jdoe";
    UGPaneViewState *v = View(in);
    PASS(!v.canRemove, "dscli refuses to delete it, so the pane does not offer it");
    END_SET("someone else's built-in admin")

    START_SET("a group")
    UGPaneViewState *v = View(Input(d, [UGSelection groupNamed:@"family"], YES));
    PASS(v.detailKind == UGItemGroup, "group details");
    PASS_EQUAL(v.groupTitle, @"family", "its name");
    PASS_EQUAL(v.groupSubtitle, @"Group ID 5010", "its ID");
    PASS(v.canRemove && v.canAdd, "a shared group can be deleted");
    PASS_EQUAL([v.memberRows valueForKey:@"title"], (@[ @"Administrator", @"Jane Doe", @"Kid" ]),
               "every account is offered");
    PASS_EQUAL([v.memberRows valueForKey:@"checked"], (@[ @NO, @YES, @YES ]), "the members are checked");
    PASS_EQUAL([v.memberRows valueForKey:@"enabled"], (@[ @YES, @YES, @YES ]), "and can be changed");
    v = View(Input(d, [UGSelection groupNamed:@"family"], NO));
    PASS_EQUAL([v.memberRows valueForKey:@"enabled"], (@[ @NO, @NO, @NO ]), "not while locked");
    END_SET("a group")

    START_SET("login options")
    UGPaneInput *in = Input(d, [UGSelection loginOptions], YES);
    UGPaneViewState *v = View(in);
    PASS(v.detailKind == UGItemLoginOptions && v.selectedRow == 8, "the login options");
    PASS(!v.canRemove, "cannot be deleted");
    PASS_EQUAL(v.autoLoginText, @"The computer asks who logs in when it starts.", "no automatic login");
    PASS_EQUAL(v.noPasswordText,
               @"These accounts log in without a password: Administrator. Anyone at this computer can use them.",
               "which accounts need no password");
    in.autoLoginUserName = @"admin";
    v = View(in);
    PASS_EQUAL(v.autoLoginText,
               @"When the computer starts, it logs in \"Administrator\" without asking.",
               "automatic login");
    NSDictionary *users = @{ @"jdoe": @{ @"uid": @5001, @"gid": @5001, @"hasPassword": @YES } };
    in.directory = [UGDirectory directoryWithUserRecords:users groupRecords:nil];
    in.autoLoginUserName = nil;
    v = View(in);
    PASS_EQUAL(v.noPasswordText, @"Every account needs its password to log in.", "all have passwords");
    END_SET("login options")

    START_SET("busy and results")
    UGPaneInput *in = Input(d, [UGSelection userNamed:@"kid"], YES);
    in.busy = YES;
    UGPaneViewState *v = View(in);
    PASS(!v.canAdd && !v.canRemove && !v.canSetPassword && !v.canChangeAdministrator && !v.canToggleLock,
         "nothing starts while a change runs");
    PASS_EQUAL(v.statusText, @"Applying the change...", "the status says a change runs");
    PASS(!v.statusIsError, "not an error");
    in.busy = NO;
    in.message = @"dscli: User already exists";
    in.messageIsError = YES;
    v = View(in);
    PASS_EQUAL(v.statusText, @"dscli: User already exists", "the last error is shown");
    PASS(v.statusIsError && v.canAdd, "as an error, and the pane works again");
    END_SET("busy and results")

    [arp release];
    return 0;
}
