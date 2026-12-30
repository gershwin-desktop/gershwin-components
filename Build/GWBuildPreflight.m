/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GWBuildPreflight.h"
#import <ctype.h>
#import <AppKit/AppKit.h>
#import <PackageManager/GWPackageManager.h>
#import <PackageManager/GWHeaderDatabase.h>

// The framework's progress-handler protocol used to stream package-manager
// output to the caller's progress window / log.
@interface GWBuildPreflight () <GWInstallProgressHandler>
@end

static NSRegularExpression *GWHeaderRegex(void)
{
    static NSRegularExpression *regex = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        // Group 1 is the opening delimiter ('<' or '"'); group 2 is the header
        // name.  The delimiter distinguishes system/external includes
        // ('<...>', which the package manager can provide) from project-local
        // includes ('"..."', which the project's own build resolves).
        regex = [NSRegularExpression regularExpressionWithPattern:
            @"#[ \\t]*(?:include|import)[ \\t]*([<\"])([^>\"]+)[>\"]"
                                                          options:0 error:NULL];
    });
    return regex;
}

static BOOL GWIsSourceFile(NSString *name)
{
    static NSSet *extensions = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        extensions = [NSSet setWithObjects:
            @"c", @"cc", @"cpp", @"cxx", @"c++",
            @"m", @"mm",
            @"h", @"hh", @"hpp", @"hxx", @"h++",
            @"inc", @"inl", nil];
    });
    NSString *ext = [name pathExtension];
    return (ext && [extensions containsObject:[ext lowercaseString]]);
}

static BOOL GWShouldSkipDirectory(NSString *name)
{
    if ([name hasPrefix:@"."]) return YES;
    if ([name isEqualToString:@"obj"]) return YES;
    if ([name isEqualToString:@"Build"]) return YES;
    if ([name isEqualToString:@"GNUstepDependencies"]) return YES;
    if ([name hasSuffix:@".app"]) return YES;
    if ([name hasSuffix:@".bundle"]) return YES;
    if ([name hasSuffix:@".framework"]) return YES;
    return NO;
}

@implementation GWBuildPreflight
{
    NSString *_sourceRoot;
    NSString *_makefilePath;
    NSMutableArray<NSString *> *_pendingPackages;
    NSMutableArray<NSString *> *_resolvedHeaders;
    NSMutableArray<NSString *> *_unresolvedHeaders;
    NSMutableArray<NSString *> *_blockedHeaders;
    /* Missing headers only optional code uses (see -resolveMissing...). */
    NSMutableArray<NSString *> *_optionalUnresolvedHeaders;
    // Resolved headers that only code that may not be built here uses: their
    // packages are offered, but a build does not stop when they stay missing.
    NSMutableSet<NSString *> *_optionalResolvedHeaders;
    /* Sources the makefiles list only under a condition (ifeq, ifdef...). */
    NSMutableSet *_optionalSources;
    /* YES when the makefiles could not be followed and the whole tree was
       scanned, code that is never built included. */
    BOOL _scannedWholeTree;
    NSSet *_localFilenames;
    NSDictionary *_makefileMacros;
    NSSet *_blacklist;
    GWPreflightProgressBlock _progress;
    GWPreflightOutputBlock _output;
    BOOL _installedPackages;
}

// Result of asking the user for consent to install packages.
typedef NS_ENUM(NSInteger, GWPreflightConsent) {
    GWPreflightConsentInstall,
    GWPreflightConsentSkip,
    GWPreflightConsentCancel,
};

@synthesize consoleMode = _consoleMode;
@synthesize installMissing = _installMissing;

- (instancetype)initWithSourceRoot:(NSString *)sourceRoot
                      makefilePath:(NSString *)makefilePath
{
    self = [super init];
    if (self) {
        _sourceRoot = [sourceRoot copy];
        _makefilePath = [makefilePath copy];
        _pendingPackages = [[NSMutableArray alloc] init];
        _resolvedHeaders = [[NSMutableArray alloc] init];
        _unresolvedHeaders = [[NSMutableArray alloc] init];
        _blockedHeaders = [[NSMutableArray alloc] init];
        _optionalUnresolvedHeaders = [[NSMutableArray alloc] init];
        _optionalResolvedHeaders = [[NSMutableSet alloc] init];
        _optionalSources = [[NSMutableSet alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [_sourceRoot release];
    [_makefilePath release];
    [_pendingPackages release];
    [_resolvedHeaders release];
    [_unresolvedHeaders release];
    [_blockedHeaders release];
    [_optionalUnresolvedHeaders release];
    [_optionalResolvedHeaders release];
    [_optionalSources release];
    [_localFilenames release];
    [_makefileMacros release];
    [_blacklist release];
    [super dealloc];
}

- (void)setBlacklist:(NSArray<NSString *> *)blacklist
{
    NSSet *old = _blacklist;
    _blacklist = [[NSSet alloc] initWithArray:blacklist ?: @[]];
    [old release];
}

- (NSArray<NSString *> *)blacklist
{
    return [_blacklist allObjects];
}

- (NSArray<NSString *> *)pendingPackages
{
    return [[_pendingPackages copy] autorelease];
}

- (NSArray<NSString *> *)unresolvedHeaders
{
    return [[_unresolvedHeaders copy] autorelease];
}

- (BOOL)installedPackages
{
    return _installedPackages;
}

- (NSArray<NSString *> *)blockedHeaders
{
    return [[_blockedHeaders copy] autorelease];
}

- (NSArray<NSString *> *)optionalUnresolvedHeaders
{
    return [[_optionalUnresolvedHeaders copy] autorelease];
}

/* How a makefile line changes the nesting of make conditionals: +1 for
   ifeq/ifneq/ifdef/ifndef, -1 for endif, 0 otherwise (else ifeq included). */
static NSInteger GWMakeConditionalStep(NSString *line)
{
    NSString *trimmed = [line stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceCharacterSet]];
    for (NSString *word in @[@"ifeq", @"ifneq", @"ifdef", @"ifndef"]) {
        if ([trimmed hasPrefix:word] && [trimmed length] > [word length]) {
            unichar next = [trimmed characterAtIndex:[word length]];
            if (next == ' ' || next == '\t' || next == '(') return 1;
        }
    }
    if ([trimmed isEqualToString:@"endif"] || [trimmed hasPrefix:@"endif "]
        || [trimmed hasPrefix:@"endif\t"] || [trimmed hasPrefix:@"endif#"]) {
        return -1;
    }
    return 0;
}

#pragma mark - Source collection

- (void)collectFilesInDirectory:(NSString *)dir
                    withSuffix:(NSString *)suffix
                       results:(NSMutableArray<NSString *> *)results
{
    NSArray *contents = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL];
    if (!contents) return;

    for (NSString *name in contents) {
        NSString *path = [dir stringByAppendingPathComponent:name];
        BOOL isDir = NO;
        if (![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isDir]) continue;

        if (isDir) {
            if (GWShouldSkipDirectory(name)) continue;
            [self collectFilesInDirectory:path withSuffix:suffix results:results];
        } else if (GWIsSourceFile(name)) {
            [results addObject:path];
        }
    }
}

// The source files the makefiles actually compile, taken from the gnustep-make
// variables that list them (xxx_OBJC_FILES and friends) and followed through
// SUBPROJECTS.  A repository often carries sources for other platforms next to
// the ones built here - a project with an iOS and a macOS target, say - and
// scanning those demands headers that this build never needs.
- (NSArray<NSString *> *)sourceFilesFromMakefile:(NSString *)makefilePath
                                           seen:(NSMutableSet *)seenMakefiles
{
    return [self sourceFilesFromMakefile:makefilePath seen:seenMakefiles optional:NO];
}

// A source the makefiles list only under a make conditional (an ifeq on a
// detected library, say) may well not be built here, so a header only it
// needs must not refuse the build; optional says the makefile itself is
// reached that way.
- (NSArray<NSString *> *)sourceFilesFromMakefile:(NSString *)makefilePath
                                           seen:(NSMutableSet *)seenMakefiles
                                       optional:(BOOL)optional
{
    NSString *standardized = [makefilePath stringByStandardizingPath];
    if (!standardized || [seenMakefiles containsObject:standardized]) return @[];
    [seenMakefiles addObject:standardized];

    NSString *text = [NSString stringWithContentsOfFile:standardized
                                               encoding:NSUTF8StringEncoding error:NULL];
    if (!text) return @[];

    NSString *dir = [standardized stringByDeletingLastPathComponent];
    NSMutableArray *files = [NSMutableArray array];
    NSFileManager *fm = [NSFileManager defaultManager];

    // Join continuation lines so a list spanning several lines is one line.
    NSMutableArray *lines = [NSMutableArray array];
    NSString *pending = nil;
    for (NSString *raw in [text componentsSeparatedByString:@"\n"]) {
        NSString *line = raw;
        BOOL continues = [line hasSuffix:@"\\"];
        if (continues) line = [line substringToIndex:[line length] - 1];
        pending = (pending ? [pending stringByAppendingString:line] : line);
        if (!continues) { [lines addObject:pending]; pending = nil; }
    }
    if (pending) [lines addObject:pending];

    NSInteger depth = 0;
    for (NSString *line in lines) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceCharacterSet]];
        if ([trimmed hasPrefix:@"#"]) continue;
        NSInteger step = GWMakeConditionalStep(trimmed);
        if (step != 0) {
            depth = MAX(0, depth + step);
            continue;
        }
        BOOL lineOptional = optional || depth > 0;

        NSRange assign = [trimmed rangeOfString:@"="];
        if (assign.location == NSNotFound) continue;
        NSString *name = [[trimmed substringToIndex:assign.location]
            stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" \t+:"]];
        NSString *value = [trimmed substringFromIndex:NSMaxRange(assign)];

        BOOL listsSources = ([name hasSuffix:@"_OBJC_FILES"] || [name hasSuffix:@"_C_FILES"]
            || [name hasSuffix:@"_OBJCC_FILES"] || [name hasSuffix:@"_CC_FILES"]
            || [name hasSuffix:@"_CPP_FILES"] || [name hasSuffix:@"_HEADER_FILES"]);
        BOOL listsSubprojects = [name hasSuffix:@"SUBPROJECTS"];
        if (!listsSources && !listsSubprojects) continue;

        for (NSString *token in [value componentsSeparatedByCharactersInSet:
                 [NSCharacterSet whitespaceCharacterSet]]) {
            if ([token length] == 0) continue;
            // A list built from a variable or a wildcard cannot be resolved
            // here; the caller falls back to scanning the whole tree.
            if ([token rangeOfString:@"$("].location != NSNotFound) return nil;

            NSString *path = [dir stringByAppendingPathComponent:token];
            if (listsSubprojects) {
                NSArray *nested = [self sourceFilesFromMakefile:
                    [path stringByAppendingPathComponent:@"GNUmakefile"]
                                                           seen:seenMakefiles
                                                       optional:lineOptional];
                if (!nested) return nil;
                [files addObjectsFromArray:nested];
                continue;
            }
            if ([fm fileExistsAtPath:path]) {
                NSString *file = [path stringByStandardizingPath];
                [files addObject:file];
                if (lineOptional) [_optionalSources addObject:file];
            }
        }
    }

    return files;
}

- (NSArray<NSString *> *)collectSourceFiles
{
    if ([_makefilePath length] > 0) {
        NSArray *listed = [self sourceFilesFromMakefile:_makefilePath
                                                   seen:[NSMutableSet set]];
        if ([listed count] > 0) {
            [self outputLine:[NSString stringWithFormat:
                @"Preflight: %lu source file(s) listed by the makefiles.",
                (unsigned long)[listed count]]];
            return listed;
        }
    }

    [_optionalSources removeAllObjects];
    _scannedWholeTree = YES;
    NSMutableArray *files = [NSMutableArray array];
    [self collectFilesInDirectory:_sourceRoot withSuffix:@"" results:files];
    return files;
}

// Every basename present in the project tree; a #include of one of these is
// a project-local header and must never be treated as a system header.
// Every header in the project tree by basename, so an import of one can be
// followed to the file it names.
- (NSDictionary *)collectLocalHeaderPaths
{
    NSMutableArray *files = [NSMutableArray array];
    [self collectFilesInDirectory:_sourceRoot withSuffix:@".h" results:files];
    NSMutableDictionary *paths = [NSMutableDictionary dictionaryWithCapacity:[files count]];
    for (NSString *path in files) {
        NSString *name = [path lastPathComponent];
        if (!paths[name]) paths[name] = path;
    }
    return paths;
}

- (NSSet *)collectLocalFilenames
{
    NSMutableArray *files = [NSMutableArray array];
    [self collectFilesInDirectory:_sourceRoot withSuffix:@"" results:files];
    NSMutableSet *names = [NSMutableSet setWithCapacity:[files count]];
    for (NSString *path in files) {
        [names addObject:[path lastPathComponent]];
    }
    return names;
}

- (BOOL)isHeaderBlacklisted:(NSString *)header
{
    if ([_blacklist count] == 0) return NO;
    // Mirror BuildController's isItemBlacklisted: matching (case-insensitive,
    // prefix-based) so the preflight and the failure dialog agree.
    NSString *stem = [[[header lastPathComponent] lowercaseString]
        stringByDeletingPathExtension];
    for (NSString *blacklisted in _blacklist) {
        NSString *b = [blacklisted lowercaseString];
        if ([stem isEqualToString:b]) return YES;
        if ([stem hasPrefix:b]) return YES;
    }
    return NO;
}

#pragma mark - Resolution

// Directories where gnustep-make may live.  $GNUSTEP_MAKEFILES wins when set;
// the remaining paths cover the common layouts (/System Gershwin layout,
// traditional /usr/GNUstep, and the Debian /usr/share/GNUstep layout).
+ (NSArray<NSString *> *)gnustepMakeDirectories
{
    NSMutableArray<NSString *> *dirs = [NSMutableArray array];
    NSString *env = [[[NSProcessInfo processInfo] environment]
        objectForKey:@"GNUSTEP_MAKEFILES"];
    if ([env length] > 0) [dirs addObject:env];
    [dirs addObjectsFromArray:@[
        @"/System/Library/Makefiles",
        @"/usr/GNUstep/System/Library/Makefiles",
        @"/usr/local/GNUstep/System/Library/Makefiles",
        @"/usr/share/GNUstep/Makefiles",
        @"/usr/local/share/GNUstep/Makefiles",
    ]];
    return dirs;
}

// Headers shipped with gnustep-make's TestFramework (the ObjectTesting
// unit-test framework used by many projects' test tools) live outside every
// distro include prefix and appear in no distro package database; they are
// present whenever gnustep-make is, so they must be treated as installed.
+ (BOOL)headerIsShippedWithGnustepMake:(NSString *)header
{
    static NSSet *shippedBasenames = nil;
    if (!shippedBasenames) {
        NSMutableSet *names = [NSMutableSet set];
        NSFileManager *fm = [NSFileManager defaultManager];
        for (NSString *dir in [self gnustepMakeDirectories]) {
            NSString *testFramework = [dir stringByAppendingPathComponent:
                @"TestFramework"];
            for (NSString *name in [fm contentsOfDirectoryAtPath:testFramework
                                                           error:NULL]) {
                if ([name hasSuffix:@".h"]) [names addObject:name];
            }
        }
        shippedBasenames = [[names copy] retain]; // app-lifetime singleton
    }

    return [shippedBasenames containsObject:[header lastPathComponent]];
}

// Resolution order: a header is resolved from (1) the project's own git repo,
// (2) the GNUstep / system installation, and only as a last resort (3) the
// package manager.  Layer 1 is handled by collectLocalFilenames below (headers
// whose basename exists in the tree are never considered).  Layer 2 is this
// method: GNUstep/ObjC runtime headers and anything already installed on the
// system are left alone.  Layer 3 (the package database) only sees headers
// that made it past both.
- (BOOL)headerIsSystem:(NSString *)header
    database:(GWHeaderDatabase *)db
    distro:(NSString *)distro
{
    // GNUstep and ObjC runtime headers are never resolved to packages: they
    // come from the GNUstep system domain, and the database simply has no
    // entries for them (Foundation.h etc. are not distro packages).  Match by
    // top-level directory so the whole GNUstep* family is covered
    // (GNUstepGUI/, GNUstepBase/, ...), not just the bare GNUstep/ prefix.
    NSString *firstComponent = [[header componentsSeparatedByString:@"/"] firstObject];
    if ([firstComponent isEqualToString:@"AppKit"]
        || [firstComponent isEqualToString:@"Foundation"]
        || [firstComponent isEqualToString:@"Cocoa"]
        || [firstComponent isEqualToString:@"gnustep"]
        || [firstComponent hasPrefix:@"GNUstep"]) {
        return NO;
    }

    // Anything already installed is fine; also covers AppKit/Foundation/objc
    // headers that shipped with the GNUstep installation.
    if ([db isHeaderInstalled:header distro:distro]) return NO;

    // Headers that come with gnustep-make itself (ObjectTesting TestFramework)
    // are outside every distro prefix and in no package database, but they are
    // on disk wherever gnustep-make is - never resolve them to packages.
    if ([[self class] headerIsShippedWithGnustepMake:header]) return NO;

    return YES;
}

// Extracts every header that is not project-local and not already installed,
// and resolves the packages that provide them.  Returns the distinct package
// names; unresolved headers are recorded for diagnostics but never fail the
// build.
- (NSArray<NSString *> *)resolveMissingPackagesInFiles:(NSArray<NSString *> *)files
    database:(GWHeaderDatabase *)db
    distro:(NSString *)distro
{
    NSSet *localFilenames = [self collectLocalFilenames];
    NSDictionary *localHeaderPaths = [self collectLocalHeaderPaths];
    NSMutableSet *seen = [NSMutableSet set];
    NSMutableDictionary *packageByHeader = [NSMutableDictionary dictionary];

    // The project's own headers are scanned because a compiled source imports
    // them, directly or through another header.  Scanning every header that
    // merely sits in the same directory would demand the libraries of code
    // that is not part of this build at all.
    NSMutableArray *worklist = [NSMutableArray arrayWithArray:files];
    NSMutableSet *scanned = [NSMutableSet setWithArray:files];

    for (NSUInteger index = 0; index < [worklist count]; index++) {
        NSString *path = worklist[index];
        NSString *content = [NSString stringWithContentsOfFile:path
                                                      encoding:NSUTF8StringEncoding
                                                         error:NULL];
        if (!content) continue;
        if (![content containsString:@"#"]) continue;

        NSArray *matches = [GWHeaderRegex() matchesInString:content
                                                     options:0
                                                       range:NSMakeRange(0, [content length])];

        // Preprocessor / comment state for this file, so dead-code imports
        // (commented out or behind a disabled #if) are not treated as missing.
        NSMutableDictionary *macros = [self _macroEnvironment];
        NSMutableArray *actives = [NSMutableArray array];
        NSMutableArray *inBlocks = [NSMutableArray array];
        NSMutableArray *lineRanges = [NSMutableArray array];
        NSMutableArray *uncertains = [NSMutableArray array];
        // __cplusplus is set only for C++ and Objective-C++ sources.
        NSString *ext = [[path pathExtension] lowercaseString];
        if (![@[@"mm", @"cc", @"cpp", @"cxx", @"hpp", @"hh"] containsObject:ext]) {
            macros[@"__cplusplus"] = [NSNull null];
        }
        [self _scanContent:content macros:macros
                lineActives:actives inBlockStarts:inBlocks ranges:lineRanges
                 uncertains:uncertains];
        BOOL optionalFile = _scannedWholeTree || [_optionalSources containsObject:path];

        for (NSTextCheckingResult *match in matches) {
            NSRange nameRange = [match rangeAtIndex:2];
            if (nameRange.location == NSNotFound) continue;
            NSString *header = [content substringWithRange:nameRange];

            // Quoted includes ('"..."') are project-local by convention: the
            // build resolves them relative to the project, so they can never
            // be installable system packages.  A missing one (e.g. an unused or
            // orphaned source file) must therefore not block the build.
            BOOL quoted = NO;
            NSRange delimRange = [match rangeAtIndex:1];
            if (delimRange.location != NSNotFound)
                quoted = [[content substringWithRange:delimRange] isEqualToString:@"\""];

            // Strip a leading slash or "./" from angle includes.
            while ([header hasPrefix:@"/"] || [header hasPrefix:@"./"]) {
                header = [header substringFromIndex:1];
            }
            if ([header length] == 0) continue;

            NSString *basename = [header lastPathComponent];
            BOOL dead = [self _shouldSkipHeaderAtMatch:match inContent:content
                                               actives:actives inBlocks:inBlocks
                                                ranges:lineRanges];

            // Layer 1: the header belongs to the project's own tree (git
            // repo / source checkout); never treat it as a system header, but
            // follow it, because what it imports is compiled too.
            if ([localFilenames containsObject:basename]) {
                NSString *local = localHeaderPaths[basename];
                if (!dead && local && ![scanned containsObject:local]) {
                    [scanned addObject:local];
                    [worklist addObject:local];
                }
                continue;
            }
            if ([seen containsObject:header]) continue;
            [seen addObject:header];

            // A commented-out or platform-disabled import is never compiled;
            // do not let it block the build.
            if (dead) continue;

            // Layer 2: GNUstep / system-installed headers need no package.
            if (![self headerIsSystem:header database:db distro:distro]) continue;

            // Blacklisted technologies are never offered for installation;
            // record them so the caller can suggest an alternative.
            if ([self isHeaderBlacklisted:header]) {
                if (![_blockedHeaders containsObject:header]) {
                    [_blockedHeaders addObject:header];
                }
                continue;
            }

            // Code that may not be built here (listed under a make
            // conditional, behind a macro nothing defines, or found by
            // scanning the whole tree) only gets a package when the database
            // knows the exact include name: a guess by file name alone
            // (sys/in.h as in.h) would install something unrelated for code
            // the compiler skips anyway.
            BOOL maybeUnbuilt = optionalFile
                || [self _isUncertainMatch:match ranges:lineRanges uncertains:uncertains];
            NSError *error = nil;
            if (maybeUnbuilt && !quoted
                && [[db packagesProvidingHeader:header distro:distro error:&error] count] == 0
                && !error) {
                if (![_optionalUnresolvedHeaders containsObject:header])
                    [_optionalUnresolvedHeaders addObject:header];
                [seen removeObject:header];
                continue;
            }

            // Layer 3 (last resort): resolve via the package manager database.
            NSString *package = [db packageForHeader:header distro:distro error:&error];
            if (error) {
                [self outputLine:[NSString stringWithFormat:
                    @"Preflight: could not look up %@: %@", header, [error localizedDescription]]];
                continue;
            }
            if (package) {
                packageByHeader[header] = package;
                if (![_resolvedHeaders containsObject:header])
                    [_resolvedHeaders addObject:header];
                // Optional until code that is built for sure needs it too.
                if (maybeUnbuilt) {
                    [_optionalResolvedHeaders addObject:header];
                    [seen removeObject:header];
                } else {
                    [_optionalResolvedHeaders removeObject:header];
                }
            } else {
                // A quoted (project-local) include that we cannot resolve is
                // the project's own concern, not an installable package, so it
                // must not abort the build.  Only genuinely external angle-bracket
                // ('<>') includes are hard failures.
                if (quoted) {
                    [self outputLine:[NSString stringWithFormat:
                        @"Preflight: skipping unresolved quoted include %@ "
                        "(project-local)", header]];
                    continue;
                }
                // Code that may not be built here (listed under a make
                // conditional, behind a macro nothing defines, or found by
                // scanning the whole tree) only gets a warning: the compiler
                // decides whether it really needs the header.
                if (maybeUnbuilt) {
                    if (![_optionalUnresolvedHeaders containsObject:header])
                        [_optionalUnresolvedHeaders addObject:header];
                    [seen removeObject:header];
                    continue;
                }
                [_optionalUnresolvedHeaders removeObject:header];
                if (![_unresolvedHeaders containsObject:header])
                    [_unresolvedHeaders addObject:header];
            }
        }
    }

    NSMutableArray *packages = [[packageByHeader allValues] mutableCopy];
    [packages sortUsingSelector:@selector(compare:)];
    NSMutableOrderedSet *distinct = [NSMutableOrderedSet orderedSetWithArray:packages];
    return [distinct array];
}

// Is the import at this match compiled only because an unknown macro counts
// as defined?
- (BOOL)_isUncertainMatch:(NSTextCheckingResult *)match
                   ranges:(NSArray *)ranges
               uncertains:(NSArray *)uncertains
{
    NSUInteger loc = match.range.location;
    for (NSUInteger k = 0; k < [ranges count] && k < [uncertains count]; k++) {
        NSRange r = [ranges[k] rangeValue];
        if (loc >= r.location && loc < r.location + r.length) {
            return [uncertains[k] boolValue];
        }
    }
    return NO;
}

#pragma mark - Output helpers

- (void)outputLine:(NSString *)line
{
    if (_output) _output(line);
}

#pragma mark - Consent

- (GWPreflightConsent)confirmInstallationOfPackages:(NSArray<NSString *> *)packages
{
    if (_installMissing) return GWPreflightConsentInstall;

    if (_consoleMode) {
        fprintf(stdout, "Build requires the following development packages:\n");
        for (NSString *p in packages) {
            fprintf(stdout, "  - %s\n", [p UTF8String]);
        }
        fprintf(stdout, "Install them now? [y/N] ");
        fflush(stdout);

        char buf[16] = {0};
        if (!fgets(buf, sizeof(buf), stdin)) return GWPreflightConsentCancel;
        char answer = buf[0];
        if (answer == 'y' || answer == 'Y') return GWPreflightConsentInstall;
        if (answer == 'c' || answer == 'C' || answer == 'q' || answer == 'Q')
            return GWPreflightConsentCancel;
        return GWPreflightConsentSkip; // N / default: skip installation
    }

    /* The build prepares off the main thread, but the alert must run on it. */
    __block GWPreflightConsent consent = GWPreflightConsentInstall;
    dispatch_block_t ask = ^{
        // GUI: NSAlert with Install (default), Skip, Cancel.
        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:@"Install required development packages?"];
        NSMutableString *info = [NSMutableString stringWithString:
            @"The build needs headers from these packages:\n\n"];
        for (NSString *p in packages) {
            [info appendFormat:@"    %@\n", p];
        }
        [info appendString:@"\nInstall them now?  Without them the build will likely fail."];
        [alert setInformativeText:info];
        [alert addButtonWithTitle:@"Install"];
        [alert addButtonWithTitle:@"Skip"];
        [alert addButtonWithTitle:@"Cancel"];
        [alert setAlertStyle:NSInformationalAlertStyle];
        // Same icon as the progress window (the product being built), so both
        // dialogs agree on what is being built; fall back to the app icon.
        NSImage *icon = self.iconImage ?: [NSApp applicationIconImage];
        if (icon) [alert setIcon:icon];

        NSInteger result = [alert runModal];
        if (result == NSAlertSecondButtonReturn) { consent = GWPreflightConsentSkip; return; }
        if (result == NSAlertThirdButtonReturn) { consent = GWPreflightConsentCancel; return; }
    };
    if ([NSThread isMainThread]) {
        ask();
    } else {
        dispatch_sync(dispatch_get_main_queue(), ask);
    }
    return consent;
}

#pragma mark - Verification

- (BOOL)verifyHeadersInstalled:(NSArray<NSString *> *)headers
    database:(GWHeaderDatabase *)db distro:(NSString *)distro
{
    BOOL ok = YES;
    for (NSString *h in headers) {
        if (![db isHeaderInstalled:h distro:distro]) {
            // Code that may not be built here decides for itself; the
            // compiler reports it if it is built after all.
            if ([_optionalResolvedHeaders containsObject:h]) {
                [self outputLine:[NSString stringWithFormat:
                    @"Preflight: %@ is still missing after install, but only "
                    "code that may not be built here uses it", h]];
                continue;
            }
            [self outputLine:[NSString stringWithFormat:
                @"Preflight: header still missing after install: %@", h]];
            ok = NO;
        }
    }
    return ok;
}

#pragma mark - Preprocessor / comment awareness

// What the preflight knows about preprocessor macros.  A name maps either to
// its value or to NSNull, which means "definitely not defined here"; a name
// with no entry at all is assumed defined, so we never accidentally skip a
// header that genuinely is included on this platform.
//
// The seed is the set of macros that are known to be UNDEFINED on the Gershwin
// host (GNUstep on Linux/BSD), so a header guarded by one of them (e.g.
// windows.h under `#ifdef __MINGW32__`, or a UIKit header under
// `#if TARGET_OS_IPHONE`) is not treated as a missing dependency.
static NSDictionary *GWCompilerMacros(void);

- (NSMutableDictionary *)_macroEnvironment
{
    static NSArray *undefinedNames = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        undefinedNames = [@[
            @"__MINGW32__", @"__MINGW64__", @"_M_IX86", @"_M_X64",
            @"_WIN32", @"_WIN64", @"WIN32", @"_WIN32_WINNT", @"__WIN32__",
            @"_MSC_VER", @"__MSC_VER", @"__CYGWIN__", @"__CYGWIN32__",
            @"TARGET_OS_WIN32", @"TARGET_OS_MAC", @"__APPLE__", @"__APPLE_CC__",
            @"__MACH__",
            @"TARGET_OS_IPHONE", @"TARGET_OS_IOS", @"TARGET_OS_TV",
            @"TARGET_OS_WATCH", @"TARGET_OS_VISION", @"TARGET_OS_EMBEDDED",
            @"TARGET_OS_SIMULATOR", @"TARGET_IPHONE_SIMULATOR",
        ] retain]; // app-lifetime singleton
    });

    if (!_makefileMacros && [_makefilePath length] > 0) {
        _makefileMacros = [[self macrosFromMakefile:_makefilePath
                                               seen:[NSMutableSet set]] copy];
    }

    NSMutableDictionary *macros = [NSMutableDictionary dictionary];
    for (NSString *name in undefinedNames) macros[name] = [NSNull null];
    [macros addEntriesFromDictionary:GWCompilerMacros()];
    [macros addEntriesFromDictionary:_makefileMacros ?: @{}];
    return macros;
}

// The macros the compiler predefines here, with the operating system and
// processor macros it does not define marked undefined.  Code for another
// system (#ifdef __NetBSD__, #ifdef MSDOS, #ifdef mips) is then dead code,
// so its headers are neither demanded nor matched by file name against
// unrelated packages, while #ifdef __linux__ on Linux stays compiled.
static NSDictionary *GWCompilerMacros(void)
{
    static NSDictionary *cached = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary *macros = [NSMutableDictionary dictionary];
        NSString *compiler = nil;
        for (NSString *dir in @[@"/usr/bin", @"/usr/local/bin", @"/bin"]) {
            for (NSString *name in @[@"clang", @"cc", @"gcc"]) {
                NSString *path = [dir stringByAppendingPathComponent:name];
                if ([[NSFileManager defaultManager] isExecutableFileAtPath:path]) {
                    compiler = path;
                    break;
                }
            }
            if (compiler) break;
        }
        if (compiler) {
            NSTask *task = [[NSTask alloc] init];
            NSPipe *pipe = [NSPipe pipe];
            [task setLaunchPath:compiler];
            [task setArguments:@[@"-dM", @"-E", @"-x", @"c", @"/dev/null"]];
            [task setStandardOutput:pipe];
            [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
            [task setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
            NSData *data = nil;
            @try {
                [task launch];
                data = [[pipe fileHandleForReading] readDataToEndOfFile];
                [task waitUntilExit];
            } @catch (NSException *e) {
                data = nil;
            }
            if ([task terminationStatus] != 0) data = nil;
            [task release];
            NSString *text = data ? [[[NSString alloc] initWithData:data
                encoding:NSUTF8StringEncoding] autorelease] : nil;
            for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
                if (![line hasPrefix:@"#define "]) continue;
                NSString *rest = [line substringFromIndex:8];
                NSRange space = [rest rangeOfString:@" "];
                if (space.location == NSNotFound) {
                    macros[rest] = @"1";
                } else {
                    NSString *name = [rest substringToIndex:space.location];
                    if ([name rangeOfString:@"("].location != NSNotFound) continue;
                    macros[name] = [rest substringFromIndex:NSMaxRange(space)];
                }
            }
        }
        // Only when the compiler answered can its silence about a system be
        // trusted.
        if ([macros count] > 0) {
            for (NSString *name in @[
                     @"linux", @"__linux", @"__linux__", @"__gnu_linux__",
                     @"freebsd", @"__FreeBSD__", @"__FreeBSD_kernel__",
                     @"netbsd", @"__NetBSD__", @"openbsd", @"__OpenBSD__",
                     @"__DragonFly__", @"bsdi", @"__bsdi__",
                     @"sun", @"__sun", @"__sun__", @"__svr4__", @"__SVR4",
                     @"_AIX", @"__hpux", @"hpux", @"__sgi", @"sgi",
                     @"MSDOS", @"__MSDOS__", @"__OS2__", @"__HAIKU__", @"__BEOS__",
                     @"mips", @"__mips", @"__mips__", @"__alpha__", @"__sparc__",
                     @"sparc", @"__hppa__", @"__ia64__", @"__m68k__",
                     @"__ppc__", @"__powerpc__", @"__powerpc64__",
                     @"__i386__", @"i386", @"__x86_64__", @"__aarch64__", @"__arm__"]) {
                if (macros[name] == nil) macros[name] = [NSNull null];
            }
        }
        cached = [macros copy];
    });
    return cached;
}

// The -D and -U flags the makefiles pass to the compiler.  A project switches
// whole features off that way (-DENABLE_SILC=0), and the sources then guard
// the feature's imports with that macro, so without these flags the preflight
// demands the libraries of every feature the build does not even compile.
- (NSDictionary *)macrosFromMakefile:(NSString *)makefilePath
                                seen:(NSMutableSet *)seenMakefiles
{
    NSString *standardized = [makefilePath stringByStandardizingPath];
    if (!standardized || [seenMakefiles containsObject:standardized]) return @{};
    [seenMakefiles addObject:standardized];

    NSString *text = [NSString stringWithContentsOfFile:standardized
                                               encoding:NSUTF8StringEncoding error:NULL];
    if (!text) return @{};

    NSMutableDictionary *macros = [NSMutableDictionary dictionary];
    NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    // A flag set only under a make conditional (ifeq ($(enable-goom),yes))
    // may not be set in this build, so it is left unknown rather than taken
    // as defined; an import that depends on it then counts as optional.
    NSMutableArray *unconditionalTokens = [NSMutableArray array];
    NSInteger depth = 0;
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSInteger step = GWMakeConditionalStep(line);
        if (step != 0) {
            depth = MAX(0, depth + step);
            continue;
        }
        if (depth > 0) continue;
        [unconditionalTokens addObjectsFromArray:
            [line componentsSeparatedByCharactersInSet:ws]];
    }
    for (NSString *token in unconditionalTokens) {
        NSString *flag = [token stringByTrimmingCharactersInSet:
            [NSCharacterSet characterSetWithCharactersInString:@"\\\"'"]];
        if ([flag hasPrefix:@"-U"] && [flag length] > 2) {
            macros[[flag substringFromIndex:2]] = [NSNull null];
            continue;
        }
        if (![flag hasPrefix:@"-D"] || [flag length] <= 2) continue;
        NSString *body = [flag substringFromIndex:2];
        NSRange eq = [body rangeOfString:@"="];
        if (eq.location == NSNotFound) {
            macros[body] = @"1";
        } else {
            macros[[body substringToIndex:eq.location]] =
                [body substringFromIndex:NSMaxRange(eq)];
        }
    }

    // A subproject compiles with its own flags, and its sources are scanned
    // together with the top level's, so both sets apply.
    NSString *dir = [standardized stringByDeletingLastPathComponent];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSRange assign = [line rangeOfString:@"="];
        if (assign.location == NSNotFound) continue;
        NSString *name = [[line substringToIndex:assign.location]
            stringByTrimmingCharactersInSet:
                [NSCharacterSet characterSetWithCharactersInString:@" \t+:"]];
        if (![name hasSuffix:@"SUBPROJECTS"]) continue;
        for (NSString *token in [[line substringFromIndex:NSMaxRange(assign)]
                 componentsSeparatedByCharactersInSet:ws]) {
            if ([token length] == 0 || [token isEqualToString:@"\\"]) continue;
            NSString *nested = [[dir stringByAppendingPathComponent:token]
                stringByAppendingPathComponent:@"GNUmakefile"];
            if (![fm fileExistsAtPath:nested]) continue;
            [macros addEntriesFromDictionary:
                [self macrosFromMakefile:nested seen:seenMakefiles]];
        }
    }

    return macros;
}

// Is this macro known to be undefined, i.e. would `defined(name)` be false?
// The macro an "#ifndef X" or "#if !defined(X)" line tests, or nil.
static NSString *GWGuardTestMacro(NSString *directive)
{
    static NSRegularExpression *re = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        re = [[NSRegularExpression alloc] initWithPattern:
            @"^#\\s*(?:ifndef\\s+([A-Za-z_][A-Za-z0-9_]*)|if\\s*!\\s*defined\\s*\\(?\\s*([A-Za-z_][A-Za-z0-9_]*)\\s*\\)?)\\s*$"
            options:0 error:NULL];
    });
    NSTextCheckingResult *m = [re firstMatchInString:directive options:0
                                               range:NSMakeRange(0, [directive length])];
    if (!m) return nil;
    for (NSUInteger g = 1; g <= 2; g++) {
        NSRange r = [m rangeAtIndex:g];
        if (r.location != NSNotFound) return [directive substringWithRange:r];
    }
    return nil;
}

// The macro a "#define X ..." line defines, or nil.
static NSString *GWDefinedMacroName(NSString *directive)
{
    static NSRegularExpression *re = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        re = [[NSRegularExpression alloc] initWithPattern:
            @"^#\\s*define\\s+([A-Za-z_][A-Za-z0-9_]*)"
            options:0 error:NULL];
    });
    NSTextCheckingResult *m = [re firstMatchInString:directive options:0
                                               range:NSMakeRange(0, [directive length])];
    return m ? [directive substringWithRange:[m rangeAtIndex:1]] : nil;
}

static BOOL GWMacroIsUndefined(NSDictionary *macros, NSString *name)
{
    id value = macros[name];
    return (value == [NSNull null]);
}

// Would the macro evaluate to zero in an `#if`?  An unknown macro counts as
// non-zero so a header that is really compiled is never skipped.
static BOOL GWMacroIsZero(NSDictionary *macros, NSString *name)
{
    id value = macros[name];
    if (value == nil) return NO;
    if (value == [NSNull null]) return YES;
    return ([value integerValue] == 0);
}

// Evaluate a `#if`/`#elif` expression.  Unsupported constructs fall back to
// "true" so we never skip a header that might actually be required.
- (BOOL)_evaluateIfExpression:(NSString *)expr macros:(NSDictionary *)macros
{
    if ([expr length] == 0) return YES;

    NSMutableArray *tokens = [NSMutableArray array];
    NSUInteger i = 0, n = [expr length];
    while (i < n) {
        unichar c = [expr characterAtIndex:i];
        if (isspace((int)c)) { i++; continue; }
        if (c == '(' || c == ')' || c == '!') {
            [tokens addObject:[NSString stringWithFormat:@"%C", c]];
            i++; continue;
        }
        if (c == '&' && i + 1 < n && [expr characterAtIndex:i + 1] == '&') {
            [tokens addObject:@"&&"]; i += 2; continue;
        }
        if (c == '|' && i + 1 < n && [expr characterAtIndex:i + 1] == '|') {
            [tokens addObject:@"||"]; i += 2; continue;
        }
        if (isalpha((int)c) || c == '_') {
            NSUInteger j = i;
            while (j < n && (isalnum((int)[expr characterAtIndex:j]) || [expr characterAtIndex:j] == '_')) j++;
            [tokens addObject:[expr substringWithRange:NSMakeRange(i, j - i)]];
            i = j; continue;
        }
        if (isdigit((int)c)) {
            NSUInteger j = i;
            while (j < n && isdigit((int)[expr characterAtIndex:j])) j++;
            [tokens addObject:[expr substringWithRange:NSMakeRange(i, j - i)]];
            i = j; continue;
        }
        // Unrecognized operator: bail out conservatively.
        return YES;
    }
    if ([tokens count] == 0) return YES;

    __block NSInteger pos = 0;
    __block BOOL (^parseOr)(void);
    __block BOOL (^parseAnd)(void);
    __block BOOL (^parseUnary)(void);
    __block BOOL (^parsePrimary)(void);

    parsePrimary = ^BOOL(void) {
        if (pos >= (NSInteger)[tokens count]) return YES;
        NSString *tok = tokens[pos];
        if ([tok isEqualToString:@"("]) {
            pos++;
            BOOL v = parseOr();
            if (pos < (NSInteger)[tokens count] && [tokens[pos] isEqualToString:@")"]) pos++;
            return v;
        }
        if ([tok isEqualToString:@"defined"]) {
            pos++;
            BOOL hasParen = NO;
            if (pos < (NSInteger)[tokens count] && [tokens[pos] isEqualToString:@"("]) {
                hasParen = YES; pos++;
            }
            NSString *m = (pos < (NSInteger)[tokens count]) ? tokens[pos] : @"";
            pos++;
            if (hasParen && pos < (NSInteger)[tokens count] && [tokens[pos] isEqualToString:@")"]) pos++;
            return !GWMacroIsUndefined(macros, m);
        }
        pos++;
        if ([tok isEqualToString:@"0"]) return NO;
        if ([tok isEqualToString:@"1"]) return YES;
        // A one-argument macro call whose expansion the environment knows by
        // the joined name, e.g. ENABLE(SILC) against -DENABLE_SILC=0.  These
        // feature gates expand to `defined(ENABLE_SILC) && ENABLE_SILC`, so
        // the joined macro decides the whole expression.
        if (pos + 2 < (NSInteger)[tokens count] && [tokens[pos] isEqualToString:@"("]
            && [tokens[pos + 2] isEqualToString:@")"]) {
            NSString *joined = [NSString stringWithFormat:@"%@_%@", tok, tokens[pos + 1]];
            if (macros[joined] != nil) {
                pos += 3;
                return !GWMacroIsUndefined(macros, joined)
                    && !GWMacroIsZero(macros, joined);
            }
        }
        if (GWMacroIsZero(macros, tok)) return NO;
        // Unknown identifier (a build-time macro): assume defined.
        return YES;
    };
    parseUnary = ^BOOL(void) {
        if (pos < (NSInteger)[tokens count] && [tokens[pos] isEqualToString:@"!"]) {
            pos++;
            return !parseUnary();
        }
        return parsePrimary();
    };
    parseAnd = ^BOOL(void) {
        BOOL v = parseUnary();
        while (pos < (NSInteger)[tokens count] && [tokens[pos] isEqualToString:@"&&"]) {
            pos++;
            v = v && parseUnary();
        }
        return v;
    };
    parseOr = ^BOOL(void) {
        BOOL v = parseAnd();
        while (pos < (NSInteger)[tokens count] && [tokens[pos] isEqualToString:@"||"]) {
            pos++;
            v = v || parseAnd();
        }
        return v;
    };
    return parseOr();
}

// Does a #if expression name a macro nothing tells us about?  Such a branch is
// taken only because unknown macros count as defined, so what it imports may
// well not be compiled here.
static BOOL GWExpressionNamesUnknownMacro(NSString *expr, NSDictionary *macros)
{
    static NSRegularExpression *identifier = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        identifier = [[NSRegularExpression alloc]
            initWithPattern:@"[A-Za-z_][A-Za-z0-9_]*" options:0 error:NULL];
    });
    for (NSTextCheckingResult *m in [identifier matchesInString:expr options:0
                                                         range:NSMakeRange(0, [expr length])]) {
        NSString *name = [expr substringWithRange:m.range];
        if ([name isEqualToString:@"defined"]) continue;
        if (macros[name] == nil) return YES;
    }
    return NO;
}

// Update the conditional stack for one preprocessor directive line (the leading
// '#' already stripped).  Stack entries are @[taken, active, uncertain], where
// uncertain means the branch is taken only because an unknown macro counts as
// defined.
- (void)_applyDirective:(NSString *)directive
                toStack:(NSMutableArray *)stack
                 macros:(NSMutableDictionary *)macros
{
    NSString *body = [[directive substringFromIndex:1]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSUInteger wordEnd = [body length];
    NSRange space = [body rangeOfString:@" "];
    NSRange paren = [body rangeOfString:@"("];
    if (space.location != NSNotFound) wordEnd = MIN(wordEnd, space.location);
    if (paren.location != NSNotFound) wordEnd = MIN(wordEnd, paren.location);
    NSString *word = [[body substringToIndex:wordEnd] lowercaseString];
    NSString *rest = [[body substringFromIndex:wordEnd]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];

    // A source file may switch a feature off for itself before testing it.
    if ([word isEqualToString:@"undef"]) {
        if ([rest length] > 0) macros[rest] = [NSNull null];
        return;
    }
    if ([word isEqualToString:@"endif"]) {
        if ([stack count] > 0) [stack removeLastObject];
        return;
    }
    if ([word isEqualToString:@"else"]) {
        if ([stack count] > 0) {
            NSMutableArray *top = [stack lastObject];
            top[1] = @(![top[0] boolValue]);
            top[0] = @YES;
            // The other side of an uncertain test is just as uncertain.
        }
        return;
    }

    BOOL cond = YES;
    BOOL uncertain = NO;
    if ([word isEqualToString:@"ifdef"] || [word isEqualToString:@"ifndef"]) {
        NSString *m = [rest stringByReplacingOccurrencesOfString:@"(" withString:@""];
        m = [m stringByReplacingOccurrencesOfString:@")" withString:@""];
        m = [m stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        BOOL defined = !GWMacroIsUndefined(macros, m);
        cond = [word isEqualToString:@"ifdef"] ? defined : !defined;
        uncertain = (macros[m] == nil);
    } else if ([word isEqualToString:@"if"] || [word isEqualToString:@"elif"]) {
        cond = [self _evaluateIfExpression:rest macros:macros];
        uncertain = GWExpressionNamesUnknownMacro(rest, macros);
    } else {
        return; // not a conditional directive
    }

    if ([word isEqualToString:@"elif"]) {
        if ([stack count] > 0) {
            NSMutableArray *top = [stack lastObject];
            if ([top[0] boolValue]) {
                top[1] = @NO;
            } else {
                top[1] = @(cond);
                top[0] = @(cond);
            }
            if ([top count] > 2 && uncertain) top[2] = @YES;
        }
    } else {
        [stack addObject:[NSMutableArray arrayWithObjects:@(cond), @(cond), @(uncertain), nil]];
    }
}

// Precompute, per source line, whether it is compiled (all enclosing
// conditionals active) and whether it begins inside a block comment.
- (void)_scanContent:(NSString *)content
              macros:(NSMutableDictionary *)macros
        lineActives:(NSMutableArray *)actives
      inBlockStarts:(NSMutableArray *)inBlocks
             ranges:(NSMutableArray *)ranges
{
    [self _scanContent:content macros:macros lineActives:actives
         inBlockStarts:inBlocks ranges:ranges uncertains:nil];
}

// As above, and also per line whether it is compiled only because an unknown
// macro counts as defined (uncertains may be nil).
- (void)_scanContent:(NSString *)content
              macros:(NSMutableDictionary *)macros
        lineActives:(NSMutableArray *)actives
      inBlockStarts:(NSMutableArray *)inBlocks
             ranges:(NSMutableArray *)ranges
          uncertains:(NSMutableArray *)uncertains
{
    NSUInteger len = [content length];
    NSUInteger i = 0;
    BOOL inBlock = NO;
    NSMutableArray *stack = [NSMutableArray array];
    NSUInteger directiveCount = 0;
    NSString *guardMacro = nil;

    while (i < len) {
        NSRange nl = [content rangeOfString:@"\n"
                                    options:0
                                      range:NSMakeRange(i, len - i)];
        NSUInteger lineEnd = (nl.location == NSNotFound) ? len : nl.location;
        NSRange lineRange = NSMakeRange(i, lineEnd - i);
        [ranges addObject:[NSValue valueWithRange:lineRange]];
        [inBlocks addObject:@(inBlock)];

        NSString *line = [content substringWithRange:lineRange];
        NSMutableString *clean = [NSMutableString string];
        for (NSUInteger j = 0; j < [line length]; j++) {
            unichar c = [line characterAtIndex:j];
            if (inBlock) {
                if (c == '*' && j + 1 < [line length] && [line characterAtIndex:j + 1] == '/') {
                    inBlock = NO; j++;
                }
                continue;
            }
            if (c == '/' && j + 1 < [line length] && [line characterAtIndex:j + 1] == '/') break;
            if (c == '/' && j + 1 < [line length] && [line characterAtIndex:j + 1] == '*') {
                inBlock = YES; j++; continue;
            }
            [clean appendFormat:@"%C", c];
        }

        NSString *trimmed = [clean stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceCharacterSet]];
        if ([trimmed length] > 0 && [trimmed characterAtIndex:0] == '#') {
            directiveCount++;
            if (directiveCount == 1) {
                guardMacro = GWGuardTestMacro(trimmed);
            } else if (directiveCount == 2 && guardMacro
                       && [stack count] == 1
                       && [GWDefinedMacroName(trimmed) isEqualToString:guardMacro]) {
                // An include guard: "#ifndef X" followed by "#define X".
                // X is not defined the first time the file is read, so the
                // whole file is compiled; counting the unknown X as defined
                // would hide every import the header makes.
                NSMutableArray *top = [stack lastObject];
                top[0] = @YES;
                top[1] = @YES;
                if ([top count] > 2) top[2] = @NO;
                macros[guardMacro] = @"1";
            }
            [self _applyDirective:trimmed toStack:stack macros:macros];
        }

        BOOL active = YES;
        BOOL uncertain = NO;
        for (NSArray *st in stack) {
            if (![st[1] boolValue]) { active = NO; break; }
            if ([st count] > 2 && [st[2] boolValue]) uncertain = YES;
        }
        [actives addObject:@(active)];
        [uncertains addObject:@(uncertain)];
        i = lineEnd + 1;
    }
}

// Decide whether a regex-matched import is dead code (commented out or inside a
// disabled preprocessor block) and therefore must not be treated as a missing
// dependency.  `match.range` must be the range of the leading '#'.
- (BOOL)_shouldSkipHeaderAtMatch:(NSTextCheckingResult *)match
                       inContent:(NSString *)content
                        actives:(NSArray *)actives
                       inBlocks:(NSArray *)inBlocks
                         ranges:(NSArray *)ranges
{
    NSUInteger loc = match.range.location;
    NSInteger idx = -1;
    for (NSInteger k = 0; k < (NSInteger)[ranges count]; k++) {
        NSRange r = [ranges[k] rangeValue];
        if (loc >= r.location && loc < r.location + r.length) { idx = k; break; }
    }
    if (idx < 0) return NO;
    if (![actives[idx] boolValue]) return YES;

    NSRange lineRange = [ranges[idx] rangeValue];
    NSString *line = [content substringWithRange:lineRange];
    NSUInteger offset = loc - lineRange.location;
    NSString *before = [line substringToIndex:offset];

    if ([before containsString:@"//"]) return YES;

    // Block comment that opened (and never closed) before this point.
    NSRange start = [before rangeOfString:@"/*"];
    if (start.location != NSNotFound) {
        NSRange end = [before rangeOfString:@"*/"
                                     options:0
                                       range:NSMakeRange(start.location,
                                                         [before length] - start.location)];
        if (end.location == NSNotFound) return YES;
    } else if ([inBlocks[idx] boolValue]) {
        return YES;
    }
    return NO;
}

#pragma mark - Run

- (GWPreflightDecision)runWithProgress:(nullable GWPreflightProgressBlock)progress
                                output:(nullable GWPreflightOutputBlock)output
                                 error:(NSError **)error
{
    _output = output;
    _progress = progress;

    GWHeaderDatabase *db = [GWHeaderDatabase sharedDatabase];
    if (!db || ![db isOpen]) {
        if (error) {
            *error = [NSError errorWithDomain:GWPackageManagerErrorDomain
                                         code:GWPackageManagerErrorDatabaseUnavailable
                                     userInfo:@{NSLocalizedDescriptionKey:
                                         @"The package header database could not be opened."}];
        }
        return GWPreflightDecisionAbort;
    }

    NSString *distro = [db databaseDistroForCurrentOS];
    if (!distro) {
        // No database data for this OS family (e.g. OpenBSD): preflight is a
        // no-op and the build proceeds as before.
        [self outputLine:@"Preflight: no header database for this OS; skipping."];
        return GWPreflightDecisionProceed;
    }

    [self outputLine:@"Preflight: scanning sources for system headers…"];
    NSArray *files = [self collectSourceFiles];
    if ([files count] == 0) {
        [self outputLine:@"Preflight: no source files found; skipping."];
        return GWPreflightDecisionProceed;
    }

    NSArray *packages = [self resolveMissingPackagesInFiles:files
                                                   database:db distro:distro];
    if ([_blockedHeaders count] > 0) {
        [self outputLine:[NSString stringWithFormat:
            @"Preflight: these headers require unsupported technologies and "
            "will not be installed:\n    %@\n"
            "Consider using an alternative technology.",
            [_blockedHeaders componentsJoinedByString:@", "]]];
    }
    // A header we cannot install is a hard stop: there is no point launching a
    // build that will fail on it, and proceeding has crashed the app in the
    // past.  Tell the user exactly which header is missing so they can install
    // it first.
    if ([_unresolvedHeaders count] > 0) {
        NSString *missing = [_unresolvedHeaders componentsJoinedByString:@", "];
        [self outputLine:[NSString stringWithFormat:
            @"Preflight: %lu required header(s) are missing and have no "
            "installable package: %@",
            (unsigned long)[_unresolvedHeaders count], missing]];
        if (error) {
            *error = [NSError errorWithDomain:GWPackageManagerErrorDomain
                                         code:GWPackageManagerErrorCommandFailed
                                     userInfo:@{NSLocalizedDescriptionKey:
                [NSString stringWithFormat:
                    NSLocalizedString(@"The following header(s) are missing and must be installed before building: %@",
                                      @"Preflight error: missing headers"),
                    missing]}];
        }
        return GWPreflightDecisionAbort;
    }
    if ([_optionalUnresolvedHeaders count] > 0) {
        [self outputLine:[NSString stringWithFormat:
            @"Preflight: %lu header(s) are missing, but only code that may not "
            "be built here uses them; building anyway: %@",
            (unsigned long)[_optionalUnresolvedHeaders count],
            [_optionalUnresolvedHeaders componentsJoinedByString:@", "]]];
    }
    if ([packages count] == 0) {
        [self outputLine:@"Preflight: all headers available; nothing to install."];
        return GWPreflightDecisionProceed;
    }

    [_pendingPackages setArray:packages];

    [self outputLine:[NSString stringWithFormat:
        @"Preflight: %lu development package(s) needed.", (unsigned long)[packages count]]];

    GWPreflightConsent consent = [self confirmInstallationOfPackages:packages];
    if (consent == GWPreflightConsentCancel) {
        [self outputLine:@"Preflight: cancelled by user."];
        return GWPreflightDecisionAbort; // error left nil: user cancel
    }
    if (consent == GWPreflightConsentSkip) {
        [self outputLine:@"Preflight: packages not installed; the build will likely "
            "fail on missing headers."];
        return GWPreflightDecisionProceed;
    }

    GWPackageManager *pm = [GWPackageManager sharedManager];
    BOOL installed = [pm installPackages:packages
                          localFilePaths:@[]
                               progress:self
                                  error:error];
    if (!installed) {
        if (error && *error == nil) {
            *error = [NSError errorWithDomain:GWPackageManagerErrorDomain
                                         code:GWPackageManagerErrorCommandFailed
                                     userInfo:@{NSLocalizedDescriptionKey:
                                         @"Installation of required packages failed."}];
        }
        return GWPreflightDecisionAbort;
    }
    _installedPackages = YES;

    // Drop the stale basename cache so verification sees freshly installed
    // headers on the filesystem instead of the pre-install snapshot.
    [db invalidateInstalledBasenames];

    // Fail hard: the build must not run with headers we promised to provide.
    if (![self verifyHeadersInstalled:_resolvedHeaders
                             database:db distro:distro]) {
        if (error) {
            *error = [NSError errorWithDomain:GWPackageManagerErrorDomain
                                         code:GWPackageManagerErrorCommandFailed
                                     userInfo:@{NSLocalizedDescriptionKey:
                                         @"Installed packages did not provide the required headers."}];
        }
        return GWPreflightDecisionAbort;
    }

    [self outputLine:@"Preflight: required packages installed successfully."];
    return GWPreflightDecisionProceed;
}

- (void)installDidProgress:(float)progress message:(NSString *)message
{
    if (_progress) _progress(progress, message);
}

- (void)installDidOutputLine:(NSString *)line
{
    [self outputLine:line];
}

@end