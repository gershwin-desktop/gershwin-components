/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>

/* The name the built-in theme is listed and stored under. */
extern NSString *const ThemeBuiltInName;

/* What is known about a theme from its files alone. Theme code is never
 * loaded for this: loading alone patches live classes. */
@interface ThemeInfo : NSObject
{
  NSString *name;
  NSString *path;
  NSDictionary *info;
}

/* A nil path is the built-in theme. */
- (id)initWithName:(NSString *)aName path:(NSString *)aPath;

- (NSString *)name;
- (NSString *)path;
- (NSString *)iconPath;
- (NSString *)previewPath;
- (NSArray *)authors;
- (NSString *)version;
- (NSString *)license;
- (NSString *)details;

@end

@interface ThemeCatalog : NSObject

/* The built-in theme first, then every theme in the "Themes" directory of the
 * given libraries, sorted; an earlier library hides a later one. */
+ (NSArray *)themesInLibraries:(NSArray *)libraries;

/* The global domain with the theme chosen and every other key kept. */
+ (NSDictionary *)globalDomain:(NSDictionary *)domain
                  settingTheme:(NSString *)name;

@end
