/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBTrayModel.h"
#include <stdlib.h>

NSString *const MBTrayDefaultItemPath = @"/StatusNotifierItem";

/* A pixmap this large is no tray icon; the bound keeps a program from
   making Menu convert a huge one. */
enum { MBTrayPixmapLimit = 1024 };

static BOOL MBIsBusName(NSString *name)
{
    return [name length] > 0 && [name length] <= 255 && ![name hasPrefix:@"/"]
        && ([name hasPrefix:@":"] || [name rangeOfString:@"."].location != NSNotFound);
}

BOOL MBTrayParseAddress(NSString *registered, NSString *sender, NSString **service,
                        NSString **path)
{
    if (![registered isKindOfClass:[NSString class]] || [registered length] == 0) {
        return NO;
    }
    NSString *name = registered;
    NSString *object = MBTrayDefaultItemPath;
    NSRange slash = [registered rangeOfString:@"/"];
    if (slash.location == 0) {
        name = sender;
        object = registered;
    } else if (slash.location != NSNotFound) {
        name = [registered substringToIndex:slash.location];
        object = [registered substringFromIndex:slash.location];
    }
    if (!MBIsBusName(name) || [object length] < 2 || [object hasSuffix:@"/"]) {
        return NO;
    }
    *service = name;
    *path = object;
    return YES;
}

NSString *MBTrayItemKey(NSString *service, NSString *path)
{
    return [service stringByAppendingString:path];
}

NSString *MBTrayAutosaveName(NSString *identifier)
{
    NSString *trimmed = [identifier isKindOfClass:[NSString class]]
        ? [identifier stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
        : @"";
    return [@"Tray " stringByAppendingString:[trimmed length] > 0 ? trimmed : @"item"];
}

static BOOL MBPixmapSize(id pixmap, NSInteger *width, NSInteger *height)
{
    if (![pixmap isKindOfClass:[NSArray class]] || [pixmap count] < 3
        || ![pixmap[0] isKindOfClass:[NSNumber class]] || ![pixmap[1] isKindOfClass:[NSNumber class]]
        || ![pixmap[2] isKindOfClass:[NSData class]]) {
        return NO;
    }
    NSInteger w = [pixmap[0] integerValue];
    NSInteger h = [pixmap[1] integerValue];
    if (w <= 0 || h <= 0 || w > MBTrayPixmapLimit || h > MBTrayPixmapLimit
        || [pixmap[2] length] != (NSUInteger)(w * h * 4)) {
        return NO;
    }
    *width = w;
    *height = h;
    return YES;
}

NSUInteger MBTrayPixmapIndex(NSArray *pixmaps, NSInteger size)
{
    NSUInteger best = NSNotFound;
    NSInteger bestDistance = 0;
    NSInteger bestHeight = 0;
    if (![pixmaps isKindOfClass:[NSArray class]]) {
        return NSNotFound;
    }
    for (NSUInteger i = 0; i < [pixmaps count]; i++) {
        NSInteger w = 0;
        NSInteger h = 0;
        if (!MBPixmapSize(pixmaps[i], &w, &h)) {
            continue;
        }
        NSInteger distance = labs((long)(h - size));
        if (best == NSNotFound || distance < bestDistance
            || (distance == bestDistance && h > bestHeight)) {
            best = i;
            bestDistance = distance;
            bestHeight = h;
        }
    }
    return best;
}

NSData *MBTrayPixmapRGBA(NSArray *pixmap, NSInteger *width, NSInteger *height)
{
    NSInteger w = 0;
    NSInteger h = 0;
    if (!MBPixmapSize(pixmap, &w, &h)) {
        return nil;
    }
    const unsigned char *argb = [pixmap[2] bytes];
    NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(w * h * 4)];
    unsigned char *out = [rgba mutableBytes];
    for (NSInteger i = 0; i < w * h; i++) {
        unsigned alpha = argb[4 * i];
        for (int c = 0; c < 3; c++) {
            out[4 * i + c] = (unsigned char)((argb[4 * i + 1 + c] * alpha + 127) / 255);
        }
        out[4 * i + 3] = (unsigned char)alpha;
    }
    *width = w;
    *height = h;
    return rgba;
}

static BOOL MBIsFile(NSString *path)
{
    BOOL folder = YES;
    return [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] && !folder;
}

/* The size a theme's size folder stands for ("22x22", "22x22@2" as 44,
   "22"), 0 for any other (scalable, symbolic). */
static NSInteger MBFolderSize(NSString *folder)
{
    NSInteger size = [folder integerValue];
    NSRange at = [folder rangeOfString:@"@"];
    if (size > 0 && at.location != NSNotFound) {
        size *= MAX(1, [[folder substringFromIndex:at.location + 1] integerValue]);
    }
    return size;
}

/* The PNG of name in theme, from the size folder nearest size; themes
   order their folders either size/context or context/size. */
static NSString *MBThemeIcon(NSString *theme, NSString *file, NSInteger size)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *best = nil;
    NSInteger bestDistance = 0;
    NSInteger bestSize = 0;
    for (NSString *outer in [fm contentsOfDirectoryAtPath:theme error:NULL]) {
        NSString *outerPath = [theme stringByAppendingPathComponent:outer];
        NSArray *inner = [fm contentsOfDirectoryAtPath:outerPath error:NULL];
        for (NSString *middle in inner) {
            NSString *candidate = [[outerPath stringByAppendingPathComponent:middle]
                stringByAppendingPathComponent:file];
            NSInteger found = MAX(MBFolderSize(outer), MBFolderSize(middle));
            if (found <= 0 || !MBIsFile(candidate)) {
                continue;
            }
            NSInteger distance = labs((long)(found - size));
            if (best == nil || distance < bestDistance
                || (distance == bestDistance && found > bestSize)) {
                best = candidate;
                bestDistance = distance;
                bestSize = found;
            }
        }
    }
    return best;
}

NSString *MBTrayIconFile(NSString *name, NSArray *roots, NSInteger size)
{
    if (![name isKindOfClass:[NSString class]] || [name length] == 0) {
        return nil;
    }
    if ([name isAbsolutePath]) {
        return [[[name pathExtension] lowercaseString] isEqualToString:@"png"] && MBIsFile(name)
            ? name : nil;
    }
    if ([name rangeOfString:@"/"].location != NSNotFound) {
        return nil;
    }
    NSString *file = [[name pathExtension] isEqualToString:@"png"]
        ? name : [name stringByAppendingPathExtension:@"png"];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *root in roots) {
        NSMutableArray *themes = [NSMutableArray arrayWithObject:@"hicolor"];
        NSArray *names = [[fm contentsOfDirectoryAtPath:root error:NULL]
            sortedArrayUsingSelector:@selector(compare:)];
        for (NSString *theme in names) {
            if (![theme isEqualToString:@"hicolor"]) {
                [themes addObject:theme];
            }
        }
        for (NSString *theme in themes) {
            NSString *found = MBThemeIcon([root stringByAppendingPathComponent:theme], file, size);
            if (found != nil) {
                return found;
            }
        }
    }
    for (NSString *root in roots) {
        for (NSString *folder in @[ root, [[root stringByDeletingLastPathComponent]
                                               stringByAppendingPathComponent:@"pixmaps"] ]) {
            NSString *candidate = [folder stringByAppendingPathComponent:file];
            if (MBIsFile(candidate)) {
                return candidate;
            }
        }
    }
    return nil;
}

NSArray *MBTrayIconRoots(NSString *themePath)
{
    NSMutableArray *roots = [NSMutableArray array];
    if ([themePath isKindOfClass:[NSString class]] && [themePath isAbsolutePath]) {
        [roots addObject:themePath];
    }
    NSDictionary *environment = [[NSProcessInfo processInfo] environment];
    NSString *home = environment[@"XDG_DATA_HOME"];
    if ([home length] == 0) {
        home = [NSHomeDirectory() stringByAppendingPathComponent:@".local/share"];
    }
    NSString *dirs = environment[@"XDG_DATA_DIRS"];
    if ([dirs length] == 0) {
        dirs = @"/usr/local/share:/usr/share";
    }
    NSMutableArray *data = [NSMutableArray arrayWithObject:home];
    [data addObjectsFromArray:[dirs componentsSeparatedByString:@":"]];
    for (NSString *dir in data) {
        NSString *icons = [dir stringByAppendingPathComponent:@"icons"];
        if ([dir isAbsolutePath] && ![roots containsObject:icons]) {
            [roots addObject:icons];
        }
    }
    return roots;
}

MBTrayAction MBTrayClickAction(MBTrayButton button, BOOL hasMenu, BOOL itemIsMenu)
{
    switch (button) {
        case MBTrayButtonLeft:
            if (hasMenu) {
                return MBTrayActionOpenMenu;
            }
            return itemIsMenu ? MBTrayActionContextMenu : MBTrayActionActivate;
        case MBTrayButtonRight:
            return hasMenu ? MBTrayActionOpenMenu : MBTrayActionContextMenu;
        case MBTrayButtonMiddle:
            return MBTrayActionSecondaryActivate;
    }
    return MBTrayActionNone;
}

static NSString *MBText(id value)
{
    return [value isKindOfClass:[NSString class]] ? value : nil;
}

static NSArray *MBPixmaps(id value)
{
    return [value isKindOfClass:[NSArray class]] ? value : @[];
}

@implementation MBTrayItemState

+ (instancetype)stateWithProperties:(NSDictionary *)properties
{
    if (![properties isKindOfClass:[NSDictionary class]]) {
        properties = @{};
    }
    MBTrayItemState *state = [[self alloc] init];
    state->_identifier = [MBText(properties[@"Id"]) copy] ?: @"";
    state->_title = [MBText(properties[@"Title"]) copy] ?: @"";
    NSString *status = MBText(properties[@"Status"]);
    state->_status = [@[ @"Passive", @"Active", @"NeedsAttention" ] containsObject:status]
        ? [status copy] : @"Active";
    state->_iconName = [MBText(properties[@"IconName"]) copy];
    state->_iconPixmaps = [MBPixmaps(properties[@"IconPixmap"]) copy];
    state->_attentionIconName = [MBText(properties[@"AttentionIconName"]) copy];
    state->_attentionIconPixmaps = [MBPixmaps(properties[@"AttentionIconPixmap"]) copy];
    state->_iconThemePath = [MBText(properties[@"IconThemePath"]) copy];
    /* ToolTip is (icon name, pixmaps, title, description). */
    id tip = properties[@"ToolTip"];
    NSString *tipTitle = nil;
    NSString *tipText = nil;
    if ([tip isKindOfClass:[NSArray class]] && [tip count] >= 4) {
        tipTitle = MBText(tip[2]);
        tipText = MBText(tip[3]);
    }
    if ([tipTitle length] > 0 && [tipText length] > 0) {
        state->_toolTip = [NSString stringWithFormat:@"%@\n%@", tipTitle, tipText];
    } else {
        state->_toolTip = [tipTitle length] > 0 ? [tipTitle copy]
                          : [tipText length] > 0 ? [tipText copy] : [state->_title copy];
    }
    /* Programs without a menu still have to give a path; these say
       none. */
    NSString *menu = MBText(properties[@"Menu"]);
    if ([menu hasPrefix:@"/"] && [menu length] > 1 && ![menu isEqualToString:@"/NO_DBUSMENU"]) {
        state->_menuPath = [menu copy];
    }
    id isMenu = properties[@"ItemIsMenu"];
    state->_itemIsMenu = [isMenu isKindOfClass:[NSNumber class]] && [isMenu boolValue];
    return state;
}

- (BOOL)shown
{
    return ![_status isEqualToString:@"Passive"];
}

- (BOOL)needsAttention
{
    return [_status isEqualToString:@"NeedsAttention"]
        && ([_attentionIconName length] > 0 || [_attentionIconPixmaps count] > 0);
}

- (NSString *)shownIconName
{
    return [self needsAttention] ? _attentionIconName : _iconName;
}

- (NSArray *)shownIconPixmaps
{
    return [self needsAttention] ? _attentionIconPixmaps : _iconPixmaps;
}

@end

@implementation MBTrayWatcherList
{
    NSMutableArray *_keys;
    NSMutableDictionary *_owners;
    NSMutableDictionary *_hosts;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _keys = [NSMutableArray array];
        _owners = [NSMutableDictionary dictionary];
        _hosts = [NSMutableDictionary dictionary];
    }
    return self;
}

- (BOOL)addItem:(NSString *)key owner:(NSString *)owner
{
    if ([key length] == 0 || [_keys containsObject:key]) {
        return NO;
    }
    [_keys addObject:key];
    _owners[key] = owner ?: @"";
    return YES;
}

- (BOOL)addHost:(NSString *)service owner:(NSString *)owner
{
    if ([service length] == 0 || _hosts[service] != nil) {
        return NO;
    }
    _hosts[service] = owner ?: @"";
    return YES;
}

/* The item's own bus name is the part of its key before the path. */
static NSString *MBServiceOfKey(NSString *key)
{
    NSRange slash = [key rangeOfString:@"/"];
    return slash.location == NSNotFound ? key : [key substringToIndex:slash.location];
}

- (NSArray *)removeItemsOfName:(NSString *)name
{
    NSMutableArray *gone = [NSMutableArray array];
    for (NSString *key in _keys) {
        if ([_owners[key] isEqualToString:name] || [MBServiceOfKey(key) isEqualToString:name]) {
            [gone addObject:key];
        }
    }
    [_keys removeObjectsInArray:gone];
    [_owners removeObjectsForKeys:gone];
    return gone;
}

- (NSUInteger)removeHostsOfName:(NSString *)name
{
    NSMutableArray *gone = [NSMutableArray array];
    for (NSString *service in _hosts) {
        if ([service isEqualToString:name] || [_hosts[service] isEqualToString:name]) {
            [gone addObject:service];
        }
    }
    [_hosts removeObjectsForKeys:gone];
    return [gone count];
}

- (NSString *)ownerOfItem:(NSString *)key
{
    return _owners[key];
}

- (NSArray *)items
{
    return [_keys copy];
}

- (BOOL)hasHosts
{
    return [_hosts count] > 0;
}

@end
