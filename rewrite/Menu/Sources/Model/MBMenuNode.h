/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The one menu model of MenuNext (ARCHITECTURE.md section 3): every
 * protocol's menus become these values, the bar renders them, the
 * inspector reports them.  Immutable, so a value handed from one module to
 * another can never change under the receiver; copying returns self.
 * Slice S2 needs only what the system menu and the added application menu
 * carry; images, state images and on-demand children come with the
 * sources that send them. */

typedef NS_ENUM(NSInteger, MBMenuRole) {
    MBMenuRoleItem = 0,
    MBMenuRoleSeparator,
    MBMenuRoleSubmenu,
    /* The menu at the bar's left with the system's commands. */
    MBMenuRoleSystemMenu,
    /* The menu named after the program. */
    MBMenuRoleApplicationMenu,
    MBMenuRoleQuit
};

typedef NS_ENUM(NSInteger, MBMenuState) {
    MBMenuStateOff = 0,
    MBMenuStateOn,
    MBMenuStateMixed
};

@interface MBMenuNode : NSObject <NSCopying>

@property (nonatomic, readonly, copy) NSString *title;
@property (nonatomic, readonly) MBMenuRole role;
@property (nonatomic, readonly, copy) NSString *keyEquivalent;
/* AppKit's modifier mask. */
@property (nonatomic, readonly) NSUInteger modifiers;
@property (nonatomic, readonly) BOOL enabled;
@property (nonatomic, readonly) MBMenuState state;
/* nil for a leaf, an array (maybe empty) for a submenu. */
@property (nonatomic, readonly, copy) NSArray *children;
/* How the item's owner finds it again when it is chosen (a source's
   token, a path, a command name); opaque to everyone else. */
@property (nonatomic, readonly, strong) id token;

+ (instancetype)separator;
+ (instancetype)itemWithTitle:(NSString *)title token:(id)token;
+ (instancetype)itemWithTitle:(NSString *)title role:(MBMenuRole)role
                keyEquivalent:(NSString *)key modifiers:(NSUInteger)modifiers
                      enabled:(BOOL)enabled token:(id)token;
+ (instancetype)submenuWithTitle:(NSString *)title role:(MBMenuRole)role
                        children:(NSArray *)children token:(id)token;
/* The full form; the others call it. */
- (instancetype)initWithTitle:(NSString *)title role:(MBMenuRole)role
                keyEquivalent:(NSString *)key modifiers:(NSUInteger)modifiers
                      enabled:(BOOL)enabled state:(MBMenuState)state
                     children:(NSArray *)children token:(id)token;

- (BOOL)isSeparator;

@end
