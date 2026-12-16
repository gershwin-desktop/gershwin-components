/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SBStatusItemPrivate.h"
#import <GNUstepGUI/GSTheme.h>
#import <objc/runtime.h>

NSString *const SBStatusBarDidChangeNotification = @"SBStatusBarDidChangeNotification";
NSString *const SBStatusItemPopUpMenuNotification = @"SBStatusItemPopUpMenuNotification";
NSString *const SBStatusItemMenuKey = @"menu";
NSString *const SBStatusItemVisibleKeyPrefix = @"StatusItem Visible ";
NSString *const SBStatusItemPositionKeyPrefix = @"StatusItem Position ";

static NSString *SBNameScope;
static NSMutableDictionary *SBNamesMade;

static SBStatusBar *SBSharedBar(void)
{
    static SBStatusBar *bar;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        bar = [[SBStatusBar alloc] init];
    });
    return bar;
}

static id SBSystemStatusBar(id self, SEL _cmd)
{
    (void)self;
    (void)_cmd;
    return SBSharedBar();
}

@implementation SBStatusBar
{
    NSMutableArray *_list;
}

/* The toolkit's +systemStatusBar answers nil, which programs take as "no
   status bar here"; once this library is loaded it answers with the
   session's bar instead.  Replaced at load, before any program code can
   ask, rather than by a category, whose order against the toolkit's own
   method no one promises. */
+ (void)load
{
    Class meta = object_getClass([NSStatusBar class]);
    Method method = class_getClassMethod([NSStatusBar class], @selector(systemStatusBar));
    class_replaceMethod(meta, @selector(systemStatusBar), (IMP)SBSystemStatusBar,
                        method != NULL ? method_getTypeEncoding(method) : "@@:");
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _list = [NSMutableArray array];
    }
    return self;
}

- (NSArray *)items
{
    return [_list copy];
}

- (BOOL)isVertical
{
    return NO;
}

/* The bar is Menu's bar, so it is as thick as the theme draws a menu
   bar. */
- (CGFloat)thickness
{
    CGFloat height = [[GSTheme theme] menuBarHeight];
    return height > 0.0 ? height : 22.0;
}

- (NSStatusItem *)statusItemWithLength:(CGFloat)length
{
    if (SBNamesMade == nil) {
        SBNamesMade = [NSMutableDictionary dictionary];
    }
    NSString *scope = SBNameScope ?: @"";
    NSUInteger count = [SBNamesMade[scope] unsignedIntegerValue] + 1;
    SBNamesMade[scope] = @(count);
    NSString *name;
    if (SBNameScope == nil) {
        name = [NSString stringWithFormat:@"Item-%lu", (unsigned long)count];
    } else if (count == 1) {
        name = SBNameScope;
    } else {
        name = [NSString stringWithFormat:@"%@ Item-%lu", SBNameScope, (unsigned long)count];
    }
    SBStatusItem *item = [[SBStatusItem alloc] initWithBar:self length:length
                                             automaticName:name];
    [_list addObject:item];
    [self itemChanged:item];
    return item;
}

- (void)removeStatusItem:(NSStatusItem *)item
{
    if (item == nil || [_list indexOfObjectIdenticalTo:item] == NSNotFound) {
        return;
    }
    /* Kept alive until the notification went out, so the host can still
       ask the item what it was. */
    NSStatusItem *gone = item;
    [_list removeObjectIdenticalTo:gone];
    if ([gone isKindOfClass:[SBStatusItem class]]) {
        [(SBStatusItem *)gone detach];
    }
    [self itemChanged:gone];
}

- (void)itemChanged:(NSStatusItem *)item
{
    (void)item;
    [[NSNotificationCenter defaultCenter] postNotificationName:SBStatusBarDidChangeNotification
                                                        object:self];
}

@end

NSArray *SBStatusBarItems(NSStatusBar *bar)
{
    return [bar isKindOfClass:[SBStatusBar class]] ? [(SBStatusBar *)bar items] : @[];
}

void SBStatusBarSetNameScope(NSString *scope)
{
    SBNameScope = [scope length] > 0 ? [scope copy] : nil;
    /* A scope's count starts again each time it is set: a bundle made
       afresh (installed again while Menu runs) gets back its names, and
       with them its saved places. */
    if (SBNameScope != nil) {
        [SBNamesMade removeObjectForKey:SBNameScope];
    }
}

NSString *SBStatusItemSavedName(NSStatusItem *item)
{
    return [item isKindOfClass:[SBStatusItem class]] ? [item autosaveName] : nil;
}

NSNumber *SBStatusItemSavedPosition(NSStatusItem *item)
{
    NSString *name = SBStatusItemSavedName(item);
    if (name == nil) {
        return nil;
    }
    id value = [[NSUserDefaults standardUserDefaults]
        objectForKey:[SBStatusItemPositionKeyPrefix stringByAppendingString:name]];
    return [value respondsToSelector:@selector(integerValue)] ? @([value integerValue]) : nil;
}

void SBStatusItemSavePosition(NSStatusItem *item, NSInteger position)
{
    NSString *name = SBStatusItemSavedName(item);
    if (name == nil) {
        return;
    }
    [[NSUserDefaults standardUserDefaults]
        setInteger:position forKey:[SBStatusItemPositionKeyPrefix stringByAppendingString:name]];
    [(SBStatusItem *)item save];
}

CGFloat SBStatusItemRequestedWidth(NSStatusItem *item)
{
    CGFloat length = [item length];
    if (length == NSSquareStatusItemLength) {
        return [[item statusBar] thickness];
    }
    if (length == NSVariableStatusItemLength) {
        return -1.0;
    }
    return length > 0.0 ? length : 0.0;
}

BOOL SBStatusItemSendAction(NSStatusItem *item, NSInteger clickCount)
{
    NSStatusBarButton *button = [item button];
    SEL action = [button action];
    if (clickCount > 1 && [item doubleAction] != NULL) {
        action = [item doubleAction];
    }
    if (action == NULL || ![button isEnabled]) {
        return NO;
    }
    return [NSApp sendAction:action to:[button target] from:button];
}

BOOL SBStatusItemActsOnMouseDown(NSStatusItem *item)
{
    if (![item isKindOfClass:[SBStatusItem class]]) {
        return NO;
    }
    NSInteger mask = [(SBStatusItem *)item actionMask];
    return (mask & NSLeftMouseDownMask) != 0 && (mask & NSLeftMouseUpMask) == 0;
}

void SBStatusItemHideForSession(NSStatusItem *item, BOOL hidden)
{
    if ([item isKindOfClass:[SBStatusItem class]]) {
        [(SBStatusItem *)item hideForSession:hidden];
    }
}

BOOL SBStatusItemRemoveByUser(NSStatusItem *item)
{
    if (([item behavior] & NSStatusItemBehaviorRemovalAllowed) == 0) {
        return NO;
    }
    [item setVisible:NO];
    if (([item behavior] & NSStatusItemBehaviorTerminationOnRemoval) != 0) {
        [NSApp terminate:nil];
    }
    return YES;
}
