/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/** One way to start something an installer brought. */
@interface BTProgramChoice : NSObject
{
    NSString *_name;
    NSString *_program;
    NSArray *_arguments;
    NSString *_workingFolder;
    NSString *_iconPath;
    int _iconIndex;
    BOOL _isWindowProgram;
    BOOL _isShownIcon;
    BOOL _isOnDesktop;
    int _nameMatch;
    int _depth;
}

/** For the person: the name of the shortcut or of the product. */
@property (nonatomic, readonly) NSString *name;
/** A Windows path. */
@property (nonatomic, readonly) NSString *program;
@property (nonatomic, readonly) NSArray *arguments;
/** A Windows path, or nil for the folder of the program. */
@property (nonatomic, readonly) NSString *workingFolder;
/** The file with its icon, a Windows path. */
@property (nonatomic, readonly) NSString *iconPath;
@property (nonatomic, readonly) int iconIndex;

- (id)initWithName:(NSString *)name program:(NSString *)program isWindowProgram:(BOOL)isWindowProgram;

/** NO for one that writes into a terminal. */
@property (nonatomic, readonly) BOOL isWindowProgram;

@end

/**
 * Finds the main program among what an installer added.  No single source
 * names it for every installer: some write no shortcut, some register no
 * icon, some add shortcuts for help and settings.
 */
@interface BTInstalledPrograms : NSObject
{
    NSString *_displayName;
    NSString *_version;
    NSArray *_choices;
    BOOL _needsAnswer;
}

/**
 * shortcuts: BTShortcut by path below the Windows folder.
 * programs: every added program file by its Windows path, with YES for a
 * program with windows and NO for one of the command line.
 * uninstallEntries: the added keys below CurrentVersion\Uninstall, as
 * BTRegistryText gives their values.
 */
- (id)initWithShortcuts:(NSDictionary *)shortcuts
               programs:(NSDictionary *)programs
       uninstallEntries:(NSArray *)entries;

/**
 * For a program that comes as a folder: programs by their path relative to
 * it, with YES for one with windows, and the product as the folder calls it.
 * The choices then have such paths too.
 */
- (id)initWithFolderNamed:(NSString *)name programs:(NSDictionary *)programs;

/** The product as it calls itself, or nil. */
@property (nonatomic, readonly) NSString *displayName;
@property (nonatomic, readonly) NSString *version;
/** BTProgramChoice, the most likely one first; may be empty. */
@property (nonatomic, readonly) NSArray *choices;
/**
 * What its application is called: the product without version and
 * architecture, or the shortcut when it goes by another name.
 */
- (NSString *)nameForChoice:(BTProgramChoice *)choice;
/** YES when several could be meant and the person should be asked. */
@property (nonatomic, readonly) BOOL needsAnswer;
/**
 * YES when the first choice has the name of the product and no other program
 * comes as close.  Enough when the person asked for the product by its name.
 */
- (BOOL)isFirstChoiceTheProduct;
/** A product's name without version, architecture and language. */
+ (NSString *)plainNameOfProduct:(NSString *)name;

@end
