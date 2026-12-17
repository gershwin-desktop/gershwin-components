/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import "UGDirectory.h"

NSString *const UGAdminGroupName = @"admin";
NSString *const UGBuiltInAdminName = @"admin";

static BOOL UGBool(id value)
{
    return [value respondsToSelector:@selector(boolValue)] && [value boolValue];
}

static NSString *UGString(id value)
{
    return [value isKindOfClass:[NSString class]] ? value : nil;
}

@interface UGUser ()
@property (nonatomic, readwrite) NSString *name;
@property (nonatomic, readwrite) NSString *realName;
@property (nonatomic, readwrite) NSInteger uid;
@property (nonatomic, readwrite) NSInteger gid;
@property (nonatomic, readwrite) UGPasswordState passwordState;
@end

@implementation UGUser

- (NSString *)displayName
{
    return [_realName length] > 0 ? _realName : _name;
}

@end

@interface UGGroup ()
@property (nonatomic, readwrite) NSString *name;
@property (nonatomic, readwrite) NSInteger gid;
@property (nonatomic, readwrite) NSArray *members;
@end

@implementation UGGroup
@end

@implementation UGDirectory
{
    NSDictionary *_usersByName;
    NSDictionary *_groupsByName;
}

+ (instancetype)directoryWithUserRecords:(NSDictionary *)users
                            groupRecords:(NSDictionary *)groups
{
    return [[self alloc] initWithUserRecords:users groupRecords:groups];
}

- (instancetype)initWithUserRecords:(NSDictionary *)userRecords
                       groupRecords:(NSDictionary *)groupRecords
{
    if ((self = [super init])) {
        NSMutableDictionary *users = [NSMutableDictionary dictionary];
        for (id key in ([userRecords isKindOfClass:[NSDictionary class]] ? userRecords : nil)) {
            NSDictionary *record = [userRecords objectForKey:key];
            NSString *name = UGString(key);
            if (name == nil || ![record isKindOfClass:[NSDictionary class]]
                || ![[record objectForKey:@"uid"] respondsToSelector:@selector(integerValue)]) {
                continue;
            }
            UGUser *user = [[UGUser alloc] init];
            user.name = name;
            user.realName = UGString([record objectForKey:@"realName"]) ?: @"";
            user.uid = [[record objectForKey:@"uid"] integerValue];
            user.gid = [[record objectForKey:@"gid"] integerValue];
            if (UGBool([record objectForKey:@"noPassword"])) {
                user.passwordState = UGPasswordNone;
            } else if ([record objectForKey:@"passwordHash"] != nil
                       || UGBool([record objectForKey:@"hasPassword"])) {
                user.passwordState = UGPasswordSet;
            } else {
                user.passwordState = UGPasswordMissing;
            }
            [users setObject:user forKey:name];
        }

        NSMutableDictionary *groups = [NSMutableDictionary dictionary];
        for (id key in ([groupRecords isKindOfClass:[NSDictionary class]] ? groupRecords : nil)) {
            NSDictionary *record = [groupRecords objectForKey:key];
            NSString *name = UGString(key);
            if (name == nil || ![record isKindOfClass:[NSDictionary class]]) {
                continue;
            }
            NSMutableArray *members = [NSMutableArray array];
            id list = [record objectForKey:@"members"];
            for (id member in ([list isKindOfClass:[NSArray class]] ? list : nil)) {
                if (UGString(member) != nil && ![members containsObject:member]) {
                    [members addObject:member];
                }
            }
            UGGroup *group = [[UGGroup alloc] init];
            group.name = name;
            group.gid = [[record objectForKey:@"gid"] integerValue];
            group.members = members;
            [groups setObject:group forKey:name];
        }

        _usersByName = users;
        _groupsByName = groups;
        _users = [[users allValues] sortedArrayUsingComparator:^NSComparisonResult(UGUser *a, UGUser *b) {
            NSComparisonResult r = [a.displayName caseInsensitiveCompare:b.displayName];
            return r != NSOrderedSame ? r : [a.name compare:b.name];
        }];
        _groups = [[groups allValues] sortedArrayUsingComparator:^NSComparisonResult(UGGroup *a, UGGroup *b) {
            return [a.name compare:b.name];
        }];
        NSMutableArray *shared = [NSMutableArray array];
        for (UGGroup *group in _groups) {
            if (![group.name isEqualToString:UGAdminGroupName] && ![self isPrivateGroup:group]) {
                [shared addObject:group];
            }
        }
        _sharedGroups = shared;
    }
    return self;
}

- (UGUser *)userNamed:(NSString *)name
{
    return name ? [_usersByName objectForKey:name] : nil;
}

- (UGGroup *)groupNamed:(NSString *)name
{
    return name ? [_groupsByName objectForKey:name] : nil;
}

- (BOOL)isAdministrator:(UGUser *)user
{
    return user != nil && [[[self groupNamed:UGAdminGroupName] members] containsObject:user.name];
}

- (NSUInteger)administratorCount
{
    NSUInteger count = 0;
    for (UGUser *user in _users) {
        if ([self isAdministrator:user]) {
            count++;
        }
    }
    return count;
}

- (NSArray *)sharedGroupsOfUser:(UGUser *)user
{
    NSMutableArray *result = [NSMutableArray array];
    for (UGGroup *group in _sharedGroups) {
        if ([group.members containsObject:user.name]) {
            [result addObject:group];
        }
    }
    return result;
}

- (BOOL)isPrivateGroup:(UGGroup *)group
{
    UGUser *owner = [self userNamed:group.name];
    return owner != nil && owner.gid == group.gid;
}

@end
