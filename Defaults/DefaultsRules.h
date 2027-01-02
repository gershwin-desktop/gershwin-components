/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Which defaults the pane edits, and what Set and Default value mean.  No
 * AppKit here, so the rules can be tested without a display. */

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, DefaultsType) {
  DefaultsTypeString,
  DefaultsTypeBool,
  DefaultsTypeNumber,
  DefaultsTypeArray,
  DefaultsTypeList
};

/* Reads see every domain; writes go to the user's global domain only. */
@protocol DefaultsStore <NSObject>
- (id)effectiveValueForKey:(NSString *)key;
- (void)setGlobalValue:(id)value forKey:(NSString *)key;
- (void)removeGlobalValueForKey:(NSString *)key;
@end

@interface DefaultsGlobalStore : NSObject <DefaultsStore>
@end

@interface DefaultsEntry : NSObject
@property (nonatomic, readonly) NSString *key;
@property (nonatomic, readonly) NSString *category;
@property (nonatomic, readonly) DefaultsType type;
@property (nonatomic, readonly) id paneDefault;
/* Allowed values of a list entry, otherwise nil. */
@property (nonatomic, readonly) NSArray *choices;
/* English; also the key of its translation. */
@property (nonatomic, readonly) NSString *summary;

+ (NSArray *)allEntries;
+ (NSArray *)entriesMatching:(NSString *)search;
+ (DefaultsEntry *)entryForKey:(NSString *)key;
+ (BOOL)canAddItem:(NSString *)item toItems:(NSArray *)items;

/* The value an editor shows; nil when what is stored has another type. */
- (id)shownValueForStored:(id)stored;
/* String and number editors; nil when the text is not acceptable. */
- (id)valueFromText:(NSString *)text;
- (void)writeValue:(id)value toStore:(id<DefaultsStore>)store;
@end
