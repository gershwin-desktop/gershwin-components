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
    NSString *_iconPath;
    int _iconIndex;
}

- (id)initWithName:(NSString *)name
        extensions:(NSArray *)extensions
          iconPath:(NSString *)iconPath
         iconIndex:(int)iconIndex;

/** As the program calls it, such as "EPUB File". */
@property (nonatomic, readonly) NSString *name;
/** Lower case, without the dot, sorted. */
@property (nonatomic, readonly) NSArray *extensions;
/**
 * Windows path of the file with a picture made for these documents.  Nil
 * when there is none or it is the picture of the program itself: the
 * desktop then draws a document with the application's icon on it.
 */
@property (nonatomic, readonly) NSString *iconPath;
/** Its place in that file; below zero it is a resource number. */
@property (nonatomic, readonly) int iconIndex;

/** The entry for CFBundleDocumentTypes; iconName may be nil. */
- (NSDictionary *)infoWithIconName:(NSString *)iconName;

@end

/** Finds out which documents a program said it opens when it was installed. */
@interface BTDocumentTypes : NSObject

/**
 * Reads the text of system.reg and user.reg.  Only what is opened by the
 * given program (a Windows path) counts, because Wine registers types of its
 * own.  further has extensions known from elsewhere, such as the winget
 * manifest, for programs that register nothing.
 */
+ (NSArray *)typesForProgram:(NSString *)program
              registryTexts:(NSArray *)texts
          furtherExtensions:(NSArray *)further;

/** The program a Windows command line starts. */
+ (NSString *)programOfCommandLine:(NSString *)commandLine;

@end
