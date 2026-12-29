/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTManifest.h"
#import "BTYAMLReader.h"

NSString * const BTManifestErrorDomain = @"BTManifestErrorDomain";

static NSString * const kHistory =
    @"https://api.github.com/repos/microsoft/winget-pkgs/commits?per_page=1&path=";
static NSString * const kRepository = @"https://raw.githubusercontent.com/microsoft/winget-pkgs/master/";

static NSError *ManifestError(NSString *text)
{
    return [NSError errorWithDomain:BTManifestErrorDomain
                               code:1
                           userInfo:[NSDictionary dictionaryWithObject:text forKey:NSLocalizedDescriptionKey]];
}

#pragma mark The keys of the format

/*
 * What may stand where, after the published schemas up to 1.28.  Words end
 * in "{name}" for a map and "[name]" for a list of maps that name describes,
 * in "[]" for a list of text; the others hold text.
 */
static NSDictionary *Schema(void)
{
    static NSDictionary *schema = nil;
    if (schema != nil)
    {
        return schema;
    }
    NSString *shared = @"AppsAndFeaturesEntries[entry] ArchiveBinariesDependOnPath Authentication{authentication} "
        @"Capabilities[] Commands[] Dependencies{dependencies} DesiredStateConfiguration{configuration} "
        @"DisplayInstallWarnings DownloadCommandProhibited ElevationRequirement ExpectedReturnCodes[code] "
        @"FileExtensions[] InstallLocationRequired InstallModes[] InstallationMetadata{metadata} "
        @"InstallerAbortsTerminal InstallerLocale InstallerSuccessCodes[] InstallerSwitches{switches} InstallerType "
        @"Markets{markets} MinimumOSVersion NestedInstallerFiles[nested] NestedInstallerType PackageFamilyName "
        @"Platform[] ProductCode Protocols[] ReleaseDate RepairBehavior RequireExplicitUpgrade "
        @"RestrictedCapabilities[] Scope UnsupportedArguments[] UnsupportedOSArchitectures[] UpgradeBehavior ";
    NSString *texts = @"Agreements[agreement] Author Copyright CopyrightUrl Description Documentations[document] "
        @"Icons[icon] InstallationNotes License LicenseUrl PackageLocale PackageName PackageUrl PrivacyUrl Publisher "
        @"PublisherSupportUrl PublisherUrl PurchaseUrl ReleaseNotes ReleaseNotesUrl ShortDescription Tags[] ";
    NSString *head = @"ManifestType ManifestVersion PackageIdentifier PackageVersion ";
    NSString *installers = @"Channel Installers[installer] ";
    NSDictionary *words = [NSDictionary dictionaryWithObjectsAndKeys:
        [head stringByAppendingString:@"DefaultLocale"], @"version",
        [head stringByAppendingFormat:@"%@%@", shared, installers], @"installer file",
        [head stringByAppendingFormat:@"%@Moniker", texts], @"defaultLocale",
        [head stringByAppendingString:texts], @"locale",
        [head stringByAppendingFormat:@"%@%@%@Moniker Localization[localization]", shared, installers, texts],
        @"merged",
        texts, @"localization",
        [shared stringByAppendingString:@"Architecture InstallerSha256 InstallerUrl SignatureSha256"], @"installer",
        @"DisplayName DisplayVersion InstallerType ProductCode Publisher UpgradeCode", @"entry",
        @"AuthenticationType MicrosoftEntraIdAuthenticationInfo{entra}", @"authentication",
        @"Resource Scope", @"entra",
        @"ExternalDependencies[] PackageDependencies[package] WindowsFeatures[] WindowsLibraries[]", @"dependencies",
        @"MinimumVersion PackageIdentifier", @"package",
        @"DSCv3{dsc} PowerShell[module]", @"configuration",
        @"Resources[dscresource]", @"dsc",
        @"Type", @"dscresource",
        @"ModuleName RepositoryUrl Resources[resource]", @"module",
        @"Name", @"resource",
        @"InstallerReturnCode ReturnResponse ReturnResponseUrl", @"code",
        @"DefaultInstallLocation Files[file]", @"metadata",
        @"DisplayName FileSha256 FileType InvocationParameter RelativeFilePath", @"file",
        @"Custom InstallLocation Interactive Log Repair Silent SilentWithProgress Upgrade", @"switches",
        @"PortableCommandAlias RelativeFilePath", @"nested",
        @"AllowedMarkets[] ExcludedMarkets[]", @"markets",
        @"Agreement AgreementLabel AgreementUrl", @"agreement",
        @"DocumentLabel DocumentUrl", @"document",
        @"IconFileType IconResolution IconSha256 IconTheme IconUrl", @"icon", nil];
    NSMutableDictionary *built = [NSMutableDictionary dictionary];
    for (NSString *kind in words)
    {
        NSMutableDictionary *keys = [NSMutableDictionary dictionary];
        for (NSString *word in [[words objectForKey:kind] componentsSeparatedByString:@" "])
        {
            NSUInteger length = [word rangeOfCharacterFromSet:
                [NSCharacterSet characterSetWithCharactersInString:@"{["]].location;
            if (length == NSNotFound)
            {
                length = [word length];
            }
            if (length > 0)
            {
                [keys setObject:[word substringFromIndex:length] forKey:[word substringToIndex:length]];
            }
        }
        [built setObject:keys forKey:kind];
    }
    schema = [built copy];
    return schema;
}

static BOOL IsMap(id value)
{
    return [value isKindOfClass:[BTYAMLMap class]];
}

static NSError *CheckMap(BTYAMLMap *map, NSString *kind)
{
    NSDictionary *allowed = [Schema() objectForKey:kind];
    for (NSString *key in [map keys])
    {
        NSString *form = [allowed objectForKey:key];
        id value = [map objectForKey:key];
        NSUInteger line = [map lineForKey:key];
        if (form == nil)
        {
            return BTYAMLError(line, [NSString stringWithFormat:@"The key %@ is not known here.", key]);
        }
        if (value == nil)
        {
            continue;
        }
        BOOL isList = [form hasPrefix:@"["];
        NSString *inner = [form length] > 2 ? [form substringWithRange:NSMakeRange(1, [form length] - 2)] : nil;
        NSArray *items = isList && [value isKindOfClass:[NSArray class]] ? value : [NSArray arrayWithObject:value];
        if (isList != [value isKindOfClass:[NSArray class]])
        {
            return BTYAMLError(line, [NSString stringWithFormat:@"%@ has a value of the wrong kind.", key]);
        }
        for (id item in items)
        {
            if (inner != nil ? !IsMap(item) : ![item isKindOfClass:[NSString class]])
            {
                return BTYAMLError(line, [NSString stringWithFormat:@"%@ has a value of the wrong kind.", key]);
            }
            NSError *problem = inner != nil ? CheckMap(item, inner) : nil;
            if (problem != nil)
            {
                return problem;
            }
        }
    }
    return nil;
}

#pragma mark Installers

@interface BTInstaller ()
- (NSError *)readMap:(BTYAMLMap *)own root:(BTYAMLMap *)root line:(NSUInteger)line;
- (BOOL)refusesArchitecture:(NSString *)architecture;
@end

@implementation BTInstaller

@synthesize architecture = _architecture;
@synthesize type = _type;
@synthesize nestedType = _nestedType;
@synthesize nestedPaths = _nestedPaths;
@synthesize scope = _scope;
@synthesize locale = _locale;
@synthesize URL = _URL;
@synthesize sha256 = _sha256;
@synthesize switches = _switches;
@synthesize productCode = _productCode;
@synthesize packageDependencies = _packageDependencies;
@synthesize successCodes = _successCodes;
@synthesize releaseDate = _releaseDate;

- (void)dealloc
{
    [_architecture release];
    [_type release];
    [_nestedType release];
    [_nestedPaths release];
    [_scope release];
    [_locale release];
    [_URL release];
    [_sha256 release];
    [_switches release];
    [_productCode release];
    [_packageDependencies release];
    [_successCodes release];
    [_refusedArchitectures release];
    [_releaseDate release];
    [super dealloc];
}

static id Inherited(BTYAMLMap *own, BTYAMLMap *root, NSString *key)
{
    id value = [own objectForKey:key];
    return value != nil ? value : [root objectForKey:key];
}

static NSUInteger LineOf(BTYAMLMap *own, BTYAMLMap *root, NSString *key, NSUInteger otherwise)
{
    NSUInteger line = [own lineForKey:key];
    if (line == 0)
    {
        line = [root lineForKey:key];
    }
    return line != 0 ? line : otherwise;
}

/* What the makers of these installers define for every one of them. */
static NSDictionary *UsualSwitches(NSString *type)
{
    if ([type isEqualToString:@"inno"])
    {
        return [NSDictionary dictionaryWithObjectsAndKeys:
            @"/SP- /VERYSILENT /SUPPRESSMSGBOXES /NORESTART", @"Silent",
            @"/SP- /SILENT /SUPPRESSMSGBOXES /NORESTART", @"SilentWithProgress",
            @"/LOG=\"<LOGPATH>\"", @"Log",
            @"/DIR=\"<INSTALLPATH>\"", @"InstallLocation", nil];
    }
    if ([type isEqualToString:@"nullsoft"])
    {
        return [NSDictionary dictionaryWithObjectsAndKeys:
            @"/S", @"Silent",
            @"/S", @"SilentWithProgress",
            @"/D=<INSTALLPATH>", @"InstallLocation", nil];
    }
    if ([type isEqualToString:@"wix"] || [type isEqualToString:@"msi"] || [type isEqualToString:@"burn"])
    {
        return [NSDictionary dictionaryWithObjectsAndKeys:
            @"/quiet /norestart", @"Silent",
            @"/passive /norestart", @"SilentWithProgress",
            @"/log \"<LOGPATH>\"", @"Log",
            @"TARGETDIR=\"<INSTALLPATH>\"", @"InstallLocation", nil];
    }
    return [NSDictionary dictionary];
}

static BOOL IsHash(NSString *text)
{
    NSCharacterSet *others = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"] invertedSet];
    return [text length] == 64 && [text rangeOfCharacterFromSet:others].location == NSNotFound;
}

/* A path inside a zip must stay inside. */
static NSString *SafeRelativePath(NSString *path)
{
    NSString *clean = [path stringByReplacingOccurrencesOfString:@"\\" withString:@"/"];
    while ([clean hasPrefix:@"./"])
    {
        clean = [clean substringFromIndex:2];
    }
    if ([clean length] == 0 || [clean hasPrefix:@"/"] || [clean rangeOfString:@":"].location != NSNotFound
        || [[clean componentsSeparatedByString:@"/"] containsObject:@".."])
    {
        return nil;
    }
    return clean;
}

- (NSError *)readMap:(BTYAMLMap *)own root:(BTYAMLMap *)root line:(NSUInteger)line
{
    _architecture = [[[own objectForKey:@"Architecture"] lowercaseString] copy];
    NSArray *architectures = [NSArray arrayWithObjects:@"x64", @"x86", @"arm64", @"arm", @"neutral", nil];
    if (![architectures containsObject:_architecture])
    {
        return BTYAMLError(LineOf(own, nil, @"Architecture", line), @"The architecture is missing or not known.");
    }
    _type = [[Inherited(own, root, @"InstallerType") lowercaseString] copy];
    NSArray *types = [NSArray arrayWithObjects:@"inno", @"nullsoft", @"wix", @"msi", @"burn", @"exe", @"zip",
                                       @"portable", @"msix", @"appx", @"msstore", @"pwa", @"font", nil];
    if (![types containsObject:_type])
    {
        return BTYAMLError(LineOf(own, root, @"InstallerType", line), @"The installer type is missing or not known.");
    }
    if ([_type isEqualToString:@"zip"])
    {
        NSUInteger at = LineOf(own, root, @"NestedInstallerType", line);
        _nestedType = [[Inherited(own, root, @"NestedInstallerType") lowercaseString] copy];
        if (![types containsObject:_nestedType] || [_nestedType isEqualToString:@"zip"])
        {
            return BTYAMLError(at, @"The type of the installer in the archive is missing or not known.");
        }
        NSMutableArray *paths = [NSMutableArray array];
        for (BTYAMLMap *file in Inherited(own, root, @"NestedInstallerFiles"))
        {
            NSString *path = SafeRelativePath([file objectForKey:@"RelativeFilePath"]);
            if (path == nil)
            {
                return BTYAMLError(LineOf(own, root, @"NestedInstallerFiles", line),
                                   @"A path in the archive is missing or leads out of it.");
            }
            [paths addObject:path];
        }
        if ([paths count] == 0)
        {
            return BTYAMLError(at, @"The installer in the archive is not named.");
        }
        _nestedPaths = [paths copy];
    }
    _scope = [[Inherited(own, root, @"Scope") lowercaseString] copy];
    if (_scope != nil && ![_scope isEqualToString:@"machine"] && ![_scope isEqualToString:@"user"])
    {
        return BTYAMLError(LineOf(own, root, @"Scope", line), @"The scope is not known.");
    }
    _locale = [Inherited(own, root, @"InstallerLocale") copy];

    /* Store entries have a product id and no file to load. */
    if (![_type isEqualToString:@"msstore"])
    {
        NSString *address = [own objectForKey:@"InstallerUrl"];
        _URL = address != nil ? [[NSURL URLWithString:address] retain] : nil;
        NSString *scheme = [[_URL scheme] lowercaseString];
        if ((![scheme isEqualToString:@"https"] && ![scheme isEqualToString:@"http"]) || [[_URL host] length] == 0)
        {
            return BTYAMLError(LineOf(own, nil, @"InstallerUrl", line), @"The address of the installer cannot be used.");
        }
        _sha256 = [[[own objectForKey:@"InstallerSha256"] lowercaseString] copy];
        if (!IsHash(_sha256))
        {
            return BTYAMLError(LineOf(own, nil, @"InstallerSha256", line), @"The checksum is missing or damaged.");
        }
    }

    NSMutableDictionary *switches = [NSMutableDictionary dictionaryWithDictionary:
        UsualSwitches([self effectiveType])];
    BTYAMLMap *levels[2] = { [root objectForKey:@"InstallerSwitches"], [own objectForKey:@"InstallerSwitches"] };
    for (int i = 0; i < 2; i++)
    {
        for (NSString *key in [levels[i] keys])
        {
            NSString *value = [levels[i] objectForKey:key];
            if (value != nil)
            {
                [switches setObject:value forKey:key];
            }
        }
    }
    _switches = [switches copy];
    _productCode = [Inherited(own, root, @"ProductCode") copy];
    _releaseDate = [Inherited(own, root, @"ReleaseDate") copy];

    /* An installer's own dependencies replace those of the whole file. */
    BTYAMLMap *dependencies = Inherited(own, root, @"Dependencies");
    NSMutableArray *packages = [NSMutableArray array];
    for (BTYAMLMap *package in [dependencies objectForKey:@"PackageDependencies"])
    {
        NSString *identifier = [package objectForKey:@"PackageIdentifier"];
        if (identifier == nil)
        {
            return BTYAMLError([dependencies lineForKey:@"PackageDependencies"], @"A dependency has no name.");
        }
        [packages addObject:identifier];
    }
    _packageDependencies = [packages copy];

    NSMutableArray *codes = [NSMutableArray array];
    for (NSString *code in Inherited(own, root, @"InstallerSuccessCodes"))
    {
        [codes addObject:[NSNumber numberWithLongLong:[code longLongValue]]];
    }
    _successCodes = [codes copy];
    NSMutableArray *refused = [NSMutableArray array];
    for (NSString *architecture in Inherited(own, root, @"UnsupportedOSArchitectures"))
    {
        [refused addObject:[architecture lowercaseString]];
    }
    _refusedArchitectures = [refused copy];
    return nil;
}

- (NSString *)effectiveType
{
    return _nestedType != nil ? _nestedType : _type;
}

- (BOOL)refusesArchitecture:(NSString *)architecture
{
    return [_refusedArchitectures containsObject:architecture];
}

- (NSString *)customArguments
{
    return [_switches objectForKey:@"Custom"];
}

+ (NSString *)silentArgumentsForType:(NSString *)type
{
    return [UsualSwitches(type) objectForKey:@"Silent"];
}

- (NSString *)silentArguments
{
    NSString *silent = [_switches objectForKey:@"Silent"];
    NSString *custom = [self customArguments];
    if (silent == nil || custom == nil)
    {
        return silent;
    }
    return [NSString stringWithFormat:@"%@ %@", silent, custom];
}

- (NSString *)silentArgumentsForFolder:(NSString *)folder
{
    NSString *silent = [self silentArguments];
    /* Installers made with Qt's framework, which alone has this switch, find
       no usable folder of their own under Wine and then ask for one. */
    if ([silent rangeOfString:@"--confirm-command"].length == 0 || [silent rangeOfString:@"--root"].length > 0) {
        return silent;
    }
    return [silent stringByAppendingFormat:@" --root \"%@\"", folder];
}

- (BOOL)isUsable
{
    NSArray *types = [NSArray arrayWithObjects:@"inno", @"nullsoft", @"wix", @"msi", @"burn", @"exe", @"portable", nil];
    return [types containsObject:[self effectiveType]] && ![_architecture hasPrefix:@"arm"];
}

@end

#pragma mark The manifest

@implementation BTManifest

@synthesize identifier = _identifier;
@synthesize version = _version;
@synthesize defaultLocale = _defaultLocale;
@synthesize installers = _installers;

- (id)init
{
    self = [super init];
    if (self != nil)
    {
        _locales = [[NSMutableDictionary alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [_identifier release];
    [_version release];
    [_defaultLocale release];
    [_locales release];
    [_installers release];
    [super dealloc];
}

- (NSError *)readInstallers:(BTYAMLMap *)root
{
    NSMutableArray *installers = [NSMutableArray array];
    for (BTYAMLMap *map in [root objectForKey:@"Installers"])
    {
        BTInstaller *installer = [[[BTInstaller alloc] init] autorelease];
        NSUInteger line = [map lineForKey:[[map keys] count] > 0 ? [[map keys] objectAtIndex:0] : @""];
        NSError *problem = [installer readMap:map root:root line:line];
        if (problem != nil)
        {
            return problem;
        }
        [installers addObject:installer];
    }
    if ([installers count] == 0)
    {
        return BTYAMLError(MAX((NSUInteger)1, [root lineForKey:@"Installers"]), @"There are no installers.");
    }
    _installers = [installers copy];
    return nil;
}

- (NSError *)readMap:(BTYAMLMap *)map
{
    NSString *type = [map objectForKey:@"ManifestType"];
    if (type == nil)
    {
        return BTYAMLError(1, @"This is not a winget manifest: it has no ManifestType.");
    }
    NSArray *parts = [[map objectForKey:@"ManifestVersion"] componentsSeparatedByString:@"."];
    if (![[parts objectAtIndex:0] isEqualToString:@"1"])
    {
        return BTYAMLError(MAX((NSUInteger)1, [map lineForKey:@"ManifestVersion"]),
                           @"This version of the manifest format is not known.");
    }
    BOOL isMerged = [type isEqualToString:@"merged"] || [type isEqualToString:@"singleton"];
    NSString *kind = isMerged ? @"merged" : ([type isEqualToString:@"installer"] ? @"installer file" : type);
    if (![[NSArray arrayWithObjects:@"merged", @"installer file", @"version", @"defaultLocale", @"locale", nil]
            containsObject:kind])
    {
        return BTYAMLError([map lineForKey:@"ManifestType"], @"This type of manifest is not known.");
    }
    NSError *problem = CheckMap(map, kind);
    if (problem != nil)
    {
        return problem;
    }

    NSString *identifier = [map objectForKey:@"PackageIdentifier"];
    NSString *version = [map objectForKey:@"PackageVersion"];
    if (identifier == nil || version == nil)
    {
        return BTYAMLError(1, @"The program's id or version is missing.");
    }
    if ((_identifier != nil && ![_identifier isEqualToString:identifier])
        || (_version != nil && ![_version isEqualToString:version]))
    {
        return BTYAMLError([map lineForKey:@"PackageIdentifier"], @"The files belong to different programs or versions.");
    }
    if (_identifier == nil)
    {
        _identifier = [identifier copy];
        _version = [version copy];
    }

    if (isMerged || [kind isEqualToString:@"installer file"])
    {
        if (_installers != nil)
        {
            return BTYAMLError([map lineForKey:@"ManifestType"], @"The installers are given twice.");
        }
        problem = [self readInstallers:map];
        if (problem != nil)
        {
            return problem;
        }
    }
    NSString *locale = [map objectForKey:@"PackageLocale"];
    if (isMerged || [kind isEqualToString:@"defaultLocale"])
    {
        if (locale == nil || _defaultLocale != nil)
        {
            return BTYAMLError(MAX((NSUInteger)1, [map lineForKey:@"PackageLocale"]),
                               @"The default language is missing or given twice.");
        }
        _defaultLocale = [locale copy];
    }
    if (locale != nil)
    {
        [_locales setObject:map forKey:[locale lowercaseString]];
    }
    for (BTYAMLMap *other in [map objectForKey:@"Localization"])
    {
        NSString *language = [other objectForKey:@"PackageLocale"];
        if (language == nil)
        {
            return BTYAMLError([map lineForKey:@"Localization"], @"A translation does not name its language.");
        }
        [_locales setObject:other forKey:[language lowercaseString]];
    }
    return nil;
}

+ (instancetype)manifestWithFiles:(NSDictionary *)dataByName error:(NSError **)error
{
    BTManifest *manifest = [[[self alloc] init] autorelease];
    NSError *problem = nil;
    for (NSString *name in [[dataByName allKeys] sortedArrayUsingSelector:@selector(compare:)])
    {
        BTYAMLMap *map = [BTYAMLReader mapWithData:[dataByName objectForKey:name] error:&problem];
        if (map != nil)
        {
            problem = [manifest readMap:map];
        }
        if (problem != nil)
        {
            if ([name length] > 0)
            {
                NSMutableDictionary *info = [NSMutableDictionary dictionaryWithDictionary:[problem userInfo]];
                [info setObject:[NSString stringWithFormat:@"%@: %@", name, [problem localizedDescription]]
                         forKey:NSLocalizedDescriptionKey];
                problem = [NSError errorWithDomain:[problem domain] code:[problem code] userInfo:info];
            }
            break;
        }
    }
    if (problem == nil && (manifest->_installers == nil || manifest->_defaultLocale == nil))
    {
        problem = ManifestError(@"The manifest is incomplete: its installers or its description are missing.");
    }
    if (problem != nil)
    {
        if (error != NULL)
        {
            *error = problem;
        }
        return nil;
    }
    return manifest;
}

+ (instancetype)manifestWithData:(NSData *)data error:(NSError **)error
{
    return [self manifestWithFiles:[NSDictionary dictionaryWithObject:data forKey:@""] error:error];
}

+ (instancetype)manifestWithFolder:(NSString *)path error:(NSError **)error
{
    NSMutableDictionary *files = [NSMutableDictionary dictionary];
    for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:path error:NULL])
    {
        if ([[name pathExtension] isEqualToString:@"yaml"])
        {
            NSData *data = [NSData dataWithContentsOfFile:[path stringByAppendingPathComponent:name]];
            if (data == nil)
            {
                if (error != NULL)
                {
                    *error = ManifestError([NSString stringWithFormat:@"The file %@ cannot be read.", name]);
                }
                return nil;
            }
            [files setObject:data forKey:name];
        }
    }
    return [self manifestWithFiles:files error:error];
}

#pragma mark Texts

static NSString *LanguageOf(NSString *locale)
{
    return [[[locale lowercaseString] componentsSeparatedByString:@"-"] objectAtIndex:0];
}

- (NSString *)textForKey:(NSString *)key language:(NSString *)language
{
    id text = nil;
    if ([language length] > 0)
    {
        text = [[_locales objectForKey:[language lowercaseString]] objectForKey:key];
        for (NSString *locale in [[_locales allKeys] sortedArrayUsingSelector:@selector(compare:)])
        {
            if (text == nil && [LanguageOf(locale) isEqualToString:LanguageOf(language)])
            {
                text = [[_locales objectForKey:locale] objectForKey:key];
            }
        }
    }
    if (text == nil)
    {
        text = [[_locales objectForKey:[_defaultLocale lowercaseString]] objectForKey:key];
    }
    return [text isKindOfClass:[NSString class]] ? text : nil;
}

- (NSString *)name
{
    return [self textForKey:@"PackageName" language:nil];
}

- (NSString *)publisher
{
    return [self textForKey:@"Publisher" language:nil];
}

- (NSString *)shortDescription
{
    return [self textForKey:@"ShortDescription" language:nil];
}

- (NSString *)license
{
    return [self textForKey:@"License" language:nil];
}

- (NSString *)homepage
{
    return [self textForKey:@"PackageUrl" language:nil];
}

#pragma mark Icon

- (NSString *)iconURLStringWithSHA256:(NSString **)sha256
{
    NSArray *themes = [NSArray arrayWithObjects:@"default", @"light", nil];
    BTYAMLMap *best = nil;
    NSUInteger bestTheme = NSNotFound;
    NSInteger bestSize = 0;
    for (BTYAMLMap *icon in [[_locales objectForKey:[_defaultLocale lowercaseString]] objectForKey:@"Icons"])
    {
        NSString *type = [icon objectForKey:@"IconFileType"];
        /* An icon that cannot be used is no reason to refuse the program. */
        if (![[[[NSURL URLWithString:[icon objectForKey:@"IconUrl"]] scheme] lowercaseString] isEqual:@"https"]
            || !IsHash([[icon objectForKey:@"IconSha256"] lowercaseString])
            || !([type isEqual:@"ico"] || [type isEqual:@"png"]))
        {
            continue;
        }
        NSString *name = [icon objectForKey:@"IconTheme"];
        NSUInteger theme = name != nil ? [themes indexOfObject:name] : 0;
        /* "256x256", or "custom" for a file that holds several sizes. */
        NSString *resolution = [icon objectForKey:@"IconResolution"];
        NSInteger size = [resolution isEqual:@"custom"] ? NSIntegerMax : [resolution integerValue];
        if (best == nil || theme < bestTheme || (theme == bestTheme && size > bestSize))
        {
            best = icon;
            bestTheme = theme;
            bestSize = size;
        }
    }
    if (best != nil && sha256 != NULL)
    {
        *sha256 = [[best objectForKey:@"IconSha256"] lowercaseString];
    }
    return [best objectForKey:@"IconUrl"];
}

#pragma mark Choosing

static NSUInteger LanguageRank(NSString *locale, NSString *language)
{
    if (locale == nil)
    {
        return 4;
    }
    if ([language length] > 0 && [locale caseInsensitiveCompare:language] == NSOrderedSame)
    {
        return 0;
    }
    if ([language length] > 0 && [LanguageOf(locale) isEqualToString:LanguageOf(language)])
    {
        return 1;
    }
    if ([locale caseInsensitiveCompare:@"en-US"] == NSOrderedSame)
    {
        return 2;
    }
    return [LanguageOf(locale) isEqualToString:@"en"] ? 3 : 5;
}

- (BTInstaller *)bestInstallerForLanguage:(NSString *)language
{
    return [self bestInstallerForLanguage:language preferring32Bit:NO];
}

- (BTInstaller *)bestInstallerForLanguage:(NSString *)language preferring32Bit:(BOOL)prefers32Bit
{
    NSArray *architectures = prefers32Bit ? [NSArray arrayWithObjects:@"x86", @"x64", @"neutral", nil]
        : [NSArray arrayWithObjects:@"x64", @"x86", @"neutral", nil];
    BTInstaller *best = nil;
    NSUInteger bestRank = NSUIntegerMax;
    for (BTInstaller *installer in _installers)
    {
        if (![installer isUsable] || [installer refusesArchitecture:@"x64"])
        {
            continue;
        }
        NSUInteger scope = [installer scope] == nil ? 1 : ([[installer scope] isEqualToString:@"machine"] ? 0 : 2);
        NSUInteger rank = [architectures indexOfObject:[installer architecture]] * 100 + scope * 10
            + LanguageRank([installer locale], language);
        if (rank < bestRank)
        {
            best = installer;
            bestRank = rank;
        }
    }
    return best;
}

#pragma mark Where manifests are

+ (NSString *)repositoryPathForIdentifier:(NSString *)identifier version:(NSString *)version
{
    NSMutableArray *parts = [NSMutableArray arrayWithArray:[identifier componentsSeparatedByString:@"."]];
    if ([parts count] < 2 || [version length] == 0 || [version isEqualToString:@"."] || [version isEqualToString:@".."])
    {
        return nil;
    }
    [parts addObject:version];
    for (NSString *part in parts)
    {
        if ([part length] == 0 || [part rangeOfString:@"/"].location != NSNotFound)
        {
            return nil;
        }
    }
    NSRange first = [identifier rangeOfComposedCharacterSequenceAtIndex:0];
    return [NSString stringWithFormat:@"manifests/%@/%@/",
                     [[identifier substringWithRange:first] lowercaseString],
                     [parts componentsJoinedByString:@"/"]];
}

static NSString *EscapedPath(NSString *path)
{
    return [path stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet characterSetWithCharactersInString:
        @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~/"]];
}

+ (NSURL *)repositoryURLForIdentifier:(NSString *)identifier version:(NSString *)version
                               suffix:(NSString *)suffix
{
    NSString *folder = [self repositoryPathForIdentifier:identifier version:version];
    if (folder == nil)
    {
        return nil;
    }
    NSString *path = [folder stringByAppendingFormat:@"%@%@.yaml", identifier, suffix];
    return [NSURL URLWithString:[kRepository stringByAppendingString:EscapedPath(path)]];
}

+ (NSURL *)historyURLForIdentifier:(NSString *)identifier version:(NSString *)version
{
    NSString *folder = [self repositoryPathForIdentifier:identifier version:version];
    return folder == nil ? nil : [NSURL URLWithString:[kHistory stringByAppendingString:EscapedPath(folder)]];
}

@end
