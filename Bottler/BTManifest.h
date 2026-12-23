/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class BTYAMLMap;

extern NSString * const BTManifestErrorDomain;

/** One installer of a manifest, with what the manifest says for all of them. */
@interface BTInstaller : NSObject
{
    NSString *_architecture;
    NSString *_type;
    NSString *_nestedType;
    NSArray *_nestedPaths;
    NSString *_scope;
    NSString *_locale;
    NSURL *_URL;
    NSString *_sha256;
    NSDictionary *_switches;
    NSString *_productCode;
    NSArray *_packageDependencies;
    NSArray *_successCodes;
    NSArray *_refusedArchitectures;
    NSString *_releaseDate;
}

/** "x64", "x86", "arm64", "arm" or "neutral". */
@property (nonatomic, readonly) NSString *architecture;
/** "inno", "nullsoft", "wix", "msi", "burn", "exe", "zip", "portable"... */
@property (nonatomic, readonly) NSString *type;
/** What a zip holds, or nil. */
@property (nonatomic, readonly) NSString *nestedType;
/** Paths inside the zip, with "/" between folders. */
@property (nonatomic, readonly) NSArray *nestedPaths;
/** nestedType for a zip, else type. */
- (NSString *)effectiveType;
/** "machine", "user" or nil. */
@property (nonatomic, readonly) NSString *scope;
@property (nonatomic, readonly) NSString *locale;
@property (nonatomic, readonly) NSURL *URL;
/** 64 lower-case hexadecimal digits. */
@property (nonatomic, readonly) NSString *sha256;
/**
 * Silent, SilentWithProgress, Interactive, InstallLocation, Log, Upgrade,
 * Custom, Repair: from the manifest, else the ones the type always has.
 */
@property (nonatomic, readonly) NSDictionary *switches;
/** Silent and Custom switches together, or nil when no silent way is known. */
- (NSString *)silentArguments;
/** The same, with this Windows folder for an installer that has to be told where to. */
- (NSString *)silentArgumentsForFolder:(NSString *)folder;
/** What makes an installer of this type silent when no manifest says it, or nil. */
+ (NSString *)silentArgumentsForType:(NSString *)type;
/** The switches every installation needs, or nil. */
- (NSString *)customArguments;
@property (nonatomic, readonly) NSString *productCode;
/** winget ids. */
@property (nonatomic, readonly) NSArray *packageDependencies;
/** Such as "2026-12-23", or nil. */
@property (nonatomic, readonly) NSString *releaseDate;
/** Exit codes besides 0 that mean success, as NSNumber. */
@property (nonatomic, readonly) NSArray *successCodes;
/** NO for Store packages, fonts, web applications and ARM programs. */
- (BOOL)isUsable;

@end

/**
 * The winget manifest of one version of a program.  winget-pkgs keeps it in
 * several files (version, installer, default locale, other locales); the
 * winget server hands out the same in one merged file.  Both are read.
 *
 * A key or notation that is not known is an error naming file and line.
 */
@interface BTManifest : NSObject
{
    NSString *_identifier;
    NSString *_version;
    NSString *_defaultLocale;
    NSMutableDictionary *_locales;
    NSArray *_installers;
}

/** The merged form. */
+ (instancetype)manifestWithData:(NSData *)data error:(NSError **)error;
/** The files of one version; the names are used in errors only. */
+ (instancetype)manifestWithFiles:(NSDictionary *)dataByName error:(NSError **)error;
/** All .yaml files of a folder. */
+ (instancetype)manifestWithFolder:(NSString *)path error:(NSError **)error;

@property (nonatomic, readonly) NSString *identifier;
@property (nonatomic, readonly) NSString *version;
@property (nonatomic, readonly) NSString *defaultLocale;
- (NSString *)name;
- (NSString *)publisher;
- (NSString *)shortDescription;
- (NSString *)license;
- (NSString *)homepage;
/**
 * A text such as @"ShortDescription" in the language ("de" or "de-DE") when
 * the manifest has it, else in the default language.
 */
- (NSString *)textForKey:(NSString *)key language:(NSString *)language;
/**
 * Address of the program's icon, a PNG or an ICO file, with its checksum;
 * nil without one that has both.  Of several it is the one for every
 * background, or else for a bright one, and of these the largest.
 */
- (NSString *)iconURLStringWithSHA256:(NSString **)sha256;

/** All of them, also those isUsable refuses. */
@property (nonatomic, readonly) NSArray *installers;
/**
 * The installer for 64-bit Windows, or nil: x64 before x86 before neutral,
 * then for all users before unspecified before one user, then the language,
 * then English, then none; of equals the first in the file.
 */
- (BTInstaller *)bestInstallerForLanguage:(NSString *)language;
/** The same, or x86 first, for a runtime of 32-bit programs. */
- (BTInstaller *)bestInstallerForLanguage:(NSString *)language preferring32Bit:(BOOL)prefers32Bit;

/** "manifests/n/Notepad++/Notepad++/8.9/", or nil for an impossible id. */
+ (NSString *)repositoryPathForIdentifier:(NSString *)identifier version:(NSString *)version;
/** Address of one file: suffix "", ".installer" or ".locale.en-US". */
+ (NSURL *)repositoryURLForIdentifier:(NSString *)identifier version:(NSString *)version
                               suffix:(NSString *)suffix;
/** Tells when these files were changed last. */
+ (NSURL *)historyURLForIdentifier:(NSString *)identifier version:(NSString *)version;

@end
