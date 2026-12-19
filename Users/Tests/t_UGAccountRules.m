/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/* Reading the directory records, the names and passwords the pane accepts,
   and the dscli arguments of every change. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "UGDirectory.h"
#import "UGAccountRules.h"

static UGDirectory *Sample(void)
{
    NSDictionary *users = @{
        @"admin": @{ @"username": @"admin", @"uid": @5000, @"gid": @5000,
                     @"realName": @"Administrator", @"noPassword": @YES },
        @"jdoe": @{ @"username": @"jdoe", @"uid": @5001, @"gid": @5001,
                    @"realName": @"Jane Doe", @"hasPassword": @YES },
        @"kid": @{ @"username": @"kid", @"uid": @5002, @"gid": @5002 },
        @"old": @{ @"username": @"old", @"uid": @5003, @"gid": @5003,
                   @"passwordHash": @"$6$salt$hash" },
        @"broken": @"not a record"
    };
    NSDictionary *groups = @{
        @"admin": @{ @"groupname": @"admin", @"gid": @5000, @"members": @[ @"admin", @"jdoe" ] },
        @"jdoe": @{ @"groupname": @"jdoe", @"gid": @5001, @"members": @[ @"jdoe" ] },
        @"kid": @{ @"groupname": @"kid", @"gid": @5002, @"members": @[ @"kid" ] },
        @"family": @{ @"groupname": @"family", @"gid": @5010,
                      @"members": @[ @"jdoe", @"kid", @"jdoe" ] },
        @"music": @{ @"groupname": @"music", @"gid": @5011 }
    };
    return [UGDirectory directoryWithUserRecords:users groupRecords:groups];
}

static BOOL (^SystemNames)(NSString *) = ^BOOL(NSString *name) {
    return [name isEqualToString:@"root"] || [name isEqualToString:@"wheel"];
};

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];

    START_SET("directory")
    UGDirectory *d = Sample();
    PASS([[d users] count] == 4, "malformed records are skipped");
    PASS_EQUAL([[d users] valueForKey:@"name"], (@[ @"admin", @"jdoe", @"kid", @"old" ]),
               "accounts are sorted by display name");
    PASS_EQUAL([[d userNamed:@"kid"] displayName], @"kid", "an account without a real name shows its name");
    PASS([[d userNamed:@"admin"] passwordState] == UGPasswordNone, "noPassword: logs in without one");
    PASS([[d userNamed:@"jdoe"] passwordState] == UGPasswordSet, "hasPassword: has one");
    PASS([[d userNamed:@"old"] passwordState] == UGPasswordSet, "a stored hash: has one");
    PASS([[d userNamed:@"kid"] passwordState] == UGPasswordMissing, "neither: cannot log in");
    PASS([d isAdministrator:[d userNamed:@"jdoe"]] && ![d isAdministrator:[d userNamed:@"kid"]],
         "administrators are the admin group's members");
    PASS([d administratorCount] == 2, "two administrators");
    PASS_EQUAL([[d sharedGroups] valueForKey:@"name"], (@[ @"family", @"music" ]),
               "neither admin nor an account's own group is a shared group");
    PASS_EQUAL([[d groupNamed:@"family"] members], (@[ @"jdoe", @"kid" ]), "members are listed once");
    PASS_EQUAL([[d groupNamed:@"music"] members], (@[]), "a group without members has none");
    PASS_EQUAL([[d sharedGroupsOfUser:[d userNamed:@"kid"]] valueForKey:@"name"], (@[ @"family" ]),
               "the groups of an account");
    UGDirectory *empty = [UGDirectory directoryWithUserRecords:nil groupRecords:(id)@"junk"];
    PASS([[empty users] count] == 0 && [[empty groups] count] == 0, "unreadable records give an empty directory");
    END_SET("directory")

    START_SET("suggested user names")
    PASS_EQUAL([UGAccountRules userNameForRealName:@"Jane Doe"], @"janedoe", "letters, lowercased");
    PASS_EQUAL([UGAccountRules userNameForRealName:@"Jörg Müller-Schmidt 2"], @"jorgmullerschmidt2",
               "accents dropped, punctuation left out");
    PASS_EQUAL([UGAccountRules userNameForRealName:@"42 Zaphod"], @"zaphod", "a name starts with a letter");
    PASS_EQUAL([UGAccountRules userNameForRealName:@"山田"], @"", "no letters to use: nothing suggested");
    PASS([[UGAccountRules userNameForRealName:@"Abcdefghij Klmnopqrst Uvwxyzabcd Efghij"] length] == 32,
         "at most 32 characters");
    END_SET("suggested user names")

    START_SET("new names")
    UGDirectory *d = Sample();
    PASS([UGAccountRules errorForNewUserName:@"anna" inDirectory:d systemHasName:SystemNames] == nil,
         "a free name is accepted");
    PASS([UGAccountRules errorForNewUserName:@"a_b-9" inDirectory:d systemHasName:nil] == nil,
         "digits, underscore and hyphen after the first letter");
    PASS_EQUAL([UGAccountRules errorForNewUserName:@"" inDirectory:d systemHasName:nil],
               @"Enter a user name.", "a name is needed");
    PASS_EQUAL([UGAccountRules errorForNewUserName:@"Anna" inDirectory:d systemHasName:nil],
               @"A user name starts with a lowercase letter and has only lowercase letters, digits, \"_\" and \"-\".",
               "uppercase is refused");
    PASS([UGAccountRules errorForNewUserName:@"9lives" inDirectory:d systemHasName:nil] != nil,
         "a leading digit is refused");
    PASS([UGAccountRules errorForNewUserName:@"an na" inDirectory:d systemHasName:nil] != nil,
         "a space is refused");
    PASS_EQUAL([UGAccountRules errorForNewUserName:@"abcdefghijabcdefghijabcdefghijabc" inDirectory:d systemHasName:nil],
               @"A user name has at most 32 characters.", "33 characters are too many");
    PASS_EQUAL([UGAccountRules errorForNewUserName:@"jdoe" inDirectory:d systemHasName:nil],
               @"There already is an account or group named \"jdoe\".", "an existing account");
    PASS_EQUAL([UGAccountRules errorForNewUserName:@"family" inDirectory:d systemHasName:nil],
               @"There already is an account or group named \"family\".",
               "an existing group: dscli would put the account into it");
    PASS_EQUAL([UGAccountRules errorForNewUserName:@"root" inDirectory:d systemHasName:SystemNames],
               @"The system already uses the name \"root\".", "a system account");
    PASS([UGAccountRules errorForNewGroupName:@"band" inDirectory:d systemHasName:SystemNames] == nil,
         "a free group name");
    PASS_EQUAL([UGAccountRules errorForNewGroupName:@"Band" inDirectory:d systemHasName:nil],
               @"A group name starts with a lowercase letter and has only lowercase letters, digits, \"_\" and \"-\".",
               "group names follow the same rules");
    PASS_EQUAL([UGAccountRules errorForNewGroupName:@"kid" inDirectory:d systemHasName:nil],
               @"There already is an account or group named \"kid\".", "an account's name");
    PASS_EQUAL([UGAccountRules errorForNewGroupName:@"wheel" inDirectory:d systemHasName:SystemNames],
               @"The system already uses the name \"wheel\".", "a system group");
    END_SET("new names")

    START_SET("passwords")
    PASS([UGAccountRules errorForPassword:@"secret" verification:@"secret"] == nil, "matching passwords");
    PASS_EQUAL([UGAccountRules errorForPassword:@"" verification:@""],
               @"Enter a password, or choose to log in without one.", "an empty password is not one");
    PASS_EQUAL([UGAccountRules errorForPassword:@"secret" verification:@"secrte"],
               @"The two passwords are not the same.", "a typo is caught");
    PASS_EQUAL([UGAccountRules errorForPassword:@"two\nlines" verification:@"two\nlines"],
               @"A password cannot contain a line break.", "dscli reads one line");
    END_SET("passwords")

    START_SET("dscli arguments")
    PASS_EQUAL([UGDirectoryCommands addUser:@"anna" realName:@"Anna Berg" administrator:NO],
               (@[ @"user", @"add", @"anna", @"--realname", @"Anna Berg" ]), "a standard account");
    PASS_EQUAL([UGDirectoryCommands addUser:@"anna" realName:@"" administrator:YES],
               (@[ @"user", @"add", @"anna", @"--admin" ]), "an administrator without a real name");
    PASS_EQUAL([UGDirectoryCommands deleteUser:@"anna" removeHome:NO],
               (@[ @"user", @"delete", @"anna" ]), "delete, keeping the home folder");
    PASS_EQUAL([UGDirectoryCommands deleteUser:@"anna" removeHome:YES],
               (@[ @"user", @"delete", @"anna", @"--remove-home" ]), "delete with the home folder");
    PASS_EQUAL([UGDirectoryCommands setRealName:@"Anna B." ofUser:@"anna"],
               (@[ @"user", @"edit", @"anna", @"--realname", @"Anna B." ]), "the real name");
    PASS_EQUAL([UGDirectoryCommands setPasswordOfUser:@"anna"],
               (@[ @"user", @"passwd", @"anna", @"--no-prompt" ]), "the password comes on standard input");
    PASS_EQUAL([UGDirectoryCommands clearPasswordOfUser:@"anna"],
               (@[ @"user", @"passwd", @"anna", @"--clear" ]), "clearing the password");
    PASS_EQUAL([UGDirectoryCommands addGroup:@"band"], (@[ @"group", @"add", @"band" ]), "a group");
    PASS_EQUAL([UGDirectoryCommands deleteGroup:@"band"], (@[ @"group", @"delete", @"band" ]), "no group");
    PASS_EQUAL([UGDirectoryCommands addMember:@"anna" toGroup:@"band"],
               (@[ @"group", @"addmember", @"band", @"anna" ]), "a member");
    PASS_EQUAL([UGDirectoryCommands removeMember:@"anna" fromGroup:@"band"],
               (@[ @"group", @"removemember", @"band", @"anna" ]), "no member");
    END_SET("dscli arguments")

    [arp release];
    return 0;
}
