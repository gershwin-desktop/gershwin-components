/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTBundleWriter.h"
#import "BTBundleKeys.h"
#import "BTMenuKeys.h"

#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

NSString * const BTBundleWriterErrorDomain = @"io.github.gershwin-desktop.Bottler.BundleWriter";

static BOOL fail(NSError **error, NSString *text)
{
    if (error != NULL) {
        *error = [NSError errorWithDomain:BTBundleWriterErrorDomain
                                     code:1
                                 userInfo:@{NSLocalizedDescriptionKey: text}];
    }
    return NO;
}

@implementation BTBundleWriter

@synthesize name = _name;

+ (NSString *)fileNameForName:(NSString *)name
{
    NSMutableCharacterSet *unwanted = [[[NSCharacterSet controlCharacterSet] mutableCopy] autorelease];
    [unwanted addCharactersInString:@"/:\\"];
    NSString *text = [[name componentsSeparatedByCharactersInSet:unwanted] componentsJoinedByString:@" "];
    while ([text rangeOfString:@"  "].length > 0) {
        text = [text stringByReplacingOccurrencesOfString:@"  " withString:@" "];
    }
    text = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    while ([text hasPrefix:@"."]) {
        text = [text substringFromIndex:1];
    }
    return text;
}

- (id)initWithName:(NSString *)name folder:(NSString *)folder
{
    self = [super init];
    if (self != nil) {
        [self setName:name];
        _folder = [folder copy];
        _work = [[folder stringByAppendingPathComponent:
                  [NSString stringWithFormat:@".%@.installing-%d", _name, getpid()]] copy];
    }
    return self;
}

- (void)dealloc
{
    [_name release];
    [_folder release];
    [_work release];
    [super dealloc];
}

- (void)setName:(NSString *)name
{
    NSString *fileName = [[BTBundleWriter fileNameForName:name] copy];
    [_name release];
    _name = fileName;
}

- (NSString *)destination
{
    return [_folder stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.app", _name]];
}

- (NSString *)resources
{
    return [_work stringByAppendingPathComponent:@"Resources"];
}

- (NSString *)windowsDirectory
{
    return [[self resources] stringByAppendingPathComponent:BTWindowsFolderName];
}

- (BOOL)checkDestinationWithError:(NSError **)error
{
    if ([[NSFileManager defaultManager] fileExistsAtPath:[self destination]]) {
        return fail(error, [NSString stringWithFormat:
            NSLocalizedString(@"\"%@\" is already in your Applications folder.", @"Error with a program name"), _name]);
    }
    return YES;
}

- (BOOL)beginWithError:(NSError **)error
{
    if ([_name length] == 0) {
        return fail(error, NSLocalizedString(@"The program has no usable name.", @"Error"));
    }
    return [self checkDestinationWithError:error]
        && [[NSFileManager defaultManager] createDirectoryAtPath:[self windowsDirectory]
                                     withIntermediateDirectories:YES
                                                      attributes:nil
                                                           error:error];
}

/* Foundation says only that writing failed, not why. */
- (BOOL)writeResource:(NSData *)data name:(NSString *)name error:(NSError **)error
{
    NSString *path = [[self resources] stringByAppendingPathComponent:name];
    return [data writeToFile:path options:NSDataWritingAtomic error:NULL]
        || fail(error, [NSString stringWithFormat:
            NSLocalizedString(@"\"%@\" cannot be written.", @"Error with a path"), path]);
}

/* The launcher looks for its texts in its own application.  Only for these:
   what Bottler says about itself in InfoPlist.strings is not true of others. */
- (BOOL)copyTextsFromFolder:(NSString *)folder error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *name in [fm contentsOfDirectoryAtPath:folder error:error]) {
        if (![[name pathExtension] isEqual:@"lproj"]) {
            continue;
        }
        NSString *language = [[self resources] stringByAppendingPathComponent:name];
        if (![fm createDirectoryAtPath:language withIntermediateDirectories:YES attributes:nil error:error]
            || ![fm copyItemAtPath:[[folder stringByAppendingPathComponent:name]
                                       stringByAppendingPathComponent:@"Localizable.strings"]
                            toPath:[language stringByAppendingPathComponent:@"Localizable.strings"]
                             error:error]) {
            return NO;
        }
    }
    return YES;
}

- (BOOL)writeInfo:(NSDictionary *)info
          iconPNG:(NSData *)icon
         launcher:(NSString *)launcherPath
            error:(NSError **)error
{
    NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary:info];
    NSString *program = [[[info objectForKey:BTProgramKey] componentsSeparatedByString:@"\\"] lastObject];
    [all setObject:_name forKey:@"NSExecutable"];
    [all setObject:_name forKey:@"ApplicationName"];
    [all setObject:_name forKey:@"CFBundleName"];
    [all setObject:@"8.0" forKey:@"NSAppVersion"];
    /* Wine names the class of every window after the program's file. */
    if ([[info objectForKey:BTConsoleKey] boolValue]) {
        program = BTConsoleWindowProgram;
    }
    [all setObject:[program lowercaseString] forKey:@"GSX11WindowClass"];
    if (icon != nil) {
        NSString *iconName = [_name stringByAppendingPathExtension:@"png"];
        if (![self writeResource:icon name:iconName error:error]) {
            return NO;
        }
        [all setObject:iconName forKey:@"NSIcon"];
    }
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:all
                                                              format:NSPropertyListXMLFormat_v1_0
                                                             options:0
                                                               error:error];
    if (data == nil || ![self writeResource:data name:@"Info.plist" error:error]) {
        return NO;
    }
    NSString *menus = [[launcherPath stringByDeletingLastPathComponent]
        stringByAppendingPathComponent:BTWindowsMenusFolderName];
    if (![[NSFileManager defaultManager]
            copyItemAtPath:menus
                    toPath:[[self resources] stringByAppendingPathComponent:BTWindowsMenusFolderName]
                     error:error]) {
        return NO;
    }
    if (![self copyTextsFromFolder:[launcherPath stringByDeletingLastPathComponent] error:error]) {
        return NO;
    }
    NSString *launcher = [_work stringByAppendingPathComponent:_name];
    if (![[NSFileManager defaultManager] copyItemAtPath:launcherPath toPath:launcher error:error]) {
        return NO;
    }
    if (chmod([launcher fileSystemRepresentation], 0755) != 0) {
        return fail(error, [NSString stringWithUTF8String:strerror(errno)]);
    }
    return YES;
}

- (BOOL)finishWithError:(NSError **)error
{
    /* Checked again: the installation may have taken minutes. */
    return [self checkDestinationWithError:error]
        && [[NSFileManager defaultManager] moveItemAtPath:_work toPath:[self destination] error:error];
}

- (void)discard
{
    [[NSFileManager defaultManager] removeItemAtPath:_work error:NULL];
}

@end
