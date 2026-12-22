/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTPartScript.h"
#include <ctype.h>
#include <fnmatch.h>

NSString * const BTPartScriptErrorDomain = @"BTPartScriptErrorDomain";

static const NSUInteger kMaxScriptSize = 16 * 1024 * 1024;
static const NSUInteger kMaxCommandsPerVerb = 50000;
static const NSUInteger kMaxCallDepth = 6;

#pragma mark Reading the shell's words

/* A word of a command.  Quotes are removed; the marks of variables stay. */
@interface BTShellWord : NSObject
{
@public
    NSString *text;
    BOOL quoted;
}
@end

@implementation BTShellWord

- (void)dealloc
{
    [text release];
    [super dealloc];
}

@end

static BTShellWord *Word(NSString *text, BOOL quoted)
{
    BTShellWord *word = [[[BTShellWord alloc] init] autorelease];
    word->text = [text copy];
    word->quoted = quoted;
    return word;
}

/* The end of ${...}, $(...) or `...` that starts at i. */
static NSUInteger EndOfExpansion(const unichar *c, NSUInteger i, NSUInteger length)
{
    if (c[i] == '`')
    {
        for (i++; i < length && c[i] != '`'; i++)
        {
        }
        return i < length ? i + 1 : length;
    }
    unichar open = c[i + 1];
    unichar close = open == '{' ? '}' : ')';
    NSUInteger depth = 0;
    for (i++; i < length; i++)
    {
        if (c[i] == '\\')
        {
            i++;
        }
        else if (c[i] == '\'' && open == '(')
        {
            for (i++; i < length && c[i] != '\''; i++)
            {
            }
        }
        else if (c[i] == open)
        {
            depth++;
        }
        else if (c[i] == close && --depth == 0)
        {
            return i + 1;
        }
    }
    return length;
}

/*
 * Splits a function body into commands, each an array of words.  Pipes and
 * lists end a command too: only the words behind a command's name matter.
 */
static NSArray *CommandsInText(NSString *source)
{
    NSUInteger length = [source length];
    NSMutableData *buffer = [NSMutableData dataWithLength:(length + 1) * sizeof(unichar)];
    unichar *c = [buffer mutableBytes];
    [source getCharacters:c range:NSMakeRange(0, length)];

    NSMutableArray *commands = [NSMutableArray array];
    NSMutableArray *words = [NSMutableArray array];
    NSMutableString *word = [NSMutableString string];
    BOOL inWord = NO;
    BOOL quoted = NO;

    for (NSUInteger i = 0; i <= length; )
    {
        unichar ch = i < length ? c[i] : '\n';
        BOOL blank = ch == ' ' || ch == '\t' || ch == '\r';
        BOOL ends = ch == '\n' || ch == ';' || ch == '|' || ch == '&' || ch == '(' || ch == ')';

        if (ch == '\\' && i + 1 < length)
        {
            if (c[i + 1] != '\n')
            {
                [word appendFormat:@"%C", c[i + 1]];
                inWord = YES;
            }
            i += 2;
        }
        else if (blank || ends)
        {
            if (ch == ')' && inWord)
            {
                /* Marks a pattern of a case statement. */
                [word appendString:@")"];
            }
            if (inWord)
            {
                [words addObject:Word(word, quoted)];
                [word setString:@""];
                inWord = NO;
                quoted = NO;
            }
            if (ends && [words count] > 0)
            {
                [commands addObject:words];
                words = [NSMutableArray array];
            }
            i++;
        }
        else if (ch == '#' && !inWord)
        {
            while (i < length && c[i] != '\n')
            {
                i++;
            }
        }
        else if (ch == '\'')
        {
            for (i++; i < length && c[i] != '\''; i++)
            {
                [word appendFormat:@"%C", c[i]];
            }
            i++;
            inWord = YES;
            quoted = YES;
        }
        else if (ch == '"')
        {
            for (i++; i < length && c[i] != '"'; )
            {
                if (c[i] == '\\' && i + 1 < length)
                {
                    [word appendFormat:@"%C", c[i + 1]];
                    i += 2;
                }
                else if (c[i] == '`' || (c[i] == '$' && i + 1 < length && (c[i + 1] == '{' || c[i + 1] == '(')))
                {
                    NSUInteger end = EndOfExpansion(c, i, length);
                    [word appendString:[source substringWithRange:NSMakeRange(i, end - i)]];
                    i = end;
                }
                else
                {
                    [word appendFormat:@"%C", c[i]];
                    i++;
                }
            }
            i++;
            inWord = YES;
            quoted = YES;
        }
        else if (ch == '`' || (ch == '$' && i + 1 < length && (c[i + 1] == '{' || c[i + 1] == '(')))
        {
            NSUInteger end = EndOfExpansion(c, i, length);
            [word appendString:[source substringWithRange:NSMakeRange(i, end - i)]];
            inWord = YES;
            i = end;
        }
        else
        {
            [word appendFormat:@"%C", ch];
            inWord = YES;
            i++;
        }
    }
    return commands;
}

#pragma mark Names

static BOOL IsLibraryName(NSString *name)
{
    static NSCharacterSet *others = nil;
    if (others == nil)
    {
        others = [[[NSCharacterSet characterSetWithCharactersInString:
            @"abcdefghijklmnopqrstuvwxyz0123456789_-+."] invertedSet] retain];
    }
    NSString *extension = [name pathExtension];
    return ([extension isEqualToString:@"dll"] || [extension isEqualToString:@"ocx"])
        && [name length] > 4 && [name rangeOfCharacterFromSet:others].location == NSNotFound
        && ![name hasPrefix:@"api-ms-"] && ![name hasPrefix:@"ext-ms-"];
}

static BOOL IsLibraryPattern(NSString *name)
{
    NSRange star = [name rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"*?"]];
    /* A pattern such as *.dll says nothing about the names. */
    return star.location != NSNotFound && star.location >= 3
        && IsLibraryName([[name stringByReplacingOccurrencesOfString:@"*" withString:@"x"]
                             stringByReplacingOccurrencesOfString:@"?" withString:@"x"]);
}

static BOOL MatchesPattern(NSString *name, NSString *pattern)
{
    return fnmatch([pattern UTF8String], [name UTF8String], 0) == 0;
}

/* The name a file has after unpacking: compressed ones end in "_". */
static NSString *UnpackedName(NSString *path)
{
    NSString *name = [[path lastPathComponent] lowercaseString];
    if ([name hasSuffix:@".dl_"])
    {
        return [[name substringToIndex:[name length] - 1] stringByAppendingString:@"l"];
    }
    if ([name hasSuffix:@".oc_"])
    {
        return [[name substringToIndex:[name length] - 1] stringByAppendingString:@"x"];
    }
    return name;
}

#pragma mark One entry

@interface BTPartVerb ()
{
@public
    NSMutableDictionary *_details;
    /* Named by a command or by the description, by architecture. */
    NSMutableSet *_direct32;
    NSMutableSet *_direct64;
    NSMutableSet *_patterns32;
    NSMutableSet *_patterns64;
    /* Named without saying for which architecture. */
    NSMutableSet *_loose;
    NSMutableSet *_loose64;
    /* Set to "native" by the entry. */
    NSMutableSet *_nativeNames;
    BOOL _runsInstaller32;
    BOOL _runsInstaller64;
    NSUInteger _commandCount;
}
- (id)initWithName:(NSString *)name;
- (void)finishWithKnownNames:(NSSet *)known;
- (void)markUnusable;
@end

@implementation BTPartVerb

@synthesize name = _name;
@synthesize title = _title;
@synthesize isManualDownload = _isManualDownload;
@synthesize isUsable = _isUsable;

- (id)initWithName:(NSString *)name
{
    self = [super init];
    if (self != nil)
    {
        _name = [name copy];
        _isUsable = YES;
        _details = [[NSMutableDictionary alloc] init];
        _direct32 = [[NSMutableSet alloc] init];
        _direct64 = [[NSMutableSet alloc] init];
        _patterns32 = [[NSMutableSet alloc] init];
        _patterns64 = [[NSMutableSet alloc] init];
        _loose = [[NSMutableSet alloc] init];
        _loose64 = [[NSMutableSet alloc] init];
        _nativeNames = [[NSMutableSet alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [_name release];
    [_title release];
    [_names32 release];
    [_names64 release];
    [_details release];
    [_direct32 release];
    [_direct64 release];
    [_patterns32 release];
    [_patterns64 release];
    [_loose release];
    [_loose64 release];
    [_nativeNames release];
    [super dealloc];
}

- (void)markUnusable
{
    _isUsable = NO;
}

/* "Libraries (one.dll,two.dll)" and "libraries (mfc42, msvcp60)": the only
   place that names what an installer brings. */
- (void)readTitle
{
    NSCharacterSet *separators = [NSCharacterSet characterSetWithCharactersInString:@" ,;()"];
    for (NSString *part in [[_title lowercaseString] componentsSeparatedByCharactersInSet:separators])
    {
        if (IsLibraryName(part))
        {
            [_loose addObject:part];
        }
    }
    NSRange open = [_title rangeOfString:@"("];
    NSRange close = [_title rangeOfString:@")"];
    if (open.location == NSNotFound || close.location == NSNotFound || close.location < open.location)
    {
        return;
    }
    NSRange inside = NSMakeRange(NSMaxRange(open), close.location - NSMaxRange(open));
    NSArray *parts = [[_title substringWithRange:inside] componentsSeparatedByString:@","];
    NSMutableArray *names = [NSMutableArray array];
    BOOL hasDigit = NO;
    for (NSString *part in parts)
    {
        NSString *word = [part stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        NSString *file = [word stringByAppendingString:@".dll"];
        if (![word isEqualToString:[word lowercaseString]] || !IsLibraryName(file)
            || [word rangeOfString:@"."].location != NSNotFound)
        {
            return;
        }
        if ([word rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet]].location != NSNotFound)
        {
            hasDigit = YES;
        }
        [names addObject:file];
    }
    if ([names count] > 1 && hasDigit)
    {
        [_loose addObjectsFromArray:names];
    }
}

- (void)readDescription:(NSArray *)words
{
    for (BTShellWord *word in words)
    {
        NSRange equals = [word->text rangeOfString:@"="];
        if (equals.location == NSNotFound)
        {
            continue;
        }
        NSString *key = [word->text substringToIndex:equals.location];
        NSString *value = [word->text substringFromIndex:NSMaxRange(equals)];
        [_details setObject:value forKey:key];
        if ([key hasPrefix:@"installed_file"] || [key hasPrefix:@"installed_exe"])
        {
            NSString *name = [[value lastPathComponent] lowercaseString];
            NSString *folder = [value stringByDeletingLastPathComponent];
            if (IsLibraryName(name) && [folder hasPrefix:@"${W_SYSTEM32_DLLS_WIN"] && [folder hasSuffix:@"}"])
            {
                [_direct32 addObject:name];
                [_loose addObject:name];
            }
            else if (IsLibraryName(name) && [folder hasPrefix:@"${W_SYSTEM64_DLLS_WIN"] && [folder hasSuffix:@"}"])
            {
                [_direct64 addObject:name];
            }
        }
    }
    _title = [[_details objectForKey:@"title"] copy];
    _isManualDownload = [[_details objectForKey:@"media"] isEqualToString:@"manual_download"];
    [self readTitle];
}

- (NSSet *)namesWithDirect:(NSSet *)direct patterns:(NSSet *)patterns installer:(BOOL)runsInstaller
                     loose:(NSSet *)loose known:(NSSet *)known
{
    NSMutableSet *names = [NSMutableSet setWithSet:direct];
    if (runsInstaller)
    {
        [names unionSet:loose];
    }
    for (NSString *pattern in patterns)
    {
        /* The entry's own list is exact; the names of others are only used
           when it has none for this pattern. */
        NSMutableSet *own = [NSMutableSet set];
        for (NSString *name in _nativeNames)
        {
            if (MatchesPattern(name, pattern))
            {
                [own addObject:name];
            }
        }
        if ([own count] == 0)
        {
            for (NSString *name in known)
            {
                if (MatchesPattern(name, pattern))
                {
                    [own addObject:name];
                }
            }
        }
        [names unionSet:own];
    }
    return names;
}

- (void)finishWithKnownNames:(NSSet *)known
{
    NSMutableSet *loose32 = [NSMutableSet setWithSet:_loose];
    [loose32 minusSet:_loose64];
    NSMutableSet *loose64 = [NSMutableSet setWithSet:_loose];
    [loose64 unionSet:_loose64];
    _names32 = [[self namesWithDirect:_direct32 patterns:_patterns32 installer:_runsInstaller32
                                loose:loose32 known:known] copy];
    _names64 = [[self namesWithDirect:_direct64 patterns:_patterns64 installer:_runsInstaller64
                                loose:loose64 known:known] copy];
}

- (NSSet *)fileNamesForArchitecture:(BTArchitecture)architecture
{
    switch (architecture)
    {
        case BTArchitectureX86:
            return _names32;
        case BTArchitectureX86_64:
            return _names64;
        case BTArchitectureARM64:
        case BTArchitectureUnknown:
            break;
    }
    return [NSSet set];
}

@end

#pragma mark Following a function

/* Follows the function of one entry.  Every branch is taken, since what
   counts is what the entry can install; only tests of the prefix's
   architecture are kept apart. */
@interface BTShellReader : NSObject
{
    NSDictionary *_functions;
    BTPartVerb *_verb;
    NSMutableDictionary *_variables;
    /* What $1, $2 and $@ stand for in the current function. */
    NSArray *_arguments;
    NSUInteger _depth;
}
- (id)initWithFunctions:(NSDictionary *)functions verb:(BTPartVerb *)verb;
- (void)callFunction:(NSString *)name arguments:(NSArray *)arguments architecture:(BTArchitecture)architecture;
@end

@implementation BTShellReader

- (id)initWithFunctions:(NSDictionary *)functions verb:(BTPartVerb *)verb
{
    self = [super init];
    if (self != nil)
    {
        _functions = [functions retain];
        _verb = [verb retain];
        _variables = [[NSMutableDictionary alloc] init];
        _arguments = [[NSArray alloc] init];
        for (NSString *key in verb->_details)
        {
            if ([key hasPrefix:@"file"])
            {
                [_variables setObject:[verb->_details objectForKey:key] forKey:key];
            }
        }
    }
    return self;
}

- (void)dealloc
{
    [_functions release];
    [_verb release];
    [_variables release];
    [_arguments release];
    [super dealloc];
}

/* Puts in the variables whose value is known; the others stay as written,
   always in the ${name} form. */
- (NSString *)expand:(NSString *)text
{
    if ([text rangeOfString:@"$"].location == NSNotFound)
    {
        return text;
    }
    NSMutableString *result = [NSMutableString string];
    NSUInteger length = [text length];
    NSCharacterSet *nameSet = [NSCharacterSet characterSetWithCharactersInString:
        @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_"];
    for (NSUInteger i = 0; i < length; )
    {
        unichar ch = [text characterAtIndex:i];
        if (ch != '$' || i + 1 == length)
        {
            [result appendFormat:@"%C", ch];
            i++;
            continue;
        }
        BOOL braces = [text characterAtIndex:i + 1] == '{';
        NSUInteger start = i + (braces ? 2 : 1);
        NSUInteger end = start;
        while (end < length && [nameSet characterIsMember:[text characterAtIndex:end]])
        {
            end++;
        }
        if (end == start || (braces && (end == length || [text characterAtIndex:end] != '}')))
        {
            [result appendFormat:@"%C", ch];
            i++;
            continue;
        }
        NSString *name = [text substringWithRange:NSMakeRange(start, end - start)];
        NSString *value = [_variables objectForKey:name];
        if ([name length] == 1 && isdigit([name characterAtIndex:0]))
        {
            NSUInteger index = [name characterAtIndex:0] - '0';
            value = index > 0 && index <= [_arguments count] ? [_arguments objectAtIndex:index - 1] : @"";
        }
        if (value != nil)
        {
            [result appendString:value];
        }
        else
        {
            [result appendFormat:@"${%@}", name];
        }
        i = end + (braces ? 1 : 0);
    }
    return result;
}

- (NSArray *)expandWords:(NSArray *)words
{
    NSMutableArray *result = [NSMutableArray array];
    for (BTShellWord *word in words)
    {
        if ([word->text isEqualToString:@"$@"] || [word->text isEqualToString:@"${@}"]
            || [word->text isEqualToString:@"$*"])
        {
            [result addObjectsFromArray:_arguments];
            continue;
        }
        NSString *text = [self expand:word->text];
        if (!word->quoted && ![text isEqualToString:word->text]
            && [text rangeOfString:@"("].location == NSNotFound)
        {
            for (NSString *part in [text componentsSeparatedByCharactersInSet:
                                    [NSCharacterSet whitespaceAndNewlineCharacterSet]])
            {
                if ([part length] > 0)
                {
                    [result addObject:part];
                }
            }
        }
        else
        {
            [result addObject:text];
        }
    }
    return result;
}

/* Which system folder a target is, and what follows it. */
static BTArchitecture SystemFolder(NSString *target, NSString **rest)
{
    static NSString * const folders[2] = { @"${W_SYSTEM32_DLLS}", @"${W_SYSTEM64_DLLS}" };
    for (int i = 0; i < 2; i++)
    {
        if ([target hasPrefix:folders[i]])
        {
            NSString *tail = [target substringFromIndex:[folders[i] length]];
            while ([tail hasPrefix:@"/"])
            {
                tail = [tail substringFromIndex:1];
            }
            if ([tail rangeOfString:@"/"].location != NSNotFound)
            {
                /* Programs do not search the folders below it. */
                return BTArchitectureUnknown;
            }
            *rest = tail;
            return i == 0 ? BTArchitectureX86 : BTArchitectureX86_64;
        }
    }
    return BTArchitectureUnknown;
}

- (void)addFile:(NSString *)path architecture:(BTArchitecture)architecture
{
    NSString *name = UnpackedName(path);
    BOOL is64 = architecture == BTArchitectureX86_64;
    if (IsLibraryName(name))
    {
        [is64 ? _verb->_direct64 : _verb->_direct32 addObject:name];
    }
    else if (IsLibraryPattern(name))
    {
        [is64 ? _verb->_patterns64 : _verb->_patterns32 addObject:name];
    }
}

- (void)copyFiles:(NSArray *)arguments moves:(BOOL)moves
{
    NSMutableArray *paths = [NSMutableArray array];
    for (NSString *argument in arguments)
    {
        if (![argument hasPrefix:@"-"])
        {
            [paths addObject:argument];
        }
    }
    if ([paths count] < 2)
    {
        return;
    }
    NSString *rest = nil;
    BTArchitecture architecture = SystemFolder([paths lastObject], &rest);
    [paths removeLastObject];
    if (architecture == BTArchitectureUnknown)
    {
        return;
    }
    for (NSString *source in paths)
    {
        NSString *old = nil;
        if (moves && SystemFolder(source, &old) == architecture)
        {
            [architecture == BTArchitectureX86_64 ? _verb->_direct64 : _verb->_direct32
                removeObject:[old lowercaseString]];
        }
        if ([rest length] == 0)
        {
            [self addFile:source architecture:architecture];
        }
    }
    if ([rest length] > 0)
    {
        [self addFile:rest architecture:architecture];
    }
}

- (void)extractCabinet:(NSArray *)arguments
{
    NSString *target = nil;
    NSMutableArray *wanted = [NSMutableArray array];
    NSMutableArray *archives = [NSMutableArray array];
    NSUInteger count = [arguments count];
    for (NSUInteger i = 0; i < count; i++)
    {
        NSString *argument = [arguments objectAtIndex:i];
        if ([argument hasPrefix:@"--directory="])
        {
            target = [argument substringFromIndex:12];
        }
        else if (([argument isEqualToString:@"-d"] || [argument isEqualToString:@"--directory"]) && i + 1 < count)
        {
            target = [arguments objectAtIndex:++i];
        }
        else if (([argument isEqualToString:@"-F"] || [argument isEqualToString:@"--filter"]) && i + 1 < count)
        {
            [wanted addObject:[arguments objectAtIndex:++i]];
        }
        else if ([argument hasPrefix:@"--filter="])
        {
            [wanted addObject:[argument substringFromIndex:9]];
        }
        else if (![argument hasPrefix:@"-"])
        {
            [archives addObject:argument];
        }
    }
    NSString *rest = nil;
    BTArchitecture architecture = target == nil ? BTArchitectureUnknown : SystemFolder(target, &rest);
    if (architecture == BTArchitectureUnknown || [rest length] > 0)
    {
        return;
    }
    if ([wanted count] == 0)
    {
        for (NSString *archive in archives)
        {
            if ([archive hasSuffix:@"_"])
            {
                [wanted addObject:archive];
            }
        }
    }
    for (NSString *name in wanted)
    {
        [self addFile:name architecture:architecture];
    }
}

/* "command target archive names..." */
- (void)extractArchive:(NSArray *)arguments
{
    NSString *rest = nil;
    if ([arguments count] < 3)
    {
        return;
    }
    BTArchitecture architecture = SystemFolder([arguments objectAtIndex:0], &rest);
    if (architecture == BTArchitectureUnknown || [rest length] > 0)
    {
        return;
    }
    for (NSUInteger i = 2; i < [arguments count]; i++)
    {
        if (![[arguments objectAtIndex:i] hasPrefix:@"-"])
        {
            [self addFile:[arguments objectAtIndex:i] architecture:architecture];
        }
    }
}

- (void)setNative:(NSArray *)arguments architecture:(BTArchitecture)architecture
{
    if ([arguments count] < 2 || [[arguments objectAtIndex:0] rangeOfString:@"native"].location == NSNotFound)
    {
        return;
    }
    for (NSUInteger i = 1; i < [arguments count]; i++)
    {
        NSString *name = [[[arguments objectAtIndex:i] lastPathComponent] lowercaseString];
        if ([[name pathExtension] length] == 0)
        {
            name = [name stringByAppendingString:@".dll"];
        }
        if (IsLibraryName(name))
        {
            [_verb->_nativeNames addObject:name];
            [architecture == BTArchitectureX86_64 ? _verb->_loose64 : _verb->_loose addObject:name];
        }
    }
}

- (void)runInstaller:(NSArray *)words architecture:(BTArchitecture)architecture
{
    BOOL is64 = architecture == BTArchitectureX86_64;
    BOOL installs = NO;
    for (NSUInteger i = 1; i < [words count]; i++)
    {
        NSString *word = [[words objectAtIndex:i] lowercaseString];
        if ([word rangeOfString:@"regsvr32"].location != NSNotFound
            || [word rangeOfString:@"rundll32"].location != NSNotFound
            || [word rangeOfString:@"regedit"].location != NSNotFound)
        {
            return;
        }
        if ([word rangeOfString:@".exe"].location != NSNotFound || [word rangeOfString:@".msi"].location != NSNotFound
            || [word hasPrefix:@"msiexec"] || [word rangeOfString:@"${file"].location != NSNotFound)
        {
            installs = YES;
        }
        if ([word rangeOfString:@"x64"].location != NSNotFound || [word rangeOfString:@"amd64"].location != NSNotFound)
        {
            is64 = YES;
        }
    }
    if (installs && is64)
    {
        _verb->_runsInstaller64 = YES;
    }
    else if (installs)
    {
        _verb->_runsInstaller32 = YES;
    }
}

- (void)runCommand:(NSArray *)words architecture:(BTArchitecture)architecture
{
    while ([words count] > 1 && ([[words objectAtIndex:0] isEqualToString:@"w_try"]
                                 || [[words objectAtIndex:0] isEqualToString:@"w_try_ms_installer"]))
    {
        words = [words subarrayWithRange:NSMakeRange(1, [words count] - 1)];
    }
    if ([words count] == 0)
    {
        return;
    }
    NSString *command = [words objectAtIndex:0];
    NSArray *arguments = [words subarrayWithRange:NSMakeRange(1, [words count] - 1)];
    if ([command isEqualToString:@"w_try_cp_dll"] || [command isEqualToString:@"cp"])
    {
        [self copyFiles:arguments moves:NO];
    }
    else if ([command isEqualToString:@"mv"])
    {
        [self copyFiles:arguments moves:YES];
    }
    else if ([command isEqualToString:@"w_try_cabextract"] || [command isEqualToString:@"cabextract"])
    {
        [self extractCabinet:arguments];
    }
    else if ([command isEqualToString:@"w_try_7z"] || [command isEqualToString:@"w_try_unzip"])
    {
        [self extractArchive:arguments];
    }
    else if ([command isEqualToString:@"w_override_dlls"])
    {
        [self setNative:arguments architecture:architecture];
    }
    else if ([command isEqualToString:@"w_try_msiexec64"])
    {
        _verb->_runsInstaller64 = YES;
    }
    else if ([command hasPrefix:@"${WINE"])
    {
        [self runInstaller:words architecture:architecture];
    }
    else if ([command isEqualToString:@"w_package_unsupported_win64"]
             || ([command isEqualToString:@"w_package_broken_wow64"] && [arguments count] < 2))
    {
        /* Bottler's prefixes hold 32 and 64-bit programs side by side. */
        [_verb markUnusable];
    }
    else if ([command isEqualToString:@"shift"] && [_arguments count] > 0)
    {
        NSArray *rest = [_arguments subarrayWithRange:NSMakeRange(1, [_arguments count] - 1)];
        [_arguments release];
        _arguments = [rest retain];
    }
    else if (![command hasPrefix:@"w_"] && ![command hasPrefix:@"load_"] && [_functions objectForKey:command] != nil)
    {
        [self callFunction:command arguments:arguments architecture:architecture];
    }
}

static BOOL IsKeyword(NSString *word)
{
    static NSSet *keywords = nil;
    if (keywords == nil)
    {
        keywords = [[NSSet alloc] initWithObjects:@"do", @"then", @"else", @"elif", @"if", @"while", @"until",
                                                  @"!", @"{", @"}", @"time", nil];
    }
    return [keywords containsObject:word];
}

static NSString *FirstWord(NSArray *command)
{
    BTShellWord *word = [command objectAtIndex:0];
    return word->quoted ? @"" : word->text;
}

/* The architecture a test like [ "${W_ARCH}" = "win64" ] asks for. */
static BTArchitecture TestedArchitecture(NSArray *command, BTArchitecture outer)
{
    BOOL asksArchitecture = NO;
    BOOL equals = NO;
    BTArchitecture asked = BTArchitectureUnknown;
    for (BTShellWord *word in command)
    {
        if ([word->text isEqualToString:@"${W_ARCH}"] || [word->text isEqualToString:@"$W_ARCH"])
        {
            asksArchitecture = YES;
        }
        else if ([word->text isEqualToString:@"="])
        {
            equals = YES;
        }
        else if ([word->text isEqualToString:@"win64"])
        {
            asked = BTArchitectureX86_64;
        }
        else if ([word->text isEqualToString:@"win32"])
        {
            asked = BTArchitectureX86;
        }
    }
    return asksArchitecture && equals && asked != BTArchitectureUnknown ? asked : outer;
}

- (void)runCommands:(NSArray *)commands range:(NSRange)range architecture:(BTArchitecture)outer
{
    BTArchitecture architecture = outer;
    NSMutableArray *enclosing = [NSMutableArray array];
    NSMutableArray *archCases = [NSMutableArray array];

    for (NSUInteger i = range.location; i < NSMaxRange(range); i++)
    {
        if (++_verb->_commandCount > kMaxCommandsPerVerb)
        {
            return;
        }
        NSArray *command = [commands objectAtIndex:i];
        NSString *first = FirstWord(command);
        while ([first isEqualToString:@"do"] || [first isEqualToString:@"then"])
        {
            command = [command subarrayWithRange:NSMakeRange(1, [command count] - 1)];
            if ([command count] == 0)
            {
                break;
            }
            first = FirstWord(command);
        }
        if ([command count] == 0)
        {
            continue;
        }

        if ([first isEqualToString:@"for"] && [command count] > 3)
        {
            NSUInteger depth = 0;
            NSUInteger end = i + 1;
            for (; end < NSMaxRange(range); end++)
            {
                NSArray *inner = [commands objectAtIndex:end];
                NSString *word = FirstWord(inner);
                if ([word isEqualToString:@"do"] && [inner count] > 1)
                {
                    word = FirstWord([inner subarrayWithRange:NSMakeRange(1, [inner count] - 1)]);
                }
                if ([word isEqualToString:@"for"] || [word isEqualToString:@"while"] || [word isEqualToString:@"until"])
                {
                    depth++;
                }
                else if ([word isEqualToString:@"done"] && depth-- == 0)
                {
                    break;
                }
            }
            NSString *variable = ((BTShellWord *)[command objectAtIndex:1])->text;
            NSArray *values = [self expandWords:[command subarrayWithRange:NSMakeRange(3, [command count] - 3)]];
            NSRange body = NSMakeRange(i + 1, end - i - 1);
            for (NSString *value in values)
            {
                [_variables setObject:value forKey:variable];
                [self runCommands:commands range:body architecture:architecture];
            }
            i = end;
        }
        else if ([first isEqualToString:@"if"])
        {
            [enclosing addObject:[NSNumber numberWithInt:(int)architecture]];
            architecture = TestedArchitecture(command, architecture);
        }
        else if ([first isEqualToString:@"elif"] && [enclosing count] > 0)
        {
            architecture = TestedArchitecture(command, (BTArchitecture)[[enclosing lastObject] intValue]);
        }
        else if ([first isEqualToString:@"else"] && [enclosing count] > 0)
        {
            architecture = (BTArchitecture)[[enclosing lastObject] intValue];
            if ([command count] > 1)
            {
                [self runCommand:[self expandWords:[command subarrayWithRange:NSMakeRange(1, [command count] - 1)]]
                    architecture:architecture];
            }
        }
        else if ([first isEqualToString:@"fi"] && [enclosing count] > 0)
        {
            architecture = (BTArchitecture)[[enclosing lastObject] intValue];
            [enclosing removeLastObject];
        }
        else if ([first isEqualToString:@"case"] && [command count] > 1)
        {
            BTShellWord *subject = [command objectAtIndex:1];
            BOOL arch = [subject->text isEqualToString:@"${W_ARCH}"] || [subject->text isEqualToString:@"$W_ARCH"];
            [enclosing addObject:[NSNumber numberWithInt:(int)architecture]];
            [archCases addObject:[NSNumber numberWithBool:arch]];
        }
        else if ([first isEqualToString:@"esac"] && [enclosing count] > 0 && [archCases count] > 0)
        {
            architecture = (BTArchitecture)[[enclosing lastObject] intValue];
            [enclosing removeLastObject];
            [archCases removeLastObject];
        }
        else if ([first hasSuffix:@")"] && [archCases count] > 0 && [command count] == 1)
        {
            if ([[archCases lastObject] boolValue])
            {
                if ([first isEqualToString:@"win64)"])
                {
                    architecture = BTArchitectureX86_64;
                }
                else if ([first isEqualToString:@"win32)"])
                {
                    architecture = BTArchitectureX86;
                }
                else
                {
                    architecture = (BTArchitecture)[[enclosing lastObject] intValue];
                }
            }
        }
        else
        {
            while ([command count] > 1 && IsKeyword(FirstWord(command)))
            {
                command = [command subarrayWithRange:NSMakeRange(1, [command count] - 1)];
            }
            [self runSimpleCommand:command architecture:architecture];
        }
    }
}

- (void)runSimpleCommand:(NSArray *)command architecture:(BTArchitecture)architecture
{
    BTShellWord *word = [command objectAtIndex:0];
    NSRange equals = [word->text rangeOfString:@"="];
    if (equals.location != NSNotFound && equals.location > 0 && [command count] == 1)
    {
        NSString *name = [word->text substringToIndex:equals.location];
        NSCharacterSet *others = [[NSCharacterSet characterSetWithCharactersInString:
            @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_"] invertedSet];
        /* The folders keep their names, because targets are told by them. */
        if ([name rangeOfCharacterFromSet:others].location == NSNotFound && ![name hasPrefix:@"W_"])
        {
            [_variables setObject:[self expand:[word->text substringFromIndex:NSMaxRange(equals)]] forKey:name];
        }
        return;
    }
    [self runCommand:[self expandWords:command] architecture:architecture];
}

- (void)callFunction:(NSString *)name arguments:(NSArray *)arguments architecture:(BTArchitecture)architecture
{
    NSArray *commands = [_functions objectForKey:name];
    if (commands == nil || _depth >= kMaxCallDepth)
    {
        return;
    }
    NSArray *saved = _arguments;
    _arguments = [arguments copy];
    _depth++;
    [self runCommands:commands range:NSMakeRange(0, [commands count]) architecture:architecture];
    _depth--;
    [_arguments release];
    _arguments = saved;
}

@end

#pragma mark The script

@implementation BTPartScript

@synthesize version = _version;
@synthesize verbs = _verbs;

static BOOL Fail(NSError **error, NSString *text)
{
    if (error != NULL)
    {
        *error = [NSError errorWithDomain:BTPartScriptErrorDomain
                                     code:1
                                 userInfo:[NSDictionary dictionaryWithObject:text
                                                                      forKey:NSLocalizedDescriptionKey]];
    }
    return NO;
}

/* The word that ends a here-document, or nil when the line starts none. */
static NSString *HereDocumentEnd(NSString *line)
{
    NSRange mark = [line rangeOfString:@"<<"];
    if (mark.location == NSNotFound || [[line substringFromIndex:mark.location] hasPrefix:@"<<<"])
    {
        return nil;
    }
    NSString *word = [line substringFromIndex:NSMaxRange(mark)];
    NSRange space = [word rangeOfCharacterFromSet:[NSCharacterSet whitespaceCharacterSet]];
    if (space.location == 0)
    {
        return nil;
    }
    if (space.location != NSNotFound)
    {
        word = [word substringToIndex:space.location];
    }
    word = [word stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"-'\"\\"]];
    return [word length] > 0 ? word : nil;
}

- (BOOL)readText:(NSString *)text error:(NSError **)error
{
    NSMutableDictionary *functions = [NSMutableDictionary dictionary];
    NSMutableArray *verbs = [NSMutableArray array];
    NSMutableString *body = nil;
    NSString *functionName = nil;
    NSString *hereEnd = nil;

    for (NSString *line in [text componentsSeparatedByString:@"\n"])
    {
        if (hereEnd != nil)
        {
            if ([[line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]
                    isEqualToString:hereEnd])
            {
                hereEnd = nil;
            }
            continue;
        }
        if (functionName == nil && body == nil)
        {
            NSRange parens = [line rangeOfString:@"()"];
            if ([line hasPrefix:@"WINETRICKS_VERSION="] && _version == nil)
            {
                _version = [[line substringFromIndex:19] copy];
            }
            else if ([line hasPrefix:@"w_metadata "])
            {
                body = [NSMutableString string];
            }
            else if (parens.location != NSNotFound && parens.location > 0
                     && [[line substringToIndex:parens.location] rangeOfCharacterFromSet:
                         [NSCharacterSet characterSetWithCharactersInString:@" \t#$\"'"]].location == NSNotFound)
            {
                functionName = [line substringToIndex:parens.location];
                body = [NSMutableString string];
                continue;
            }
        }
        if (body == nil)
        {
            continue;
        }
        if (functionName == nil)
        {
            [body appendFormat:@"%@\n", line];
            if (![line hasSuffix:@"\\"])
            {
                NSArray *commands = CommandsInText(body);
                NSArray *words = [commands count] > 0 ? [commands objectAtIndex:0] : nil;
                body = nil;
                if ([words count] < 4)
                {
                    return Fail(error, [NSString stringWithFormat:
                        @"The part list has an entry that cannot be read: %@", line]);
                }
                if ([((BTShellWord *)[words objectAtIndex:2])->text isEqualToString:@"dlls"])
                {
                    BTPartVerb *verb = [[[BTPartVerb alloc] initWithName:
                        ((BTShellWord *)[words objectAtIndex:1])->text] autorelease];
                    [verb readDescription:[words subarrayWithRange:NSMakeRange(3, [words count] - 3)]];
                    [verbs addObject:verb];
                }
            }
        }
        else if ([line hasPrefix:@"}"])
        {
            [functions setObject:CommandsInText(body) forKey:functionName];
            functionName = nil;
            body = nil;
        }
        else
        {
            [body appendFormat:@"%@\n", line];
            hereEnd = HereDocumentEnd(line);
        }
    }
    if ([verbs count] == 0)
    {
        return Fail(error, @"This is not a winetricks script: it describes no libraries.");
    }

    NSMutableSet *known = [NSMutableSet set];
    for (BTPartVerb *verb in verbs)
    {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        NSString *load = [@"load_" stringByAppendingString:[verb name]];
        if ([functions objectForKey:load] != nil)
        {
            BTShellReader *reader = [[BTShellReader alloc] initWithFunctions:functions verb:verb];
            [reader callFunction:load arguments:[NSArray array] architecture:BTArchitectureUnknown];
            [reader release];
        }
        [known unionSet:verb->_direct32];
        [known unionSet:verb->_direct64];
        [known unionSet:verb->_loose];
        [known unionSet:verb->_loose64];
        [pool release];
    }
    NSMutableDictionary *by32 = [NSMutableDictionary dictionary];
    NSMutableDictionary *by64 = [NSMutableDictionary dictionary];
    for (BTPartVerb *verb in verbs)
    {
        [verb finishWithKnownNames:known];
        if (![verb isUsable])
        {
            continue;
        }
        for (int i = 0; i < 2; i++)
        {
            NSMutableDictionary *byFile = i == 0 ? by32 : by64;
            for (NSString *name in [verb fileNamesForArchitecture:i == 0 ? BTArchitectureX86 : BTArchitectureX86_64])
            {
                NSMutableArray *list = [byFile objectForKey:name];
                if (list == nil)
                {
                    list = [NSMutableArray array];
                    [byFile setObject:list forKey:name];
                }
                [list addObject:verb];
            }
        }
    }
    _verbs = [verbs copy];
    _verbsByFile32 = [by32 copy];
    _verbsByFile64 = [by64 copy];
    return YES;
}

+ (instancetype)scriptWithString:(NSString *)text error:(NSError **)error
{
    BTPartScript *script = [[[self alloc] init] autorelease];
    return [script readText:text error:error] ? script : nil;
}

+ (instancetype)scriptWithPath:(NSString *)path error:(NSError **)error
{
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (data == nil || [data length] > kMaxScriptSize)
    {
        Fail(error, [NSString stringWithFormat:@"The part list %@ cannot be read.", path]);
        return nil;
    }
    NSString *text = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
    if (text == nil)
    {
        Fail(error, [NSString stringWithFormat:@"The part list %@ is not text.", path]);
        return nil;
    }
    return [self scriptWithString:text error:error];
}

- (void)dealloc
{
    [_version release];
    [_verbs release];
    [_verbsByFile32 release];
    [_verbsByFile64 release];
    [super dealloc];
}

- (NSDictionary *)verbsByFileForArchitecture:(BTArchitecture)architecture
{
    switch (architecture)
    {
        case BTArchitectureX86:
            return _verbsByFile32;
        case BTArchitectureX86_64:
            return _verbsByFile64;
        case BTArchitectureARM64:
        case BTArchitectureUnknown:
            break;
    }
    return nil;
}

- (NSArray *)verbsForFile:(NSString *)fileName architecture:(BTArchitecture)architecture
{
    NSArray *verbs = [[self verbsByFileForArchitecture:architecture] objectForKey:[fileName lowercaseString]];
    return verbs != nil ? verbs : [NSArray array];
}

- (NSArray *)fileNamesForArchitecture:(BTArchitecture)architecture
{
    NSDictionary *byFile = [self verbsByFileForArchitecture:architecture];
    return byFile == nil ? [NSArray array] : [[byFile allKeys] sortedArrayUsingSelector:@selector(compare:)];
}

@end
