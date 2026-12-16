/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBMenuNode.h"

@implementation MBMenuNode

- (instancetype)initWithTitle:(NSString *)title role:(MBMenuRole)role
                keyEquivalent:(NSString *)key modifiers:(NSUInteger)modifiers
                      enabled:(BOOL)enabled state:(MBMenuState)state
                     children:(NSArray *)children token:(id)token
{
    self = [super init];
    if (self) {
        _title = [title copy] ?: @"";
        _role = role;
        _keyEquivalent = [key copy] ?: @"";
        _modifiers = modifiers;
        _enabled = enabled;
        _state = state;
        _children = [children copy];
        _token = token;
    }
    return self;
}

+ (instancetype)separator
{
    return [[self alloc] initWithTitle:@"" role:MBMenuRoleSeparator keyEquivalent:nil
                             modifiers:0 enabled:NO state:MBMenuStateOff children:nil
                                 token:nil];
}

+ (instancetype)itemWithTitle:(NSString *)title token:(id)token
{
    return [self itemWithTitle:title role:MBMenuRoleItem keyEquivalent:nil modifiers:0
                       enabled:YES token:token];
}

+ (instancetype)itemWithTitle:(NSString *)title role:(MBMenuRole)role
                keyEquivalent:(NSString *)key modifiers:(NSUInteger)modifiers
                      enabled:(BOOL)enabled token:(id)token
{
    return [[self alloc] initWithTitle:title role:role keyEquivalent:key modifiers:modifiers
                               enabled:enabled state:MBMenuStateOff children:nil token:token];
}

+ (instancetype)submenuWithTitle:(NSString *)title role:(MBMenuRole)role
                        children:(NSArray *)children token:(id)token
{
    return [[self alloc] initWithTitle:title role:role keyEquivalent:nil modifiers:0
                               enabled:YES state:MBMenuStateOff
                              children:children ?: @[] token:token];
}

- (id)copyWithZone:(NSZone *)zone
{
    (void)zone;
    return self;
}

- (BOOL)isSeparator
{
    return _role == MBMenuRoleSeparator;
}

- (NSString *)description
{
    if ([self isSeparator]) {
        return @"-";
    }
    if (_children != nil) {
        return [NSString stringWithFormat:@"%@ %@", _title, _children];
    }
    return _title;
}

@end
