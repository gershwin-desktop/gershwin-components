/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTDocumentIcons.h"
#import "BTDocumentTypes.h"
#import "BTIconFile.h"
#import "BTPrefix.h"

NSString * const BTDocumentIconsErrorDomain = @"io.github.gershwin-desktop.Bottler.DocumentIcons";

@implementation BTDocumentIcons

+ (NSArray *)infosForTypes:(NSArray *)types
                    prefix:(BTPrefix *)prefix
                 resources:(NSString *)folder
                     error:(NSError **)error
{
    /* Programs name the same icon for dozens of types, and large programs
       take a while to read. */
    NSMutableDictionary *pictures = [NSMutableDictionary dictionary];
    NSMutableDictionary *names = [NSMutableDictionary dictionary];
    NSMutableArray *infos = [NSMutableArray array];
    for (BTDocumentType *type in types) {
        NSString *path = [type iconPath] != nil ? [prefix pathForWindowsPath:[type iconPath]] : nil;
        NSString *name = nil;
        if (path != nil) {
            NSString *key = [NSString stringWithFormat:@"%d %@", [type iconIndex], path];
            id picture = [pictures objectForKey:key];
            if (picture == nil) {
                picture = [BTIconFile PNGDataOfIcon:[type iconIndex] inFile:path] ?: (id)[NSNull null];
                [pictures setObject:picture forKey:key];
            }
            if (picture != [NSNull null]) {
                name = [names objectForKey:picture];
                if (name == nil) {
                    name = [NSString stringWithFormat:@"Document-%lu.png", (unsigned long)[names count] + 1];
                    NSString *file = [folder stringByAppendingPathComponent:name];
                    if (![picture writeToFile:file atomically:YES]) {
                        if (error != NULL) {
                            *error = [NSError errorWithDomain:BTDocumentIconsErrorDomain code:1 userInfo:@{
                                NSLocalizedDescriptionKey: [NSString stringWithFormat:
                                    NSLocalizedString(@"The file \"%@\" could not be written.", @"Error with a path"),
                                    file]}];
                        }
                        return nil;
                    }
                    [names setObject:name forKey:picture];
                }
            }
        }
        [infos addObject:[type infoWithIconName:name]];
    }
    return infos;
}

@end
