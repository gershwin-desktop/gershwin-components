/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTCatalog.h"
#import "BTYAMLReader.h"
#import "BTZipFile.h"
#include <openssl/evp.h>
#include <sqlite3.h>
#include <zlib.h>

NSString * const BTCatalogErrorDomain = @"BTCatalogErrorDomain";

static NSString * const kCache = @"https://cdn.winget.microsoft.com/cache/";
static NSString * const kIndexName = @"Public/index.db";
static const uint64_t kMaxVersionList = 16 * 1024 * 1024;

static NSError *CatalogError(BTCatalogErrorCode code, NSString *text)
{
    return [NSError errorWithDomain:BTCatalogErrorDomain
                               code:code
                           userInfo:[NSDictionary dictionaryWithObject:text forKey:NSLocalizedDescriptionKey]];
}

static BOOL Fail(NSError **error, BTCatalogErrorCode code, NSString *text)
{
    if (error != NULL)
    {
        *error = CatalogError(code, text);
    }
    return NO;
}

static uint32_t Little16(const unsigned char *bytes)
{
    return bytes[0] | (uint32_t)bytes[1] << 8;
}

static uint32_t Little32(const unsigned char *bytes)
{
    return Little16(bytes) | Little16(bytes + 2) << 16;
}

static uint64_t Little64(const unsigned char *bytes)
{
    return Little32(bytes) | (uint64_t)Little32(bytes + 4) << 32;
}

static NSString *HexText(const unsigned char *bytes, NSUInteger length)
{
    NSMutableString *text = [NSMutableString stringWithCapacity:length * 2];
    for (NSUInteger i = 0; i < length; i++)
    {
        [text appendFormat:@"%02x", bytes[i]];
    }
    return text;
}

static BOOL HasChecksum(NSData *data, NSString *sha256)
{
    unsigned char digest[EVP_MAX_MD_SIZE];
    unsigned int length = 0;
    if (EVP_Digest([data bytes], [data length], digest, &length, EVP_sha256(), NULL) != 1)
    {
        return NO;
    }
    return [HexText(digest, length) isEqualToString:sha256];
}

static NSString *Escaped(NSString *path)
{
    return [path stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet characterSetWithCharactersInString:
        @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~/"]];
}

#pragma mark The list of versions

/*
 * The form Windows' compression library writes: a header with the size of
 * the text and of a block, then for each block its compressed size, the
 * letters CK and deflate data, which refers back to the blocks before it.
 */
static NSData *UnpackVersionList(NSData *data)
{
    static const unsigned char magic[] = { 0x0a, 0x51, 0xe5, 0xc0, 0x18, 0x00 };
    const unsigned char *bytes = [data bytes];
    NSUInteger length = [data length];
    if (length < 24 || memcmp(bytes, magic, sizeof(magic)) != 0 || Little64(bytes + 8) > kMaxVersionList)
    {
        return nil;
    }
    NSUInteger total = (NSUInteger)Little64(bytes + 8);
    NSMutableData *text = [NSMutableData dataWithLength:total];
    unsigned char *out = [text mutableBytes];
    NSUInteger at = 24;
    NSUInteger written = 0;
    while (at < length)
    {
        if (length - at < 6)
        {
            return nil;
        }
        uint32_t size = Little32(bytes + at);
        at += 4;
        if (size < 2 || size > length - at || bytes[at] != 'C' || bytes[at + 1] != 'K')
        {
            return nil;
        }
        z_stream stream;
        memset(&stream, 0, sizeof(stream));
        if (inflateInit2(&stream, -MAX_WBITS) != Z_OK)
        {
            return nil;
        }
        NSUInteger history = MIN(written, (NSUInteger)32768);
        int status = history == 0 ? Z_OK
            : inflateSetDictionary(&stream, out + written - history, (uInt)history);
        if (status == Z_OK)
        {
            stream.next_in = (Bytef *)(bytes + at + 2);
            stream.avail_in = size - 2;
            stream.next_out = out + written;
            stream.avail_out = (uInt)(total - written);
            status = inflate(&stream, Z_FINISH);
            written = total - stream.avail_out;
        }
        inflateEnd(&stream);
        if (status != Z_STREAM_END)
        {
            return nil;
        }
        at += size;
    }
    return written == total ? text : nil;
}

@implementation BTCatalogVersion

@synthesize version = _version;
@synthesize manifestURL = _manifestURL;
@synthesize manifestSHA256 = _manifestSHA256;

- (id)initWithVersion:(NSString *)version URL:(NSURL *)address sha256:(NSString *)sha256
{
    self = [super init];
    if (self != nil)
    {
        _version = [version copy];
        _manifestURL = [address retain];
        _manifestSHA256 = [sha256 copy];
    }
    return self;
}

- (void)dealloc
{
    [_version release];
    [_manifestURL release];
    [_manifestSHA256 release];
    [super dealloc];
}

- (BOOL)checkManifest:(NSData *)data error:(NSError **)error
{
    return HasChecksum(data, _manifestSHA256)
        || Fail(error, BTCatalogErrorChecksum, @"The manifest does not have the expected checksum.");
}

@end

@implementation BTCatalogEntry

@synthesize versionListSHA256 = _versionListSHA256;
@synthesize identifier = _identifier;
@synthesize name = _name;
@synthesize version = _version;
@synthesize moniker = _moniker;
@synthesize tags = _tags;

- (id)initWithIdentifier:(NSString *)identifier name:(NSString *)name version:(NSString *)version
                 moniker:(NSString *)moniker tags:(NSArray *)tags sha256:(NSString *)sha256
{
    self = [super init];
    if (self != nil)
    {
        _identifier = [identifier copy];
        _name = [name copy];
        _version = [version copy];
        _moniker = [moniker copy];
        _tags = [tags copy];
        _versionListSHA256 = [sha256 copy];
    }
    return self;
}

- (void)dealloc
{
    [_identifier release];
    [_name release];
    [_version release];
    [_moniker release];
    [_tags release];
    [_versionListSHA256 release];
    [super dealloc];
}

- (BOOL)isComponent
{
    /* Whole tags only: "webdriver" or "library" stand on ordinary programs. */
    NSSet *components = [NSSet setWithObjects:@"driver", @"drivers", @"device-driver", @"device-drivers",
        @"devicedrivers", @"display-driver", @"minidriver", @"driver-installer", @"driver-updater", @"driverupdater",
        @"runtime", @"runtime-framework", @"windows-app-runtime", @"winappruntime", @"redistributable", @"vcredist",
        @"visual-c++", nil];
    return [components intersectsSet:[NSSet setWithArray:_tags]];
}

- (NSURL *)versionListURL
{
    return [NSURL URLWithString:[NSString stringWithFormat:@"%@packages/%@/%@/versionData.mszyml", kCache,
        Escaped(_identifier), [_versionListSHA256 substringToIndex:8]]];
}

- (NSArray *)versionsWithData:(NSData *)data error:(NSError **)error
{
    if (!HasChecksum(data, _versionListSHA256))
    {
        Fail(error, BTCatalogErrorChecksum, @"The list of versions does not have the expected checksum.");
        return nil;
    }
    NSData *text = UnpackVersionList(data);
    if (text == nil)
    {
        Fail(error, BTCatalogErrorFormat, @"The list of versions cannot be unpacked.");
        return nil;
    }
    BTYAMLMap *map = [BTYAMLReader mapWithData:text error:error];
    if (map == nil)
    {
        return nil;
    }
    NSMutableArray *versions = [NSMutableArray array];
    id list = [map objectForKey:@"vD"];
    BOOL known = [[map objectForKey:@"sV"] isEqual:@"1.0"] && [list isKindOfClass:[NSArray class]] && [list count] > 0;
    for (id item in known ? list : nil)
    {
        NSString *values[3] = { nil, nil, nil };
        NSString *keys[3] = { @"v", @"rP", @"s256H" };
        for (int i = 0; i < 3 && [item isKindOfClass:[BTYAMLMap class]]; i++)
        {
            id value = [item objectForKey:keys[i]];
            values[i] = [value isKindOfClass:[NSString class]] ? value : nil;
        }
        if (values[0] == nil || values[1] == nil || [values[2] length] != 64)
        {
            known = NO;
            break;
        }
        BTCatalogVersion *version = [[[BTCatalogVersion alloc]
            initWithVersion:values[0]
                        URL:[NSURL URLWithString:[kCache stringByAppendingString:Escaped(values[1])]]
                     sha256:[values[2] lowercaseString]] autorelease];
        [versions addObject:version];
    }
    if (!known)
    {
        Fail(error, BTCatalogErrorFormat, @"The list of versions has an unknown form.");
        return nil;
    }
    return versions;
}

@end

#pragma mark The catalog

@implementation BTCatalog

@synthesize entries = _entries;
@synthesize programs = _programs;

- (void)dealloc
{
    [_entries release];
    [_programs release];
    [_byIdentifier release];
    [super dealloc];
}

+ (BOOL)extractIndexFromPackage:(NSString *)package toPath:(NSString *)path error:(NSError **)error
{
    NSError *problem = nil;
    if ([[BTZipFile zipFileWithPath:package error:&problem] extractName:kIndexName toPath:path error:&problem])
    {
        return YES;
    }
    if ([problem code] == BTZipFileErrorCannotRead)
    {
        return Fail(error, BTCatalogErrorCannotRead, @"The downloaded list of programs cannot be opened.");
    }
    return Fail(error, BTCatalogErrorFormat, @"The downloaded list of programs is damaged or cannot be saved.");
}

static NSString *TextColumn(sqlite3_stmt *statement, int column)
{
    const unsigned char *text = sqlite3_column_text(statement, column);
    return text != NULL ? [NSString stringWithUTF8String:(const char *)text] : nil;
}

/* Calls block for each row; NO on any error. */
static BOOL EachRow(sqlite3 *database, const char *query, BOOL (^block)(sqlite3_stmt *statement))
{
    sqlite3_stmt *statement = NULL;
    if (sqlite3_prepare_v2(database, query, -1, &statement, NULL) != SQLITE_OK)
    {
        return NO;
    }
    BOOL ok = YES;
    int status = SQLITE_ROW;
    while (ok && (status = sqlite3_step(statement)) == SQLITE_ROW)
    {
        ok = block(statement);
    }
    sqlite3_finalize(statement);
    return ok && status == SQLITE_DONE;
}

- (NSError *)readDatabase:(sqlite3 *)database
{
    __block BOOL known = NO;
    BOOL ok = EachRow(database, "SELECT value FROM metadata WHERE name = 'majorVersion'", ^BOOL(sqlite3_stmt *row) {
        known = [TextColumn(row, 0) isEqualToString:@"2"];
        return YES;
    });
    if (!ok || !known)
    {
        return CatalogError(BTCatalogErrorFormat, NSLocalizedString(@"The list of programs has an unknown form.", @"Error"));
    }

    NSMutableDictionary *tags = [NSMutableDictionary dictionary];
    ok = EachRow(database, "SELECT m.package, t.tag FROM tags2_map m JOIN tags2 t ON t.rowid = m.tag",
                 ^BOOL(sqlite3_stmt *row) {
        NSNumber *package = [NSNumber numberWithLongLong:sqlite3_column_int64(row, 0)];
        NSString *tag = [TextColumn(row, 1) lowercaseString];
        NSMutableArray *list = [tags objectForKey:package];
        if (list == nil)
        {
            list = [NSMutableArray array];
            [tags setObject:list forKey:package];
        }
        if (tag != nil)
        {
            [list addObject:tag];
        }
        return tag != nil;
    });

    NSMutableArray *entries = [NSMutableArray array];
    NSMutableDictionary *byIdentifier = [NSMutableDictionary dictionary];
    ok = ok && EachRow(database, "SELECT rowid, id, name, latest_version, moniker, hash FROM packages",
                       ^BOOL(sqlite3_stmt *row) {
        NSNumber *package = [NSNumber numberWithLongLong:sqlite3_column_int64(row, 0)];
        NSString *identifier = TextColumn(row, 1);
        NSString *name = TextColumn(row, 2);
        NSString *version = TextColumn(row, 3);
        const unsigned char *hash = sqlite3_column_blob(row, 5);
        if ([identifier length] == 0 || name == nil || version == nil || hash == NULL
            || sqlite3_column_bytes(row, 5) != 32)
        {
            return NO;
        }
        NSArray *sorted = [[tags objectForKey:package] sortedArrayUsingSelector:@selector(compare:)];
        BTCatalogEntry *entry = [[BTCatalogEntry alloc]
            initWithIdentifier:identifier
                          name:name
                       version:version
                       moniker:TextColumn(row, 4)
                          tags:sorted != nil ? sorted : [NSArray array]
                        sha256:HexText(hash, 32)];
        [entries addObject:entry];
        [byIdentifier setObject:entry forKey:[identifier lowercaseString]];
        [entry release];
        return YES;
    });
    if (!ok)
    {
        return CatalogError(BTCatalogErrorFormat, NSLocalizedString(@"The list of programs is damaged.", @"Error"));
    }
    [entries sortUsingDescriptors:[NSArray arrayWithObjects:
        [NSSortDescriptor sortDescriptorWithKey:@"name" ascending:YES selector:@selector(caseInsensitiveCompare:)],
        [NSSortDescriptor sortDescriptorWithKey:@"identifier" ascending:YES], nil]];
    NSMutableArray *programs = [NSMutableArray array];
    for (BTCatalogEntry *entry in entries)
    {
        if (![entry isComponent])
        {
            [programs addObject:entry];
        }
    }
    _entries = [entries copy];
    _programs = [programs copy];
    _byIdentifier = [byIdentifier copy];
    return nil;
}

+ (instancetype)catalogWithIndexPath:(NSString *)path error:(NSError **)error
{
    BTCatalog *catalog = [[[self alloc] init] autorelease];
    sqlite3 *database = NULL;
    NSError *problem = nil;
    if (sqlite3_open_v2([path fileSystemRepresentation], &database, SQLITE_OPEN_READONLY, NULL) != SQLITE_OK)
    {
        problem = CatalogError(BTCatalogErrorCannotRead,
                               NSLocalizedString(@"The list of programs cannot be opened.", @"Error"));
    }
    else
    {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        problem = [[catalog readDatabase:database] retain];
        [pool release];
        [problem autorelease];
    }
    sqlite3_close(database);
    if (problem != nil)
    {
        if (error != NULL)
        {
            *error = problem;
        }
        return nil;
    }
    return catalog;
}

- (BTCatalogEntry *)entryWithIdentifier:(NSString *)identifier
{
    return [_byIdentifier objectForKey:[identifier lowercaseString]];
}

@end
