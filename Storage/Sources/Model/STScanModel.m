/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "STScanModel.h"

#include <limits.h>
#include <sys/stat.h>
#import "STFormat.h"
#import "STTrash.h"

#include <stdlib.h>

@interface STItem ()
- (instancetype)initWithNode:(uint32_t)node of:(st_node *)n inApp:(BOOL)inApp;
- (void)becomeTrash;
@end

@implementation STItem

- (instancetype)initWithNode:(uint32_t)node of:(st_node *)n inApp:(BOOL)inApp
{
    if ((self = [super init])) {
        _node = node;
        _name = [STSingleLine(STNameFromBytes(n->name, n->name_len)) copy];
        _size = n->alloc;
        _length = n->apparent;
        _items = n->items;
        _modified = [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)n->mtime];
        _isFolder = n->type == ST_TYPE_DIR;
        _isUnreadable = (n->flags & ST_FLAG_UNREADABLE) != 0;
        _kind = inApp ? ST_KIND_APPS
                      : st_kind_for_name(n->name, n->name_len, _isFolder, (n->flags & ST_FLAG_EXEC) != 0);
    }
    return self;
}

- (void)becomeTrash
{
    _isTrash = YES;
    _name = NSLocalizedString(@"Trash", @"the Trash folder in the list");
    _kind = ST_KIND_OTHER;
}

@end

@implementation STScanModel {
    st_scan *_scan;
    NSUInteger _removals;
    /* the Trash, when it is in the scanned folder: the names leading to
     * it, and its node once the scan found it */
    NSArray *_trashParts;
    uint32_t _trashNode;
    BOOL _rootInTrash;
}

/* Where the Trash lies relative to the scanned folder. */
- (void)placeTrash
{
    _trashNode = ST_NONE;
    NSString *root = [[_path stringByResolvingSymlinksInPath] stringByStandardizingPath];
    NSString *trash = [[STTrashFolder() stringByResolvingSymlinksInPath] stringByStandardizingPath];
    if ([root isEqual:trash] || [root hasPrefix:[trash stringByAppendingString:@"/"]]) {
        _rootInTrash = YES;
        return;
    }
    NSString *prefix = [root hasSuffix:@"/"] ? root : [root stringByAppendingString:@"/"];
    if ([trash hasPrefix:prefix]) {
        _trashParts = [[trash substringFromIndex:[prefix length]] pathComponents];
    }
}

/* Under the lock: finds the Trash's node once the scan has reached it,
 * and marks it, so it is drawn and listed as one item. */
- (void)lockedFindTrash
{
    if (_trashNode != ST_NONE || [_trashParts count] == 0) {
        return;
    }
    uint32_t at = 0;
    for (NSString *part in _trashParts) {
        const char *bytes = [part fileSystemRepresentation];
        size_t len = strlen(bytes);
        uint32_t c, found = ST_NONE;
        for (c = st_scan_node(_scan, at)->first_child; c != ST_NONE; c = st_scan_node(_scan, c)->next_sibling) {
            st_node *n = st_scan_node(_scan, c);
            if (n->name_len == len && memcmp(n->name, bytes, len) == 0) {
                found = c;
                break;
            }
        }
        if (found == ST_NONE) {
            return;
        }
        at = found;
    }
    if (st_scan_node(_scan, at)->type == ST_TYPE_DIR) {
        _trashNode = at;
        st_scan_mark_trash(_scan, at);
    }
}

- (BOOL)isNodeInTrash:(uint32_t)node
{
    if (_rootInTrash) {
        return YES;
    }
    st_scan_lock(_scan);
    [self lockedFindTrash];
    BOOL inTrash = _trashNode != ST_NONE && st_scan_is_below(_scan, node, _trashNode);
    st_scan_unlock(_scan);
    return inTrash;
}

- (instancetype)initWithPath:(NSString *)path
{
    if ((self = [super init])) {
        _path = [path copy];
        [self placeTrash];
        st_scan_options options = { 0, 1 };
        _scan = st_scan_start([path fileSystemRepresentation], &options);
        if (_scan == NULL) {
            return nil;
        }
    }
    return self;
}

- (void)dealloc
{
    st_scan_free(_scan);
}

- (STScanState)state
{
    return (STScanState)st_scan_state(_scan);
}

- (int)error
{
    return st_scan_error(_scan);
}

- (NSUInteger)generation
{
    st_scan_lock(_scan);
    /* the window asks for this before each update, so the Trash is
     * marked before anything is drawn from the new tree */
    [self lockedFindTrash];
    NSUInteger g = st_scan_count(_scan) + _removals;
    st_scan_unlock(_scan);
    return g;
}

- (void)stop
{
    st_scan_cancel(_scan);
}

- (uint64_t)totalSize
{
    st_scan_lock(_scan);
    uint64_t size = st_scan_node(_scan, 0)->alloc;
    st_scan_unlock(_scan);
    return size;
}

- (uint32_t)totalItems
{
    st_scan_lock(_scan);
    uint32_t items = st_scan_node(_scan, 0)->items;
    st_scan_unlock(_scan);
    return items;
}

- (uint64_t)problems
{
    st_scan_lock(_scan);
    uint64_t p = st_scan_problems(_scan);
    st_scan_unlock(_scan);
    return p;
}

/* Under the lock: whether a node lies in an application bundle. */
- (BOOL)lockedIsInApp:(uint32_t)node
{
    uint32_t a;
    for (a = st_scan_node(_scan, node)->parent; a != ST_NONE; a = st_scan_node(_scan, a)->parent) {
        st_node *n = st_scan_node(_scan, a);
        if (st_kind_for_name(n->name, n->name_len, 1, 0) == ST_KIND_APPS) {
            return YES;
        }
    }
    return NO;
}

- (STItem *)lockedItem:(uint32_t)node
{
    [self lockedFindTrash];
    st_node *n = st_scan_node(_scan, node);
    if (n == NULL) {
        return nil;
    }
    STItem *item = [[STItem alloc] initWithNode:node of:n inApp:[self lockedIsInApp:node]];
    if (node == _trashNode) {
        [item becomeTrash];
    }
    return item;
}

- (STItem *)itemForNode:(uint32_t)node
{
    st_scan_lock(_scan);
    STItem *item = [self lockedItem:node];
    st_scan_unlock(_scan);
    return item;
}

- (NSString *)currentFolderPath
{
    st_scan_lock(_scan);
    NSString *path = [self lockedRelativePath:st_scan_current(_scan)];
    st_scan_unlock(_scan);
    return path;
}

- (NSArray *)childrenOfNode:(uint32_t)node
{
    st_scan_lock(_scan);
    NSMutableArray *items = [NSMutableArray array];
    if (node < st_scan_count(_scan)) {
        uint32_t count = st_scan_children(_scan, node, NULL, 0);
        uint32_t *kids = malloc((count ? count : 1) * sizeof *kids);
        if (kids != NULL) {
            count = st_scan_children(_scan, node, kids, count);
            BOOL inApp = [self lockedIsInApp:node]
                || st_kind_for_name(st_scan_node(_scan, node)->name, st_scan_node(_scan, node)->name_len, 1, 0)
                       == ST_KIND_APPS;
            uint32_t i;
            [self lockedFindTrash];
            for (i = 0; i < count; i++) {
                STItem *item = [[STItem alloc] initWithNode:kids[i] of:st_scan_node(_scan, kids[i]) inApp:inApp];
                if (kids[i] == _trashNode) {
                    [item becomeTrash];
                }
                [items addObject:item];
            }
            free(kids);
        }
    }
    st_scan_unlock(_scan);
    return items;
}

- (NSArray *)ancestorsOfNode:(uint32_t)node
{
    st_scan_lock(_scan);
    NSMutableArray *chain = [NSMutableArray array];
    uint32_t a;
    for (a = node; a != ST_NONE && a < st_scan_count(_scan); a = st_scan_node(_scan, a)->parent) {
        [chain insertObject:[NSNumber numberWithUnsignedInt:a] atIndex:0];
    }
    st_scan_unlock(_scan);
    return chain;
}

- (BOOL)isNode:(uint32_t)node below:(uint32_t)ancestor
{
    st_scan_lock(_scan);
    BOOL below = st_scan_is_below(_scan, node, ancestor) != 0;
    st_scan_unlock(_scan);
    return below;
}

- (NSData *)lockedPathBytes:(uint32_t)node
{
    size_t need = st_scan_path(_scan, node, NULL, 0);
    NSMutableData *data = [NSMutableData dataWithLength:need + 1];
    st_scan_path(_scan, node, [data mutableBytes], need + 1);
    [data setLength:need];
    return data;
}

- (NSData *)pathBytesOfNode:(uint32_t)node
{
    st_scan_lock(_scan);
    NSData *data = [self lockedPathBytes:node];
    st_scan_unlock(_scan);
    return data;
}

- (NSString *)displayPathOfNode:(uint32_t)node
{
    NSData *bytes = [self pathBytesOfNode:node];
    return STNameFromBytes([bytes bytes], [bytes length]);
}

- (NSString *)lockedRelativePath:(uint32_t)node
{
    NSMutableArray *parts = [NSMutableArray array];
    uint32_t a;
    for (a = node; a != ST_NONE && a != 0 && a < st_scan_count(_scan); a = st_scan_node(_scan, a)->parent) {
        st_node *n = st_scan_node(_scan, a);
        [parts insertObject:STSingleLine(STNameFromBytes(n->name, n->name_len)) atIndex:0];
    }
    if ([parts count] == 0) {
        return [_path lastPathComponent];
    }
    return [parts componentsJoinedByString:@"/"];
}

- (NSString *)relativePathOfNode:(uint32_t)node
{
    st_scan_lock(_scan);
    NSString *path = [self lockedRelativePath:node];
    st_scan_unlock(_scan);
    return path;
}

- (NSArray *)largestFilesBelow:(uint32_t)node count:(NSUInteger)count
{
    st_scan_lock(_scan);
    uint32_t *found = malloc((count ? count : 1) * sizeof *found);
    NSMutableArray *items = [NSMutableArray array];
    if (found != NULL) {
        uint32_t n = st_scan_largest_files(_scan, node, found, (uint32_t)count);
        uint32_t i;
        for (i = 0; i < n; i++) {
            STItem *item = [self lockedItem:found[i]];
            item.folder = [self lockedRelativePath:st_scan_node(_scan, found[i])->parent];
            [items addObject:item];
        }
        free(found);
    }
    st_scan_unlock(_scan);
    return items;
}

- (void)kindTotalsBelow:(uint32_t)node into:(uint64_t *)totals
{
    memset(totals, 0, ST_KIND_COUNT * sizeof *totals);
    st_scan_lock(_scan);
    /* explicit stack of (node, in application) pairs */
    size_t cap = 1024, top = 0;
    uint32_t *stack = malloc(cap * sizeof *stack);
    uint8_t *apps = malloc(cap);
    if (stack != NULL && apps != NULL && node < st_scan_count(_scan)) {
        stack[top] = node;
        apps[top++] = [self lockedIsInApp:node];
        while (top > 0) {
            top--;
            uint32_t i = stack[top];
            int inApp = apps[top];
            st_node *n = st_scan_node(_scan, i);
            if (n->flags & ST_FLAG_TRASH) {
                totals[ST_KIND_OTHER] += n->alloc;
                continue;
            }
            if (n->type == ST_TYPE_DIR) {
                if (st_kind_for_name(n->name, n->name_len, 1, 0) == ST_KIND_APPS) {
                    inApp = 1;
                }
                uint32_t c;
                for (c = n->first_child; c != ST_NONE; c = st_scan_node(_scan, c)->next_sibling) {
                    if (top == cap) {
                        uint32_t *s2 = realloc(stack, cap * 2 * sizeof *s2);
                        uint8_t *a2 = s2 ? realloc(apps, cap * 2) : NULL;
                        if (s2) {
                            stack = s2;
                        }
                        if (a2 == NULL) {
                            top = 0;
                            break;
                        }
                        apps = a2;
                        cap *= 2;
                    }
                    stack[top] = c;
                    apps[top++] = (uint8_t)inApp;
                }
                continue;
            }
            st_kind kind = inApp ? ST_KIND_APPS
                                 : st_kind_for_name(n->name, n->name_len, 0, (n->flags & ST_FLAG_EXEC) != 0);
            totals[kind] += n->alloc;
        }
    }
    free(stack);
    free(apps);
    st_scan_unlock(_scan);
}

- (BOOL)removeNode:(uint32_t)node
{
    st_scan_lock(_scan);
    BOOL removed = st_scan_remove(_scan, node) == 0;
    if (removed) {
        _removals++;
    }
    st_scan_unlock(_scan);
    return removed;
}

- (uint64_t)bytesFreedByRemovingNode:(uint32_t)node
{
    st_scan_lock(_scan);
    uint64_t frees = st_scan_removal_frees(_scan, node);
    st_node *n = st_scan_node(_scan, node);
    BOOL file = n != NULL && n->type != ST_TYPE_DIR;
    st_scan_unlock(_scan);
    /* names outside the scanned folder are not in the tree; the file
     * itself knows how many it has */
    struct stat st;
    NSData *path = [self pathBytesOfNode:node];
    if (file && path != nil) {
        char buffer[PATH_MAX];
        if ([path length] < sizeof buffer) {
            memcpy(buffer, [path bytes], [path length]);
            buffer[[path length]] = 0;
            if (lstat(buffer, &st) == 0 && !S_ISDIR(st.st_mode) && st.st_nlink > 1) {
                frees = 0;
            }
        }
    }
    return frees;
}

- (BOOL)buildTiles:(st_tiles *)tiles folder:(uint32_t)node bounds:(st_rect)bounds minArea:(double)minArea
{
    st_scan_lock(_scan);
    BOOL ok = node < st_scan_count(_scan) && st_treemap_build(_scan, node, bounds, minArea, tiles) == 0;
    st_scan_unlock(_scan);
    return ok;
}

@end
