/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "ObjectTesting.h"
#import "BTCatalog.h"
#include <openssl/evp.h>
#include <sqlite3.h>
#include <unistd.h>
#include <zlib.h>

static void Put(NSMutableData *data, uint64_t value, int bytes)
{
    for (int i = 0; i < bytes; i++)
    {
        unsigned char byte = (unsigned char)(value >> (8 * i));
        [data appendBytes:&byte length:1];
    }
}

/* Deflate data without a wrapper, with earlier text it may refer to. */
static NSData *Deflated(NSData *data, const void *history, NSUInteger historyLength)
{
    z_stream stream;
    memset(&stream, 0, sizeof(stream));
    deflateInit2(&stream, 9, Z_DEFLATED, -MAX_WBITS, 9, Z_DEFAULT_STRATEGY);
    if (historyLength > 0)
    {
        deflateSetDictionary(&stream, history, (uInt)historyLength);
    }
    NSMutableData *out = [NSMutableData dataWithLength:deflateBound(&stream, [data length])];
    stream.next_in = (Bytef *)[data bytes];
    stream.avail_in = (uInt)[data length];
    stream.next_out = [out mutableBytes];
    stream.avail_out = (uInt)[out length];
    deflate(&stream, Z_FINISH);
    [out setLength:stream.total_out];
    deflateEnd(&stream);
    return out;
}

static NSString *Sha256(NSData *data)
{
    unsigned char digest[EVP_MAX_MD_SIZE];
    unsigned int length = 0;
    EVP_Digest([data bytes], [data length], digest, &length, EVP_sha256(), NULL);
    NSMutableString *text = [NSMutableString string];
    for (unsigned int i = 0; i < length; i++)
    {
        [text appendFormat:@"%02x", digest[i]];
    }
    return text;
}

/* A version list as the server packs it, in blocks of 32 KB. */
static NSData *PackedList(NSString *text)
{
    NSData *plain = [text dataUsingEncoding:NSUTF8StringEncoding];
    const unsigned char *bytes = [plain bytes];
    NSUInteger block = 32768;
    NSMutableData *data = [NSMutableData data];
    Put(data, 0xc0e5510a, 4);
    Put(data, 24, 4);
    Put(data, [plain length], 8);
    Put(data, MIN(block, [plain length]), 8);
    for (NSUInteger at = 0; at < [plain length]; at += block)
    {
        NSUInteger size = MIN(block, [plain length] - at);
        NSData *part = Deflated([plain subdataWithRange:NSMakeRange(at, size)], bytes + at - MIN(at, block),
                                MIN(at, block));
        Put(data, [part length] + 2, 4);
        [data appendBytes:"CK" length:2];
        [data appendData:part];
    }
    return data;
}

/* A zip with a decoy and the database, stored or deflated, small or 64-bit. */
static NSMutableData *Zip(NSData *content, BOOL deflated, BOOL wide)
{
    NSMutableData *zip = [NSMutableData data];
    NSMutableData *directory = [NSMutableData data];
    const char *names[2] = { "Assets/index.db", "Public/index.db" };
    for (int i = 0; i < 2; i++)
    {
        NSData *plain = i == 0 ? [NSData dataWithBytes:"decoy" length:5] : content;
        NSData *packed = deflated ? Deflated(plain, NULL, 0) : plain;
        uint64_t start = [zip length];
        uint64_t crc = crc32(crc32(0, NULL, 0), [plain bytes], (uInt)[plain length]);
        Put(zip, 0x04034b50, 4);
        Put(zip, 45, 2);
        Put(zip, 0, 2);
        Put(zip, deflated ? 8 : 0, 2);
        Put(zip, 0, 4);
        Put(zip, crc, 4);
        Put(zip, [packed length], 4);
        Put(zip, [plain length], 4);
        Put(zip, strlen(names[i]), 2);
        Put(zip, 4, 2);
        [zip appendBytes:names[i] length:strlen(names[i])];
        Put(zip, 0x0000cafe, 4);
        [zip appendData:packed];

        Put(directory, 0x02014b50, 4);
        Put(directory, 45, 2);
        Put(directory, 45, 2);
        Put(directory, 0, 2);
        Put(directory, deflated ? 8 : 0, 2);
        Put(directory, 0, 4);
        Put(directory, crc, 4);
        Put(directory, wide ? 0xffffffff : [packed length], 4);
        Put(directory, wide ? 0xffffffff : [plain length], 4);
        Put(directory, strlen(names[i]), 2);
        Put(directory, wide ? 28 : 0, 2);
        Put(directory, 0, 2);
        Put(directory, 0, 8);
        Put(directory, wide ? 0xffffffff : start, 4);
        [directory appendBytes:names[i] length:strlen(names[i])];
        if (wide)
        {
            Put(directory, 1, 2);
            Put(directory, 24, 2);
            Put(directory, [plain length], 8);
            Put(directory, [packed length], 8);
            Put(directory, start, 8);
        }
    }
    uint64_t offset = [zip length];
    [zip appendData:directory];
    if (wide)
    {
        uint64_t record = [zip length];
        Put(zip, 0x06064b50, 4);
        Put(zip, 44, 8);
        Put(zip, 45, 2);
        Put(zip, 45, 2);
        Put(zip, 0, 8);
        Put(zip, 2, 8);
        Put(zip, 2, 8);
        Put(zip, [directory length], 8);
        Put(zip, offset, 8);
        Put(zip, 0x07064b50, 4);
        Put(zip, 0, 4);
        Put(zip, record, 8);
        Put(zip, 1, 4);
    }
    Put(zip, 0x06054b50, 4);
    Put(zip, 0, 4);
    Put(zip, wide ? 0xffff : 2, 2);
    Put(zip, wide ? 0xffff : 2, 2);
    Put(zip, wide ? 0xffffffff : [directory length], 4);
    Put(zip, wide ? 0xffffffff : offset, 4);
    Put(zip, 0, 2);
    return zip;
}

static BOOL MakeIndex(NSString *path, NSString *sql)
{
    unlink([path fileSystemRepresentation]);
    sqlite3 *database = NULL;
    BOOL ok = sqlite3_open([path fileSystemRepresentation], &database) == SQLITE_OK
        && sqlite3_exec(database, [sql UTF8String], NULL, NULL, NULL) == SQLITE_OK;
    sqlite3_close(database);
    return ok;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSFileManager *manager = [NSFileManager defaultManager];
    char pattern[] = "/tmp/t_BTCatalog.XXXXXX";
    NSString *folder = [NSString stringWithUTF8String:mkdtemp(pattern)];
    NSString *index = [folder stringByAppendingPathComponent:@"made.db"];
    NSString *package = [folder stringByAppendingPathComponent:@"source2.msix"];
    NSString *unpacked = [folder stringByAppendingPathComponent:@"index.db"];
    NSError *error = nil;

    NSData *manifest = [@"PackageIdentifier: Some.Editor\n" dataUsingEncoding:NSUTF8StringEncoding];
    NSString *path = @"manifests/s/Some/Editor/2.0/abcd";
    NSString *listText = [NSString stringWithFormat:
        @"sV: 1.0\nvD:\n- v: 2.0\n  aMiV: 2.0\n  aMaV: 2.0\n  rP: %@\n  s256H: %@\n"
        @"- v: \"1.10\"\n  rP: manifests/s/Some/Editor/1.10/ef+1\n  s256H: %@\n", path, Sha256(manifest), Sha256(manifest)];
    NSData *list = PackedList(listText);
    NSString *schema =
        @"CREATE TABLE metadata(name TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL) WITHOUT ROWID;"
        @"CREATE TABLE packages(rowid INTEGER PRIMARY KEY, id TEXT NOT NULL, name TEXT NOT NULL, moniker TEXT,"
        @" latest_version TEXT NOT NULL, arp_min_version TEXT, arp_max_version TEXT, hash BLOB);"
        @"CREATE TABLE tags2(rowid INTEGER PRIMARY KEY, tag TEXT NOT NULL);"
        @"CREATE TABLE tags2_map(tag INT64 NOT NULL, package INT64 NOT NULL, PRIMARY KEY(tag, package)) WITHOUT ROWID;";
    NSString *rows = [NSString stringWithFormat:
        @"INSERT INTO metadata VALUES('majorVersion','2'),('minorVersion','1');"
        @"INSERT INTO packages VALUES(7,'Some.Editor+','some Editor','edit','2.0',NULL,NULL,X'%1$@'),"
        @"(9,'Maker.Runtime.8','A Runtime',NULL,'8.0.1',NULL,NULL,X'%1$@'),"
        @"(12,'Maker.Mouse','Mouse',NULL,'1',NULL,NULL,X'%1$@'),"
        @"(20,'Zed.Browser','Browser',NULL,'10',NULL,NULL,X'%1$@');"
        @"INSERT INTO tags2 VALUES(1,'text'),(2,'Runtime'),(3,'driver'),(4,'webdriver');"
        @"INSERT INTO tags2_map VALUES(1,7),(4,7),(2,9),(3,12);", Sha256(list)];

    START_SET("Getting the database out of the package")
        PASS(MakeIndex(index, [schema stringByAppendingString:rows]), "a small index is made");
        NSData *content = [NSData dataWithContentsOfFile:index];
        for (int form = 0; form < 4; form++)
        {
            [Zip(content, (form & 1) != 0, (form & 2) != 0) writeToFile:package atomically:NO];
            [manager removeFileAtPath:unpacked handler:nil];
            BOOL ok = [BTCatalog extractIndexFromPackage:package toPath:unpacked error:&error];
            PASS(ok && [[NSData dataWithContentsOfFile:unpacked] isEqual:content], "%s, %s",
                 (form & 1) != 0 ? "deflated" : "stored", (form & 2) != 0 ? "64-bit form" : "plain form");
        }

        NSMutableData *damaged = Zip(content, YES, NO);
        ((unsigned char *)[damaged mutableBytes])[400] ^= 0x55;
        [damaged writeToFile:package atomically:NO];
        PASS(![BTCatalog extractIndexFromPackage:package toPath:unpacked error:&error]
             && [error code] == BTCatalogErrorFormat, "damaged data is an error");
        PASS([[NSData dataWithContentsOfFile:unpacked] isEqual:content], "and the old database stays");
        PASS([[manager directoryContentsAtPath:folder] count] == 3, "without a half file beside it");

        NSData *whole = Zip([content subdataWithRange:NSMakeRange(0, 600)], YES, YES);
        BOOL refused = YES;
        for (NSUInteger length = 0; length < [whole length]; length++)
        {
            NSAutoreleasePool *inner = [NSAutoreleasePool new];
            [[whole subdataWithRange:NSMakeRange(0, length)] writeToFile:package atomically:NO];
            refused = refused && ![BTCatalog extractIndexFromPackage:package toPath:unpacked error:NULL];
            [inner release];
        }
        PASS(refused, "a download that stopped at any byte is refused");
        srandom(1);
        for (int i = 0; i < 3000; i++)
        {
            NSAutoreleasePool *inner = [NSAutoreleasePool new];
            NSMutableData *noisy = [[whole mutableCopy] autorelease];
            for (int n = 0; n < 4; n++)
            {
                ((unsigned char *)[noisy mutableBytes])[random() % [noisy length]] = (unsigned char)random();
            }
            [noisy writeToFile:package atomically:NO];
            [BTCatalog extractIndexFromPackage:package
                                        toPath:[folder stringByAppendingPathComponent:@"noise"] error:NULL];
            [inner release];
        }
        PASS(YES, "changed bytes do no harm");
        PASS(![BTCatalog extractIndexFromPackage:[folder stringByAppendingPathComponent:@"none"] toPath:unpacked
                                           error:&error] && [error code] == BTCatalogErrorCannotRead, "a missing file");
    END_SET("Getting the database out of the package")

    START_SET("The programs")
        BTCatalog *catalog = [BTCatalog catalogWithIndexPath:index error:&error];
        PASS(catalog != nil, "the index is read");
        PASS_EQUAL([[catalog entries] valueForKey:@"name"],
                   ([NSArray arrayWithObjects:@"A Runtime", @"Browser", @"Mouse", @"some Editor", nil]),
                   "all programs by name, whatever the case");
        PASS_EQUAL([[catalog programs] valueForKey:@"name"],
                   ([NSArray arrayWithObjects:@"Browser", @"some Editor", nil]),
                   "drivers and runtimes are left out, a tag that only contains the word is not");
        BTCatalogEntry *entry = [catalog entryWithIdentifier:@"SOME.editor+"];
        PASS_EQUAL([entry identifier], @"Some.Editor+", "found whatever the case");
        PASS_EQUAL([entry version], @"2.0", "newest version");
        PASS_EQUAL([entry moniker], @"edit", "short name");
        PASS_EQUAL([entry tags], ([NSArray arrayWithObjects:@"text", @"webdriver", nil]), "tags");
        PASS([[catalog entryWithIdentifier:@"Maker.Runtime.8"] isComponent], "components can be looked up");
        PASS([[[catalog entryWithIdentifier:@"Zed.Browser"] tags] count] == 0, "a program without tags");
        PASS([catalog entryWithIdentifier:@"No.Such"] == nil, "an unknown id");
    END_SET("The programs")

    START_SET("From a program to its manifest")
        BTCatalogEntry *entry = [[BTCatalog catalogWithIndexPath:index error:NULL] entryWithIdentifier:@"Some.Editor+"];
        NSString *expected = [NSString stringWithFormat:
            @"https://cdn.winget.microsoft.com/cache/packages/Some.Editor%%2B/%@/versionData.mszyml",
            [Sha256(list) substringToIndex:8]];
        PASS_EQUAL([[entry versionListURL] absoluteString], expected, "address of the list of versions");
        NSArray *versions = [entry versionsWithData:list error:&error];
        PASS_EQUAL([versions valueForKey:@"version"], ([NSArray arrayWithObjects:@"2.0", @"1.10", nil]),
                   "versions as text, newest first");
        BTCatalogVersion *newest = [versions objectAtIndex:0];
        PASS_EQUAL([[newest manifestURL] absoluteString],
                   [@"https://cdn.winget.microsoft.com/cache/" stringByAppendingString:path], "address of the manifest");
        PASS([[[[versions objectAtIndex:1] manifestURL] absoluteString] hasSuffix:@"/1.10/ef%2B1"], "escaped");
        PASS([newest checkManifest:manifest error:&error], "the manifest has its checksum");
        PASS(![newest checkManifest:list error:&error] && [error code] == BTCatalogErrorChecksum, "another has not");
        NSMutableData *changed = [[list mutableCopy] autorelease];
        ((unsigned char *)[changed mutableBytes])[40] ^= 1;
        PASS([entry versionsWithData:changed error:&error] == nil && [error code] == BTCatalogErrorChecksum,
             "a changed list is refused");
    END_SET("From a program to its manifest")

    START_SET("Lists of versions in other forms")
        NSMutableString *text = [NSMutableString stringWithString:@"sV: 1.0\nvD:\n"];
        for (int i = 2000; i > 0; i--)
        {
            [text appendFormat:@"- v: 1.%d\n  rP: manifests/a/%d\n  s256H: %@\n", i, i, Sha256(manifest)];
        }
        NSData *large = PackedList(text);
        NSData *broken = [large subdataWithRange:NSMakeRange(0, [large length] - 10)];
        NSData *other = PackedList(@"sV: 2.0\nvD:\n- v: 1\n");
        NSData *lists[3] = { large, broken, other };
        NSArray *results[3] = { nil, nil, nil };
        for (int i = 0; i < 3; i++)
        {
            NSString *sql = [rows stringByReplacingOccurrencesOfString:Sha256(list) withString:Sha256(lists[i])];
            MakeIndex(index, [schema stringByAppendingString:sql]);
            results[i] = [[[BTCatalog catalogWithIndexPath:index error:NULL] entryWithIdentifier:@"Zed.Browser"]
                versionsWithData:lists[i] error:&error];
        }
        BTCatalogVersion *oldest = [results[0] lastObject];
        PASS([text length] > 5 * 32768 && [results[0] count] == 2000 && [[oldest version] isEqualToString:@"1.1"], "a long list in several blocks");
        PASS(results[1] == nil, "one that ends early");
        PASS(results[2] == nil && [error code] == BTCatalogErrorFormat, "a newer form");
    END_SET("Lists of versions in other forms")

    START_SET("Databases that are refused")
        NSString *newer = [rows stringByReplacingOccurrencesOfString:@"'majorVersion','2'"
                                                          withString:@"'majorVersion','3'"];
        MakeIndex(index, [schema stringByAppendingString:newer]);
        PASS([BTCatalog catalogWithIndexPath:index error:&error] == nil && [error code] == BTCatalogErrorFormat,
             "a newer format");
        MakeIndex(index, [schema stringByAppendingString:
            [rows stringByReplacingOccurrencesOfString:Sha256(list) withString:@"00"]]);
        PASS([BTCatalog catalogWithIndexPath:index error:&error] == nil, "a checksum of the wrong length");
        [@"no database at all, only text" writeToFile:index atomically:NO];
        PASS([BTCatalog catalogWithIndexPath:index error:&error] == nil && error != nil, "another kind of file");
        PASS([BTCatalog catalogWithIndexPath:[folder stringByAppendingPathComponent:@"none"] error:&error] == nil
             && [error code] == BTCatalogErrorCannotRead, "a missing file");
    END_SET("Databases that are refused")

    [manager removeFileAtPath:folder handler:nil];
    [pool release];
    return 0;
}
