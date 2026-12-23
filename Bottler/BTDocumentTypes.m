/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTDocumentTypes.h"
#import "BTRegistryText.h"
#import "BTShortcut.h"

/* Files that are programs or parts of the system.  A program that claims
   them must not get them from the desktop. */
static BOOL isDocumentExtension(NSString *extension)
{
    NSCharacterSet *unwanted = [NSCharacterSet characterSetWithCharactersInString:@"/\\ *?\"."];
    return [extension length] > 0 && [extension rangeOfCharacterFromSet:unwanted].length == 0
        && ![@[@"exe", @"dll", @"msi", @"bat", @"cmd", @"com", @"lnk", @"sys", @"scr", @"ocx"]
              containsObject:extension];
}

/* ".TXT" as "txt", or nil for what is no extension of documents. */
static NSString *extensionOfKey(NSString *key)
{
    if (![key hasPrefix:@"."]) {
        return nil;
    }
    NSString *extension = [[key substringFromIndex:1] lowercaseString];
    return isDocumentExtension(extension) ? extension : nil;
}

@implementation BTDocumentType

@synthesize name = _name;
@synthesize extensions = _extensions;
@synthesize mimeTypes = _mimeTypes;
@synthesize iconPath = _iconPath;
@synthesize iconIndex = _iconIndex;
@synthesize openArguments = _openArguments;

- (id)initWithName:(NSString *)name
        extensions:(NSArray *)extensions
         mimeTypes:(NSArray *)mimeTypes
          iconPath:(NSString *)iconPath
         iconIndex:(int)iconIndex
     openArguments:(NSArray *)openArguments
{
    self = [super init];
    if (self != nil) {
        _name = [name copy];
        _extensions = [[extensions sortedArrayUsingSelector:@selector(compare:)] copy];
        _mimeTypes = [[mimeTypes sortedArrayUsingSelector:@selector(compare:)] copy];
        _iconPath = [iconPath copy];
        _iconIndex = iconIndex;
        _openArguments = [openArguments copy];
    }
    return self;
}

- (void)dealloc
{
    [_name release];
    [_extensions release];
    [_mimeTypes release];
    [_iconPath release];
    [_openArguments release];
    [super dealloc];
}

- (NSDictionary *)infoWithIconName:(NSString *)iconName
{
    /* The desktop prefers any editor to a viewer.  As a viewer, a Windows
       program is offered for its documents but takes none away from the
       desktop's own applications. */
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithObjectsAndKeys:
        _name, @"NSName", _name, @"NSHumanReadableName", @"Viewer", @"NSRole",
        _extensions, @"NSUnixExtensions", nil];
    if ([_mimeTypes count] > 0) {
        [info setObject:_mimeTypes forKey:@"NSMIMETypes"];
    }
    if (iconName != nil) {
        [info setObject:iconName forKey:@"NSIcon"];
    }
    return info;
}

@end

/* What the registry says about the contents of files with these extensions. */
static NSArray *mimeTypesOf(NSArray *extensions, NSDictionary *keys)
{
    NSMutableSet *types = [NSMutableSet set];
    for (NSString *extension in extensions) {
        id type = [[keys objectForKey:[@"." stringByAppendingString:extension]] objectForKey:@"content type"];
        if ([type isKindOfClass:[NSString class]] && [type rangeOfString:@"/"].length > 0) {
            [types addObject:[type lowercaseString]];
        }
    }
    return [types allObjects];
}

@implementation BTDocumentTypes

+ (NSString *)programOfCommandLine:(NSString *)commandLine
{
    NSString *line = [commandLine stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if ([line hasPrefix:@"\""]) {
        NSArray *parts = [line componentsSeparatedByString:@"\""];
        return [parts objectAtIndex:1];
    }
    /* Without quotes a path with spaces ends where the program's name does. */
    NSRange end = [line rangeOfString:@".exe" options:NSCaseInsensitiveSearch];
    if (end.location != NSNotFound) {
        return [line substringToIndex:NSMaxRange(end)];
    }
    return line;
}

+ (NSArray *)openArgumentsOfCommandLine:(NSString *)commandLine
{
    NSRange program = [commandLine rangeOfString:[self programOfCommandLine:commandLine] ?: @""];
    if (program.length == 0) {
        return nil;
    }
    NSString *rest = [commandLine substringFromIndex:NSMaxRange(program)];
    if ([rest hasPrefix:@"\""]) {
        rest = [rest substringFromIndex:1];
    }
    NSMutableArray *arguments = [NSMutableArray array];
    BOOL hasDocument = NO;
    for (NSString *argument in [BTShortcut argumentsInText:rest]) {
        NSString *own = [argument stringByReplacingOccurrencesOfString:@"%L" withString:@"%1"
                                                               options:NSCaseInsensitiveSearch
                                                                 range:NSMakeRange(0, [argument length])];
        /* Windows fills these with further words, which a document has not. */
        if ([own length] == 2 && [own hasPrefix:@"%"] && ![own isEqual:@"%1"]) {
            continue;
        }
        hasDocument = hasDocument || [own rangeOfString:@"%1"].length > 0;
        [arguments addObject:own];
    }
    return hasDocument && ![arguments isEqual:@[@"%1"]] ? arguments : nil;
}

+ (void)addExtension:(NSString *)extension ofClass:(NSString *)name to:(NSMutableDictionary *)classes
{
    NSMutableSet *extensions = [classes objectForKey:[name lowercaseString]];
    if (extension != nil) {
        [extensions addObject:extension];
    }
}

+ (void)readIcon:(NSString *)text path:(NSString **)path index:(int *)number
{
    NSRange comma = [text rangeOfString:@"," options:NSBackwardsSearch];
    NSString *last = comma.location == NSNotFound ? @"" : [text substringFromIndex:NSMaxRange(comma)];
    NSScanner *scanner = [NSScanner scannerWithString:last ?: @""];
    int value = 0;
    /* A folder may have a comma in its name. */
    BOOL hasNumber = [scanner scanInt:&value] && [scanner isAtEnd];
    NSString *file = hasNumber ? [text substringToIndex:comma.location] : text;
    *number = hasNumber ? value : 0;
    file = [file stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"\" "]];
    *path = [file length] > 0 ? file : nil;
}

+ (NSArray *)typesForProgram:(NSString *)program
              registryTexts:(NSArray *)texts
{
    /* The person's own settings come last and win, as on Windows. */
    NSMutableDictionary *keys = [NSMutableDictionary dictionary];
    for (NSString *text in texts) {
        NSDictionary *found = [BTRegistryText valuesInText:text belowKey:@"Software\\Classes\\"];
        for (NSString *key in found) {
            NSMutableDictionary *values = [keys objectForKey:[key lowercaseString]];
            if (values == nil) {
                values = [NSMutableDictionary dictionary];
                [keys setObject:values forKey:[key lowercaseString]];
            }
            [values addEntriesFromDictionary:[found objectForKey:key]];
        }
    }

    NSMutableDictionary *classes = [NSMutableDictionary dictionary];
    NSString *suffix = @"\\shell\\open\\command";
    NSString *fileName = [[[program componentsSeparatedByString:@"\\"] lastObject] lowercaseString];
    NSString *own = [@"applications\\" stringByAppendingString:fileName];
    for (NSString *key in keys) {
        if ([key hasSuffix:suffix]) {
            NSString *name = [key substringToIndex:[key length] - [suffix length]];
            NSString *command = [[keys objectForKey:key] objectForKey:@""];
            if (![name isEqual:own] && [command isKindOfClass:[NSString class]]
                && [[self programOfCommandLine:command] caseInsensitiveCompare:program] == NSOrderedSame) {
                [classes setObject:[NSMutableSet set] forKey:name];
            }
        }
    }
    NSMutableSet *unnamed = [NSMutableSet set];
    for (NSString *key in keys) {
        NSArray *parts = [key componentsSeparatedByString:@"\\"];
        NSString *extension = extensionOfKey([parts objectAtIndex:0]);
        NSDictionary *values = [keys objectForKey:key];
        if (extension != nil && [parts count] == 1 && [[values objectForKey:@""] isKindOfClass:[NSString class]]) {
            [self addExtension:extension ofClass:[values objectForKey:@""] to:classes];
        } else if (extension != nil && [parts count] == 2 && [[parts lastObject] isEqual:@"openwithprogids"]) {
            for (NSString *name in values) {
                [self addExtension:extension ofClass:name to:classes];
            }
        } else if ([key isEqual:[own stringByAppendingString:@"\\supportedtypes"]]) {
            for (NSString *name in values) {
                NSString *supported = extensionOfKey(name);
                if (supported != nil) {
                    [unnamed addObject:supported];
                }
            }
        }
    }

    /* What a program can open, for the person to choose in the settings of
       Windows.  Often all there is unless types were ticked in the installer. */
    for (NSString *text in texts) {
        NSDictionary *offers = [BTRegistryText valuesInText:text ofKeysEndingWith:@"\\Capabilities\\FileAssociations"];
        for (NSDictionary *offer in [offers allValues]) {
            for (NSString *name in offer) {
                if ([[offer objectForKey:name] isKindOfClass:[NSString class]]) {
                    [self addExtension:extensionOfKey(name) ofClass:[offer objectForKey:name] to:classes];
                }
            }
        }
    }

    NSMutableArray *types = [NSMutableArray array];
    NSMutableSet *done = [NSMutableSet set];
    for (NSString *name in [[classes allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        NSMutableSet *extensions = [classes objectForKey:name];
        [extensions minusSet:done];
        if ([extensions count] == 0) {
            continue;
        }
        [done unionSet:extensions];
        id title = [[keys objectForKey:name] objectForKey:@""];
        if (![title isKindOfClass:[NSString class]] || [title length] == 0) {
            title = [[[extensions allObjects] sortedArrayUsingSelector:@selector(compare:)] objectAtIndex:0];
        }
        NSString *command = [[keys objectForKey:[name stringByAppendingString:suffix]] objectForKey:@""];
        id icon = [[keys objectForKey:[name stringByAppendingString:@"\\defaulticon"]] objectForKey:@""];
        NSString *iconPath = nil;
        int iconIndex = 0;
        if ([icon isKindOfClass:[NSString class]]) {
            [self readIcon:icon path:&iconPath index:&iconIndex];
        }
        if (iconIndex == 0 && iconPath != nil && [iconPath caseInsensitiveCompare:program] == NSOrderedSame) {
            iconPath = nil;
        }
        [types addObject:[[[BTDocumentType alloc] initWithName:title
                                                    extensions:[extensions allObjects]
                                                     mimeTypes:mimeTypesOf([extensions allObjects], keys)
                                                      iconPath:iconPath
                                                     iconIndex:iconIndex
                                                 openArguments:[self openArgumentsOfCommandLine:command]] autorelease]];
    }
    [unnamed minusSet:done];
    id ownCommand = [[keys objectForKey:[own stringByAppendingString:suffix]] objectForKey:@""];
    if (![ownCommand isKindOfClass:[NSString class]]) {
        ownCommand = nil;
    }
    for (NSString *extension in [[unnamed allObjects] sortedArrayUsingSelector:@selector(compare:)]) {
        [types addObject:[[[BTDocumentType alloc] initWithName:extension
                                                    extensions:@[extension]
                                                     mimeTypes:mimeTypesOf(@[extension], keys)
                                                      iconPath:nil
                                                     iconIndex:0
                                                 openArguments:[self openArgumentsOfCommandLine:ownCommand]] autorelease]];
    }
    return types;
}

@end
