/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import "UGAccountRules.h"
#import "UGDirectory.h"

/* What useradd and the BSD tools accept everywhere, and what fits utmp. */
static const NSUInteger UGMaxNameLength = 32;

NSString *UGLocalized(NSString *key)
{
    return NSLocalizedStringFromTableInBundle(key, nil, [NSBundle bundleForClass:[UGAccountRules class]], nil);
}

static BOOL UGIsLowercaseLetter(unichar c)
{
    return c >= 'a' && c <= 'z';
}

static BOOL UGIsDigit(unichar c)
{
    return c >= '0' && c <= '9';
}

@implementation UGAccountRules

+ (NSString *)userNameForRealName:(NSString *)realName
{
    /* Decomposed, an accented letter is its base letter plus a combining
       mark, so keeping only ASCII drops the accent and keeps the letter. */
    NSString *plain = [[realName lowercaseString] decomposedStringWithCanonicalMapping];
    NSMutableString *name = [NSMutableString string];
    for (NSUInteger i = 0; i < [plain length] && [name length] < UGMaxNameLength; i++) {
        unichar c = [plain characterAtIndex:i];
        if (UGIsLowercaseLetter(c) || (UGIsDigit(c) && [name length] > 0)) {
            [name appendFormat:@"%C", c];
        }
    }
    return name;
}

+ (NSString *)errorForNewName:(NSString *)name
                  inDirectory:(UGDirectory *)directory
                systemHasName:(BOOL (^)(NSString *))systemHasName
                      formKey:(NSString *)formKey
                    lengthKey:(NSString *)lengthKey
                     emptyKey:(NSString *)emptyKey
{
    if ([name length] == 0) {
        return UGLocalized(emptyKey);
    }
    if ([name length] > UGMaxNameLength) {
        return UGLocalized(lengthKey);
    }
    for (NSUInteger i = 0; i < [name length]; i++) {
        unichar c = [name characterAtIndex:i];
        BOOL ok = UGIsLowercaseLetter(c)
            || (i > 0 && (UGIsDigit(c) || c == '_' || c == '-'));
        if (!ok) {
            return UGLocalized(formKey);
        }
    }
    if ([directory userNamed:name] != nil || [directory groupNamed:name] != nil) {
        return [NSString stringWithFormat:UGLocalized(@"There already is an account or group named \"%@\"."), name];
    }
    if (systemHasName != nil && systemHasName(name)) {
        return [NSString stringWithFormat:UGLocalized(@"The system already uses the name \"%@\"."), name];
    }
    return nil;
}

+ (NSString *)errorForNewUserName:(NSString *)name
                      inDirectory:(UGDirectory *)directory
                    systemHasName:(BOOL (^)(NSString *))systemHasName
{
    return [self errorForNewName:name inDirectory:directory systemHasName:systemHasName
        formKey:@"A user name starts with a lowercase letter and has only lowercase letters, digits, \"_\" and \"-\"."
      lengthKey:@"A user name has at most 32 characters."
       emptyKey:@"Enter a user name."];
}

+ (NSString *)errorForNewGroupName:(NSString *)name
                       inDirectory:(UGDirectory *)directory
                     systemHasName:(BOOL (^)(NSString *))systemHasName
{
    return [self errorForNewName:name inDirectory:directory systemHasName:systemHasName
        formKey:@"A group name starts with a lowercase letter and has only lowercase letters, digits, \"_\" and \"-\"."
      lengthKey:@"A group name has at most 32 characters."
       emptyKey:@"Enter a group name."];
}

+ (NSString *)errorForPassword:(NSString *)password verification:(NSString *)verification
{
    if ([password length] == 0) {
        return UGLocalized(@"Enter a password, or choose to log in without one.");
    }
    if (![password isEqualToString:verification]) {
        return UGLocalized(@"The two passwords are not the same.");
    }
    /* dscli --no-prompt reads one line from standard input. */
    if ([password rangeOfCharacterFromSet:[NSCharacterSet newlineCharacterSet]].location != NSNotFound) {
        return UGLocalized(@"A password cannot contain a line break.");
    }
    return nil;
}

@end

@implementation UGDirectoryCommands

+ (NSArray *)addUser:(NSString *)name realName:(NSString *)realName administrator:(BOOL)admin
{
    NSMutableArray *args = [NSMutableArray arrayWithObjects:@"user", @"add", name, nil];
    if ([realName length] > 0) {
        [args addObjectsFromArray:@[ @"--realname", realName ]];
    }
    if (admin) {
        [args addObject:@"--admin"];
    }
    return args;
}

+ (NSArray *)deleteUser:(NSString *)name removeHome:(BOOL)removeHome
{
    NSArray *args = @[ @"user", @"delete", name ];
    return removeHome ? [args arrayByAddingObject:@"--remove-home"] : args;
}

+ (NSArray *)setRealName:(NSString *)realName ofUser:(NSString *)name
{
    return @[ @"user", @"edit", name, @"--realname", realName ];
}

+ (NSArray *)setPasswordOfUser:(NSString *)name
{
    return @[ @"user", @"passwd", name, @"--no-prompt" ];
}

+ (NSArray *)clearPasswordOfUser:(NSString *)name
{
    return @[ @"user", @"passwd", name, @"--clear" ];
}

+ (NSArray *)addGroup:(NSString *)name
{
    return @[ @"group", @"add", name ];
}

+ (NSArray *)deleteGroup:(NSString *)name
{
    return @[ @"group", @"delete", name ];
}

+ (NSArray *)addMember:(NSString *)user toGroup:(NSString *)group
{
    return @[ @"group", @"addmember", group, user ];
}

+ (NSArray *)removeMember:(NSString *)user fromGroup:(NSString *)group
{
    return @[ @"group", @"removemember", group, user ];
}

@end
