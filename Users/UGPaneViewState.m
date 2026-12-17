/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import "UGPaneViewState.h"
#import "UGDirectory.h"
#import "UGAccountRules.h"

@interface UGSelection ()
@property (nonatomic, readwrite) UGItemKind kind;
@property (nonatomic, readwrite, copy) NSString *name;
@end

@implementation UGSelection

+ (instancetype)selectionWithKind:(UGItemKind)kind name:(NSString *)name
{
    UGSelection *selection = [[self alloc] init];
    selection.kind = kind;
    selection.name = name;
    return selection;
}

+ (instancetype)userNamed:(NSString *)name
{
    return [self selectionWithKind:UGItemUser name:name];
}

+ (instancetype)groupNamed:(NSString *)name
{
    return [self selectionWithKind:UGItemGroup name:name];
}

+ (instancetype)loginOptions
{
    return [self selectionWithKind:UGItemLoginOptions name:nil];
}

- (id)copyWithZone:(NSZone *)zone
{
    return self;
}

- (BOOL)isEqual:(id)other
{
    if (![other isKindOfClass:[UGSelection class]]) {
        return NO;
    }
    UGSelection *o = other;
    return o.kind == _kind && (o.name == _name || [o.name isEqualToString:_name]);
}

- (NSUInteger)hash
{
    return (NSUInteger)_kind ^ [_name hash];
}

@end

@interface UGListRow ()
@property (nonatomic, readwrite) BOOL isHeader;
@property (nonatomic, readwrite) UGSelection *item;
@property (nonatomic, readwrite, copy) NSString *title;
@property (nonatomic, readwrite, copy) NSString *detail;
@end

@implementation UGListRow

+ (instancetype)header:(NSString *)title
{
    UGListRow *row = [[self alloc] init];
    row.isHeader = YES;
    row.title = title;
    return row;
}

+ (instancetype)rowForItem:(UGSelection *)item title:(NSString *)title detail:(NSString *)detail
{
    UGListRow *row = [[self alloc] init];
    row.item = item;
    row.title = title;
    row.detail = detail;
    return row;
}

@end

@interface UGCheckRow ()
@property (nonatomic, readwrite, copy) NSString *name;
@property (nonatomic, readwrite, copy) NSString *title;
@property (nonatomic, readwrite) BOOL checked;
@property (nonatomic, readwrite) BOOL enabled;
@end

@implementation UGCheckRow

+ (instancetype)rowNamed:(NSString *)name title:(NSString *)title checked:(BOOL)checked enabled:(BOOL)enabled
{
    UGCheckRow *row = [[self alloc] init];
    row.name = name;
    row.title = title;
    row.checked = checked;
    row.enabled = enabled;
    return row;
}

@end

@implementation UGPaneInput
@end

@implementation UGPaneViewState

+ (instancetype)viewStateWithInput:(UGPaneInput *)input
{
    return [[self alloc] initWithInput:input];
}

- (instancetype)initWithInput:(UGPaneInput *)input
{
    if ((self = [super init])) {
        [self computeWithInput:input];
    }
    return self;
}

- (NSString *)roleOfUser:(UGUser *)user inDirectory:(UGDirectory *)directory
{
    return [directory isAdministrator:user] ? UGLocalized(@"Administrator") : UGLocalized(@"Standard");
}

- (NSArray *)rowsForDirectory:(UGDirectory *)directory currentUser:(UGUser *)me
{
    NSMutableArray *rows = [NSMutableArray array];
    if (me != nil) {
        [rows addObject:[UGListRow header:UGLocalized(@"My Account")]];
        [rows addObject:[UGListRow rowForItem:[UGSelection userNamed:me.name]
                                        title:me.displayName
                                       detail:[self roleOfUser:me inDirectory:directory]]];
    }
    NSMutableArray *others = [NSMutableArray array];
    for (UGUser *user in directory.users) {
        if (user != me) {
            [others addObject:[UGListRow rowForItem:[UGSelection userNamed:user.name]
                                              title:user.displayName
                                             detail:[self roleOfUser:user inDirectory:directory]]];
        }
    }
    if ([others count] > 0) {
        [rows addObject:[UGListRow header:UGLocalized(me != nil ? @"Other Accounts" : @"Accounts")]];
        [rows addObjectsFromArray:others];
    }
    if ([directory.sharedGroups count] > 0) {
        [rows addObject:[UGListRow header:UGLocalized(@"Groups")]];
        for (UGGroup *group in directory.sharedGroups) {
            NSUInteger count = [group.members count];
            NSString *detail = count == 0 ? UGLocalized(@"No members")
                : count == 1 ? UGLocalized(@"1 member")
                : [NSString stringWithFormat:UGLocalized(@"%lu members"), (unsigned long)count];
            [rows addObject:[UGListRow rowForItem:[UGSelection groupNamed:group.name]
                                            title:group.name
                                           detail:detail]];
        }
    }
    [rows addObject:[UGListRow rowForItem:[UGSelection loginOptions]
                                    title:UGLocalized(@"Login Options")
                                   detail:nil]];
    return rows;
}

- (void)computeWithInput:(UGPaneInput *)input
{
    UGDirectory *directory = input.directory;
    _unlocked = input.unlocked;
    _canToggleLock = !input.busy;
    _lockText = UGLocalized(_unlocked
        ? @"Click the lock to prevent further changes."
        : @"Click the lock and authenticate as an administrator to make changes.");
    _selectedRow = -1;
    _rows = @[];
    _membershipRows = @[];
    _memberRows = @[];

    if (input.busy) {
        _statusText = UGLocalized(@"Applying the change...");
    } else if (directory == nil) {
        _statusText = input.directoryError;
        _statusIsError = YES;
    } else {
        _statusText = input.message;
        _statusIsError = input.messageIsError;
    }
    if (directory == nil) {
        _detailKind = UGItemNone;
        return;
    }

    BOOL editable = _unlocked && !input.busy;
    UGUser *me = [directory userNamed:input.currentUserName];
    _rows = [self rowsForDirectory:directory currentUser:me];

    for (NSUInteger i = 0; i < [_rows count]; i++) {
        if ([[(UGListRow *)[_rows objectAtIndex:i] item] isEqual:input.selection]) {
            _selectedRow = (NSInteger)i;
            break;
        }
    }
    if (_selectedRow < 0) {
        /* The first account: mine when I have one, it comes first. */
        for (NSUInteger i = 0; i < [_rows count]; i++) {
            UGListRow *row = [_rows objectAtIndex:i];
            if (!row.isHeader) {
                _selectedRow = (NSInteger)i;
                break;
            }
        }
    }
    _selection = [(UGListRow *)[_rows objectAtIndex:(NSUInteger)_selectedRow] item];
    _detailKind = _selection.kind;
    _canAdd = editable;

    if (_detailKind == UGItemUser) {
        [self computeUser:[directory userNamed:_selection.name] directory:directory me:me editable:editable
            systemGroups:input.systemGroupsOfUser];
    } else if (_detailKind == UGItemGroup) {
        [self computeGroup:[directory groupNamed:_selection.name] directory:directory editable:editable];
    } else {
        [self computeLoginOptionsWithDirectory:directory autoLoginUser:input.autoLoginUserName];
    }
}

- (void)computeUser:(UGUser *)user directory:(UGDirectory *)directory me:(UGUser *)me editable:(BOOL)editable
       systemGroups:(NSArray *(^)(NSString *))systemGroupsOfUser
{
    BOOL admin = [directory isAdministrator:user];
    _userTitle = user.displayName;
    _userSubtitle = UGLocalized(admin ? @"Administrator" : @"Standard account");
    _userName = user.name;
    _realName = user.realName;
    _canEditRealName = editable;
    /* dscli refuses to delete the built-in admin; deleting myself would
       pull the account out from under the running session. */
    _canRemove = editable && user != me && ![user.name isEqualToString:UGBuiltInAdminName];

    switch (user.passwordState) {
    case UGPasswordSet:
        _passwordText = UGLocalized(@"This account has a password.");
        _setPasswordTitle = UGLocalized(@"Change Password...");
        break;
    case UGPasswordNone:
        _passwordText = UGLocalized(@"Logs in without a password.");
        _setPasswordTitle = UGLocalized(@"Set Password...");
        break;
    case UGPasswordMissing:
        _passwordText = UGLocalized(@"No password is set, so nobody can log in to this account.");
        _setPasswordTitle = UGLocalized(@"Set Password...");
        break;
    }
    _canSetPassword = editable;
    _canClearPassword = editable && user.passwordState != UGPasswordNone;

    _isAdministrator = admin;
    if (admin && [directory administratorCount] <= 1) {
        _administratorNote = UGLocalized(@"The computer needs at least one administrator.");
    }
    _canChangeAdministrator = editable && _administratorNote == nil;

    NSMutableArray *rows = [NSMutableArray array];
    for (UGGroup *group in directory.sharedGroups) {
        [rows addObject:[UGCheckRow rowNamed:group.name
                                       title:group.name
                                     checked:[group.members containsObject:user.name]
                                     enabled:editable]];
    }
    /* The directory's groups are above or set by the administrator box. */
    NSMutableArray *extra = [NSMutableArray array];
    for (NSString *name in (systemGroupsOfUser ? systemGroupsOfUser(user.name) : nil)) {
        if ([directory groupNamed:name] == nil && ![extra containsObject:name]) {
            [extra addObject:name];
        }
    }
    for (NSString *name in [extra sortedArrayUsingSelector:@selector(compare:)]) {
        [rows addObject:[UGCheckRow rowNamed:name
                                       title:[NSString stringWithFormat:UGLocalized(@"%@ (from the system)"), name]
                                     checked:YES
                                     enabled:NO]];
    }
    _membershipRows = rows;
}

- (void)computeGroup:(UGGroup *)group directory:(UGDirectory *)directory editable:(BOOL)editable
{
    _groupTitle = group.name;
    _groupSubtitle = [NSString stringWithFormat:UGLocalized(@"Group ID %ld"), (long)group.gid];
    _canRemove = editable;
    NSMutableArray *rows = [NSMutableArray array];
    for (UGUser *user in directory.users) {
        [rows addObject:[UGCheckRow rowNamed:user.name
                                       title:user.displayName
                                     checked:[group.members containsObject:user.name]
                                     enabled:editable]];
    }
    _memberRows = rows;
}

- (void)computeLoginOptionsWithDirectory:(UGDirectory *)directory autoLoginUser:(NSString *)autoLoginUser
{
    UGUser *automatic = [directory userNamed:autoLoginUser];
    if (autoLoginUser == nil) {
        _autoLoginText = UGLocalized(@"The computer asks who logs in when it starts.");
    } else {
        _autoLoginText = [NSString stringWithFormat:
            UGLocalized(@"When the computer starts, it logs in \"%@\" without asking."),
            automatic ? automatic.displayName : autoLoginUser];
    }
    NSMutableArray *open = [NSMutableArray array];
    for (UGUser *user in directory.users) {
        if (user.passwordState == UGPasswordNone) {
            [open addObject:user.displayName];
        }
    }
    _noPasswordText = [open count] == 0
        ? UGLocalized(@"Every account needs its password to log in.")
        : [NSString stringWithFormat:
            UGLocalized(@"These accounts log in without a password: %@. Anyone at this computer can use them."),
            [open componentsJoinedByString:@", "]];
}

@end
