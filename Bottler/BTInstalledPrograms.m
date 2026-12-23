/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTInstalledPrograms.h"
#import "BTDocumentTypes.h"
#import "BTShortcut.h"

static NSString *replaced(NSString *text, NSString *pattern)
{
    return [text stringByReplacingOccurrencesOfString:pattern withString:@" "
                                              options:NSRegularExpressionSearch | NSCaseInsensitiveSearch
                                                range:NSMakeRange(0, [text length])];
}

/* What stays the same when a product names itself with and without version,
   architecture or scope: "Notepad++ (64-bit x64)" and "Notepad++". */
static NSArray *wordsOfName(NSString *name)
{
    NSString *text = replaced([name lowercaseString] ?: @"", @"\\([^)]*\\)");
    text = replaced(text, @"\\b(v?[0-9]+(\\.[0-9]+)+|x64|x86|64-bit|32-bit|version|release|user|machine)\\b");
    NSCharacterSet *letters = [NSCharacterSet alphanumericCharacterSet];
    NSMutableArray *words = [NSMutableArray array];
    NSScanner *scanner = [NSScanner scannerWithString:text];
    [scanner setCharactersToBeSkipped:nil];
    while (![scanner isAtEnd]) {
        NSString *word = nil;
        [scanner scanUpToCharactersFromSet:letters intoString:NULL];
        if ([scanner scanCharactersFromSet:letters intoString:&word]) {
            if ([scanner scanString:@"++" intoString:NULL]) {
                word = [word stringByAppendingString:@"++"];
            }
            [words addObject:word];
        }
    }
    return words;
}

/* The same for the eyes: spelled as the product spells it. */
static NSString *plainName(NSString *name)
{
    NSString *text = replaced(name, @"\\s*\\([^)]*\\)");
    text = replaced(text, @"(?i)[\\s,-]+((version|release|v)\\s*)?v?[0-9]+(\\.[0-9]+)+.*$");
    text = replaced(text, @"(?i)\\s+(x64|x86|64-bit|32-bit)$");
    return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
}

static BOOL beginsWith(NSArray *words, NSArray *start)
{
    return [start count] > 0 && [start count] <= [words count]
        && [[words subarrayWithRange:NSMakeRange(0, [start count])] isEqual:start];
}

/* As "Firefox" for "Mozilla Firefox". */
static BOOL endsWith(NSArray *words, NSArray *end)
{
    return [end count] > 0 && [end count] <= [words count]
        && [[words subarrayWithRange:NSMakeRange([words count] - [end count], [end count])] isEqual:end];
}

static NSString *textValue(NSDictionary *entry, NSString *name)
{
    id value = [entry objectForKey:name];
    return [value isKindOfClass:[NSString class]] && [value length] > 0 ? value : nil;
}

static BOOL isOne(NSDictionary *entry, NSString *name)
{
    id value = [entry objectForKey:name];
    return [value isKindOfClass:[NSNumber class]] && [value intValue] == 1;
}

static NSString *fileNameOf(NSString *windowsPath)
{
    return [[windowsPath componentsSeparatedByString:@"\\"] lastObject];
}

static NSString *folderOf(NSString *windowsPath)
{
    NSRange last = [windowsPath rangeOfString:@"\\" options:NSBackwardsSearch];
    return last.location == NSNotFound ? @"" : [windowsPath substringToIndex:last.location];
}

/* A name the way Wine writes it into a short one. */
static NSString *shortened(NSString *text)
{
    NSCharacterSet *replaced = [NSCharacterSet characterSetWithCharactersInString:@"*?<>|\"+=,;[] ~."];
    return [[[text componentsSeparatedByCharactersInSet:replaced] componentsJoinedByString:@"_"] uppercaseString];
}

/* Whether a name such as "PXCE~QZ3.EXE" can stand for the long one.  What
   follows the tilde is left to programOfTarget, which wants only one to fit. */
static BOOL standsFor(NSString *name, NSString *longName)
{
    if ([name caseInsensitiveCompare:longName] == NSOrderedSame) {
        return YES;
    }
    NSRange tilde = [name rangeOfString:@"~"];
    if (tilde.location == NSNotFound || tilde.location == 0) {
        return NO;
    }
    NSString *ending = shortened([longName pathExtension]);
    return [shortened([longName stringByDeletingPathExtension])
               hasPrefix:[[name substringToIndex:tilde.location] uppercaseString]]
        && [[[name pathExtension] uppercaseString] isEqual:[ending substringToIndex:MIN([ending length], (NSUInteger)3)]];
}

/* The program a shortcut means, or nil.  Windows Installer writes short names
   into shortcuts; one that fits several programs says nothing. */
static NSString *programOfTarget(NSString *target, NSDictionary *known)
{
    NSString *program = [known objectForKey:[target lowercaseString] ?: @""];
    if (program != nil || [target rangeOfString:@"~"].length == 0) {
        return program;
    }
    NSArray *names = [target componentsSeparatedByString:@"\\"];
    for (NSString *path in [known allValues]) {
        NSArray *longNames = [path componentsSeparatedByString:@"\\"];
        BOOL fits = [longNames count] == [names count];
        for (NSUInteger i = 0; fits && i < [names count]; i++) {
            fits = standsFor([names objectAtIndex:i], [longNames objectAtIndex:i]);
        }
        if (fits && program != nil) {
            return nil;
        }
        if (fits) {
            program = path;
        }
    }
    return program;
}

/* What the choice between them needs. */
@interface BTProgramChoice ()

@property (nonatomic, assign) BOOL isWindowProgram;
@property (nonatomic, assign) BOOL isShownIcon;
@property (nonatomic, assign) BOOL isOnDesktop;
@property (nonatomic, assign) int nameMatch;
/* Folders between it and the top. */
@property (nonatomic, assign) int depth;

@end

@implementation BTProgramChoice

@synthesize name = _name;
@synthesize program = _program;
@synthesize arguments = _arguments;
@synthesize workingFolder = _workingFolder;
@synthesize iconPath = _iconPath;
@synthesize iconIndex = _iconIndex;
@synthesize isWindowProgram = _isWindowProgram;
@synthesize isShownIcon = _isShownIcon;
@synthesize isOnDesktop = _isOnDesktop;
@synthesize nameMatch = _nameMatch;
@synthesize depth = _depth;

- (id)initWithName:(NSString *)name program:(NSString *)program isWindowProgram:(BOOL)isWindowProgram
{
    self = [super init];
    if (self != nil) {
        _name = [name copy];
        _program = [program copy];
        _arguments = [[NSArray alloc] init];
        _iconPath = [program copy];
        _isWindowProgram = isWindowProgram;
    }
    return self;
}

- (void)dealloc
{
    [_name release];
    [_program release];
    [_arguments release];
    [_workingFolder release];
    [_iconPath release];
    [super dealloc];
}

- (void)takeFromShortcut:(BTShortcut *)shortcut
{
    [_arguments release];
    _arguments = [[BTShortcut argumentsInText:[shortcut arguments]] copy];
    [_workingFolder release];
    _workingFolder = [[shortcut workingFolder] copy];
    if ([shortcut iconPath] != nil) {
        [self setIconPath:[shortcut iconPath] index:[shortcut iconIndex]];
    }
}

- (void)setIconPath:(NSString *)path index:(int)index
{
    [_iconPath autorelease];
    _iconPath = [path copy];
    _iconIndex = index;
}

/* What decides before the length of the name does. */
- (NSArray *)rank
{
    return @[@(_isWindowProgram), @(-_depth), @(_isShownIcon), @(_nameMatch), @([_arguments count] == 0), @(_isOnDesktop)];
}

- (NSComparisonResult)compareLikelihood:(BTProgramChoice *)other
{
    NSArray *mine = [self rank];
    NSArray *others = [other rank];
    for (NSUInteger i = 0; i < [mine count]; i++) {
        NSComparisonResult result = [[others objectAtIndex:i] compare:[mine objectAtIndex:i]];
        if (result != NSOrderedSame) {
            return result;
        }
    }
    if ([_name length] != [other->_name length]) {
        return [_name length] < [other->_name length] ? NSOrderedAscending : NSOrderedDescending;
    }
    return [_name compare:other->_name];
}

@end

@implementation BTInstalledPrograms

@synthesize displayName = _displayName;
@synthesize version = _version;
@synthesize choices = _choices;
@synthesize needsAnswer = _needsAnswer;

- (void)dealloc
{
    [_displayName release];
    [_version release];
    [_choices release];
    [super dealloc];
}

/* The entry of the product itself.  Some installers register their parts
   too: those are hidden, belong to another entry or were installed by the
   Windows installer on behalf of a larger one. */
static NSDictionary *mainEntry(NSArray *entries)
{
    NSDictionary *best = nil;
    for (NSDictionary *entry in entries) {
        if (textValue(entry, @"displayname") == nil || isOne(entry, @"systemcomponent")
            || [entry objectForKey:@"parentkeyname"] != nil) {
            continue;
        }
        BOOL isPart = isOne(entry, @"windowsinstaller");
        BOOL bestIsPart = isOne(best, @"windowsinstaller");
        if (best == nil || (bestIsPart && !isPart) || (bestIsPart == isPart && [entry count] > [best count])) {
            best = entry;
        }
    }
    return best;
}

static BOOL isUninstaller(NSString *program, NSString *registered)
{
    NSString *name = [fileNameOf(program) lowercaseString];
    return (registered != nil && [program caseInsensitiveCompare:registered] == NSOrderedSame)
        || [name hasPrefix:@"unins"];
}

/* The program that removes the product.  With arguments it is often the
   program itself, which can remove itself too. */
static NSString *uninstallProgram(NSDictionary *entry)
{
    NSString *line = [textValue(entry, @"uninstallstring")
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSString *program = [BTDocumentTypes programOfCommandLine:line];
    NSString *plain = [line stringByReplacingOccurrencesOfString:@"\"" withString:@""];
    return program != nil && [plain length] == [program length] ? program : nil;
}

- (id)initWithShortcuts:(NSDictionary *)shortcuts
               programs:(NSDictionary *)programs
       uninstallEntries:(NSArray *)entries
{
    self = [super init];
    if (self == nil) {
        return nil;
    }
    NSDictionary *entry = mainEntry(entries);
    _displayName = [textValue(entry, @"displayname") copy];
    _version = [textValue(entry, @"displayversion") copy];
    NSMutableDictionary *known = [NSMutableDictionary dictionary];
    for (NSString *path in programs) {
        [known setObject:path forKey:[path lowercaseString]];
    }
    int iconIndex = 0;
    NSString *icon = nil;
    [BTDocumentTypes readIcon:textValue(entry, @"displayicon") path:&icon index:&iconIndex];
    NSString *uninstaller = uninstallProgram(entry);
    NSArray *product = wordsOfName(_displayName);

    NSMutableDictionary *found = [NSMutableDictionary dictionary];
    for (NSString *path in [[shortcuts allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        BTShortcut *shortcut = [shortcuts objectForKey:path];
        NSString *program = programOfTarget([shortcut target], known);
        if (program == nil || isUninstaller(program, uninstaller)) {
            continue;
        }
        NSString *name = [[path lastPathComponent] stringByDeletingPathExtension];
        NSArray *words = wordsOfName(name);
        int match = [words isEqual:product] ? 3 : beginsWith(product, words) || endsWith(product, words) ? 2
            : beginsWith(words, product) ? 1 : 0;
        BOOL onDesktop = [[path lowercaseString] rangeOfString:@"/desktop/"].length > 0;
        NSString *key = [NSString stringWithFormat:@"%@\n%@", program, [shortcut arguments]];
        BTProgramChoice *choice = [found objectForKey:key];
        if (choice == nil) {
            choice = [[[BTProgramChoice alloc] initWithName:name program:program
                isWindowProgram:[[programs objectForKey:program] boolValue]] autorelease];
            [choice takeFromShortcut:shortcut];
            [choice setIsShownIcon:icon != nil && [program caseInsensitiveCompare:icon] == NSOrderedSame];
            [found setObject:choice forKey:key];
        }
        [choice setIsOnDesktop:[choice isOnDesktop] || onDesktop];
        [choice setNameMatch:MAX([choice nameMatch], match)];
    }
    NSMutableArray *choices = [NSMutableArray arrayWithArray:
        [[found allValues] sortedArrayUsingSelector:@selector(compareLikelihood:)]];
    if ([choices count] == 0) {
        BTProgramChoice *choice = [self choiceWithoutShortcutOfEntry:entry icon:icon iconIndex:iconIndex
                                                         uninstaller:uninstaller known:known programs:programs];
        if (choice != nil) {
            [choices addObject:choice];
        }
    }

    NSMutableArray *window = [NSMutableArray array];
    NSMutableSet *different = [NSMutableSet set];
    for (BTProgramChoice *choice in choices) {
        if ([choice isWindowProgram]) {
            [window addObject:choice];
            [different addObject:[choice program]];
        }
    }
    /* Whether one is on the desktop too is no reason to be sure. */
    NSRange sure = NSMakeRange(0, 5);
    _needsAnswer = [different count] > 1 || ([window count] > 1
        && [[[[window objectAtIndex:0] rank] subarrayWithRange:sure]
            isEqual:[[[window objectAtIndex:1] rank] subarrayWithRange:sure]]);
    _choices = [choices copy];
    return self;
}

- (id)initWithFolderNamed:(NSString *)folderName programs:(NSDictionary *)programs
{
    self = [super init];
    if (self == nil) {
        return nil;
    }
    _displayName = [folderName copy];
    NSString *product = [wordsOfName(folderName) componentsJoinedByString:@""];
    NSMutableArray *choices = [NSMutableArray array];
    NSUInteger windows = 0;
    int top = INT_MAX;
    for (NSString *path in programs) {
        NSString *file = [path lastPathComponent];
        if ([[file lowercaseString] hasPrefix:@"unins"]) {
            continue;
        }
        NSString *name = [file stringByDeletingPathExtension];
        BTProgramChoice *choice = [[[BTProgramChoice alloc] initWithName:name program:path
            isWindowProgram:[[programs objectForKey:path] boolValue]] autorelease];
        NSString *word = [wordsOfName(name) componentsJoinedByString:@""];
        if ([word length] > 0 && [product length] > 0) {
            [choice setNameMatch:[word isEqual:product] ? 3 : [product hasPrefix:word] ? 2 : [word hasPrefix:product] ? 1 : 0];
        }
        [choice setDepth:(int)[[path pathComponents] count]];
        [choices addObject:choice];
        if ([choice isWindowProgram]) {
            top = MIN(top, [choice depth]);
        }
    }
    [choices sortUsingSelector:@selector(compareLikelihood:)];
    for (BTProgramChoice *choice in choices) {
        windows += [choice isWindowProgram] && [choice depth] == top ? 1 : 0;
    }
    _needsAnswer = windows > 1 && [[choices objectAtIndex:0] nameMatch] < 3;
    _choices = [choices copy];
    return self;
}

- (BOOL)isFirstChoiceTheProduct
{
    BTProgramChoice *first = [_choices count] == 0 ? nil : [_choices objectAtIndex:0];
    if ([first nameMatch] < 2) {
        return NO;
    }
    for (BTProgramChoice *choice in _choices) {
        if ([choice nameMatch] >= [first nameMatch] && ![[choice program] isEqual:[first program]]) {
            return NO;
        }
    }
    return YES;
}

+ (NSString *)plainNameOfProduct:(NSString *)name
{
    NSString *plain = plainName(name);
    return [plain length] > 0 ? plain : name;
}

- (NSString *)nameForChoice:(BTProgramChoice *)choice
{
    BOOL isProduct = [choice nameMatch] == 3 || [[choice name] isEqual:_displayName]
        || ([choice nameMatch] > 0 && choice == [_choices objectAtIndex:0]);
    NSString *name = plainName(isProduct ? _displayName : [choice name]);
    return [name length] > 0 ? name : [choice name];
}

- (BTProgramChoice *)choiceWithoutShortcutOfEntry:(NSDictionary *)entry
                                             icon:(NSString *)icon
                                        iconIndex:(int)iconIndex
                                      uninstaller:(NSString *)uninstaller
                                            known:(NSDictionary *)known
                                         programs:(NSDictionary *)programs
{
    NSString *program = [known objectForKey:[icon lowercaseString] ?: @""];
    /* Large installers show their own kept copy as the icon. */
    if (program != nil && [[programs objectForKey:program] boolValue] && !isUninstaller(program, uninstaller)
        && [[program lowercaseString] rangeOfString:@"\\package cache\\"].length == 0) {
        return [[[BTProgramChoice alloc] initWithName:_displayName program:program isWindowProgram:YES] autorelease];
    }
    NSString *folder = [textValue(entry, @"installlocation")
        stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"\"\\ "]];
    NSString *product = [wordsOfName(_displayName) componentsJoinedByString:@""];
    if (folder == nil || [product length] == 0) {
        return nil;
    }
    for (NSString *path in [[programs allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        NSString *name = [fileNameOf(path) stringByDeletingPathExtension];
        if ([folderOf(path) caseInsensitiveCompare:folder] == NSOrderedSame
            && [[wordsOfName(name) componentsJoinedByString:@""] isEqual:product]) {
            BTProgramChoice *choice = [[[BTProgramChoice alloc] initWithName:_displayName program:path
                isWindowProgram:[[programs objectForKey:path] boolValue]] autorelease];
            if (icon != nil) {
                [choice setIconPath:icon index:iconIndex];
            }
            return choice;
        }
    }
    return nil;
}

@end
