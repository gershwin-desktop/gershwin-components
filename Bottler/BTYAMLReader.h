/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

extern NSString * const BTYAMLErrorDomain;
/** NSNumber in the error's userInfo: the line, counted from 1. */
extern NSString * const BTYAMLErrorLineKey;

/** An error whose text names the line. */
NSError *BTYAMLError(NSUInteger line, NSString *text);

/** Keys and values, with the line each key stands on. */
@interface BTYAMLMap : NSObject
{
    NSMutableDictionary *_values;
    NSMutableDictionary *_lines;
    NSMutableArray *_keys;
}

/** In the order of the file. */
@property (nonatomic, readonly) NSArray *keys;
/** NSString, NSArray, BTYAMLMap or nil. */
- (id)objectForKey:(NSString *)key;
- (NSUInteger)lineForKey:(NSString *)key;

@end

/**
 * Reads the part of YAML that winget manifests use: nested maps, lists,
 * plain, quoted, literal and folded text, comments, byte order mark and
 * either line end.  All values are text; an empty value is left out.
 * Anything else (anchors, tags, filled flow collections, several documents)
 * is an error that names the line.
 */
@interface BTYAMLReader : NSObject
{
    NSMutableArray *_lines;
    NSUInteger _next;
    NSUInteger _depth;
    NSError *_error;
}

+ (BTYAMLMap *)mapWithData:(NSData *)data error:(NSError **)error;

@end
