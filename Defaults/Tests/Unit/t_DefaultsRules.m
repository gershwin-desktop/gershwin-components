/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DefaultsRules.h"
#import "Testing.h"

/* A global domain on top of what the system sets for every user. */
@interface FakeStore : NSObject <DefaultsStore>
{
@public
  NSMutableDictionary *user;
  NSMutableDictionary *system;
}
@end

@implementation FakeStore
- (instancetype)init
{
  self = [super init];
  user = [[NSMutableDictionary alloc] init];
  system = [[NSMutableDictionary alloc] init];
  return self;
}
- (id)effectiveValueForKey:(NSString *)key
{
  return [user objectForKey: key] ?: [system objectForKey: key];
}
- (void)setGlobalValue:(id)value forKey:(NSString *)key
{
  [user setObject: value forKey: key];
}
- (void)removeGlobalValueForKey:(NSString *)key
{
  [user removeObjectForKey: key];
}
@end

static DefaultsEntry *Entry(NSString *key)
{
  return [DefaultsEntry entryForKey: key];
}

int main(void)
{
  @autoreleasepool {
    START_SET("the catalog")
    NSArray *keys = [[DefaultsEntry allEntries] valueForKey: @"key"];
    PASS([keys count] == 36, "every key of the specification")
    PASS_EQUAL(keys, [keys sortedArrayUsingSelector: @selector(compare:)], "sorted by key")
    PASS([[DefaultsEntry entriesMatching: @""] count] == 36, "no search shows all")
    PASS_EQUAL([[DefaultsEntry entriesMatching: @"sticky"] valueForKey: @"key"],
               (@[ @"GSStickyAppIcons", @"GSStickyMiniWindows" ]), "substring, any case")
    PASS_EQUAL(Entry(@"GSBackend").category, @"back", "category")
    PASS_EQUAL(Entry(@"NSMaximumRecentDocumentCount").paneDefault, @5, "pane default")
    PASS([Entry(@"GSXIMInputMethodStyle").choices count] == 4, "allowed values")
    BOOL described = YES;
    for (DefaultsEntry *entry in [DefaultsEntry allEntries]) {
      described = described && [entry.summary length] > 0;
    }
    PASS(described, "each key is described")
    END_SET("the catalog")

    START_SET("the shown value")
    PASS_EQUAL([Entry(@"GSFontAntiAlias") shownValueForStored: nil], @1, "unset shows the pane default")
    PASS_EQUAL([Entry(@"GSFontAntiAlias") shownValueForStored: @"NO"], @0, "a string boolean")
    PASS_EQUAL([Entry(@"NSColorsPerChannel") shownValueForStored: @"16"], @16, "a numeric string")
    PASS([Entry(@"NSColorsPerChannel") shownValueForStored: @"many"] == nil, "not a number")
    PASS([Entry(@"GSAbortKey") shownValueForStored: @[]] == nil, "not a string")
    PASS([Entry(@"GSKeyBindingsFiles") shownValueForStored: @"x"] == nil, "not an array")
    END_SET("the shown value")

    START_SET("editor input")
    PASS_EQUAL([Entry(@"NSDefaultVisual") valueFromText: @""], @0, "empty number is the default")
    PASS_EQUAL([Entry(@"NSDefaultVisual") valueFromText: @" 24 "], @24, "a number")
    PASS([Entry(@"NSDefaultVisual") valueFromText: @"24x"] == nil, "other text is refused")
    PASS_EQUAL([Entry(@"NSHost") valueFromText: @"box"], @"box", "a string as typed")
    PASS([DefaultsEntry canAddItem: @"a" toItems: @[ @"b" ]], "a new item")
    PASS(![DefaultsEntry canAddItem: @"" toItems: @[]], "no empty item")
    PASS(![DefaultsEntry canAddItem: @"b" toItems: @[ @"b" ]], "no duplicate item")
    END_SET("editor input")

    START_SET("Set")
    FakeStore *store = [[FakeStore alloc] init];
    [Entry(@"NSHost") writeValue: @"box" toStore: store];
    PASS_EQUAL(store->user, (@{ @"NSHost" : @"box" }), "the value is written")
    [Entry(@"NSHost") writeValue: @"" toStore: store];
    PASS([store->user count] == 0, "the pane default removes the key")
    [store->system setObject: @1 forKey: @"NSUseRunningCopy"];
    [Entry(@"NSUseRunningCopy") writeValue: @0 toStore: store];
    PASS_EQUAL([store->user objectForKey: @"NSUseRunningCopy"], @0,
               "kept when removing would restore another system value")
    [Entry(@"NSUseRunningCopy") writeValue: @1 toStore: store];
    PASS([store->user count] == 0, "removed when the system has the value already")
    END_SET("Set")
  }
  return 0;
}
