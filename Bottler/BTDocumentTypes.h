/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/** One kind of document a program can open. */
@interface BTDocumentType : NSObject
{
    NSString *_name;
    NSArray *_extensions;
    NSArray *_mimeTypes;
    NSString *_iconPath;
    int _iconIndex;
    NSArray *_openArguments;
}

- (id)initWithName:(NSString *)name
        extensions:(NSArray *)extensions
         mimeTypes:(NSArray *)mimeTypes
          iconPath:(NSString *)iconPath
         iconIndex:(int)iconIndex
     openArguments:(NSArray *)openArguments;

/** As the program calls it, such as "EPUB File". */
@property (nonatomic, readonly) NSString *name;
/** Lower case, without the dot, sorted. */
@property (nonatomic, readonly) NSArray *extensions;
/** Sorted; empty when the program named none. */
@property (nonatomic, readonly) NSArray *mimeTypes;
/**
 * Windows path of the file with a picture made for these documents.  Nil
 * when there is none or it is the picture of the program itself: the
 * desktop then draws a document with the application's icon on it.
 */
@property (nonatomic, readonly) NSString *iconPath;
/** Its place in that file; below zero it is a resource number. */
@property (nonatomic, readonly) int iconIndex;

/**
 * What the program is given for a document when that is more than the
 * document, with "%1" in its place; otherwise nil.
 */
@property (nonatomic, readonly) NSArray *openArguments;

/** The entry for NSTypes in the Info.plist; iconName may be nil. */
- (NSDictionary *)infoWithIconName:(NSString *)iconName;

@end

/** Finds out which documents a program said it opens when it was installed. */
@interface BTDocumentTypes : NSObject

/**
 * Reads the text of system.reg and user.reg.  Only what is opened by the
 * given program (a Windows path) counts, because Wine registers types of its
 * own.  Empty for a program that registers nothing.
 */
+ (NSArray *)typesForProgram:(NSString *)program
              registryTexts:(NSArray *)texts;

/** What follows the program in a registered command, as openArguments. */
+ (NSArray *)openArgumentsOfCommandLine:(NSString *)commandLine;
/** The program a Windows command line starts. */
+ (NSString *)programOfCommandLine:(NSString *)commandLine;
/** Takes "C:\Folder\file.exe",2 apart, the way the registry names icons. */
+ (void)readIcon:(NSString *)text path:(NSString **)path index:(int *)index;

@end
