/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The one menu model of Menu (ARCHITECTURE.md section 3): every
 * protocol's menus become these values, the bar renders them, the
 * inspector reports them.  Immutable, so a value handed from one module to
 * another can never change under the receiver; copying returns self, and
 * the -nodeWith... methods return changed copies.  On-demand children
 * (childrenOnDemand) are filled by the D-Bus source as a menu opens. */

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

/* What a new value changes against the one shown (Q005, Q014). */
typedef NS_ENUM(NSInteger, MBMenuChange) {
    MBMenuChangeNone = 0,
    /* Only enabled and check states: patched into the shown menu. */
    MBMenuChangeStates,
    /* Titles, keys, items or submenus: the menu is built again. */
    MBMenuChangeStructure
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
/* The title of the submenu itself where the program gave it one of its
   own; nil: the item's title. */
@property (nonatomic, readonly, copy) NSString *submenuTitle;
/* PNG data a program sent: keys "image", "onStateImage",
   "mixedStateImage", "offStateImage" (Q129). */
@property (nonatomic, readonly, copy) NSDictionary *images;
/* The picture of an entry that has a file: an image file to show, or
   where there is none the file whose workspace icon to show (an
   application, a folder, a document).  Resolved when the menu is built
   (Q073), so an entry costs a path, not a picture.  nil: no picture. */
@property (nonatomic, readonly, copy) NSString *iconPath;
@property (nonatomic, readonly, copy) NSString *iconFile;
/* The program wants its key equivalent handled by Menu's grab (Q198). */
@property (nonatomic, readonly) BOOL shortcutViaMenu;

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

- (instancetype)nodeWithTitle:(NSString *)title;
- (instancetype)nodeWithChildren:(NSArray *)children;
- (instancetype)nodeWithEnabled:(BOOL)enabled state:(MBMenuState)state;
- (instancetype)nodeWithSubmenuTitle:(NSString *)submenuTitle images:(NSDictionary *)images
                     shortcutViaMenu:(BOOL)shortcutViaMenu;

/* The same item with the picture of an image file or of a file. */
- (instancetype)nodeWithIconPath:(NSString *)iconPath iconFile:(NSString *)iconFile;

- (BOOL)isSeparator;

/* Every field equal, tokens and children too. */
- (BOOL)isEqualToNode:(MBMenuNode *)other;

@end

/* What the menus `next` change against `shown` (arrays of top-level
   nodes): none, only states, or structure. */
MBMenuChange MBMenuDiff(NSArray *shown, NSArray *next);

/* root with the enabled and check states of `states`, a tree of the same
   shape (a program's state push, addressed by place, Q116); root itself
   where the shapes differ, as a full push follows then. */
MBMenuNode *MBMenuNodeWithStatesOf(MBMenuNode *root, MBMenuNode *states);

/* root with the states of flat [title, enabled, state] triples, matched by
   title at any depth: the protocol's answer to a validation
   (validateMenuStateForWindow:); state is AppKit's (1 on, -1 mixed). */
MBMenuNode *MBMenuNodeWithFlatStates(MBMenuNode *root, NSArray *triples);

/* AppKit's item state (1, 0, -1) as a model state and back. */
MBMenuState MBMenuStateFromAppKit(NSInteger state);
NSInteger MBMenuStateToAppKit(MBMenuState state);
