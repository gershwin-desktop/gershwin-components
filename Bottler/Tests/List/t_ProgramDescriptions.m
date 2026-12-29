/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ObjectTesting.h"
#import "BTNativePrograms.h"
#import "BTTestStore.h"

@interface Listener : NSObject <BTProgramDescriptionsDelegate>
{
    NSMutableArray *_got;
}
@property (nonatomic, readonly) NSMutableArray *got;
@end

@implementation Listener
@synthesize got = _got;
- (id)init
{
    self = [super init];
    _got = [[NSMutableArray alloc] init];
    return self;
}
- (void)dealloc
{
    [_got release];
    [super dealloc];
}
- (void)programDescriptions:(BTProgramDescriptions *)descriptions didGetEntry:(BTCatalogEntry *)entry
{
    (void)descriptions;
    [_got addObject:[NSThread isMainThread] ? [entry name] : @"wrong thread"];
}
@end

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [[NSProcessInfo processInfo] globallyUniqueString]];
    [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *path = [folder stringByAppendingPathComponent:@"Descriptions.plist"];
    BTCatalogEntry *a = Entry(@"A.A", @"A", nil, nil);
    BTCatalogEntry *b = Entry(@"B.B", @"B", nil, nil);
    BTCatalogEntry *c = Entry(@"C.C", @"C", nil, nil);
    BTCatalogEntry *d = Entry(@"D.D", @"D", nil, nil);

    START_SET("fetching")
        BTTestStore *store = [[[BTTestStore alloc] initWithDirectory:folder] autorelease];
        Listener *listener = [[[Listener alloc] init] autorelease];
        BTProgramDescriptions *descriptions = [[[BTProgramDescriptions alloc] initWithStore:store path:path
            language:@"en"] autorelease];
        [descriptions setDelegate:listener];
        PASS([descriptions descriptionForEntry:a] == nil, "nothing is known at first");

        [[store gate] lock];
        [descriptions wishForEntries:@[a, b, c]];
        PASS(WaitUntil(^BOOL { return [[store asked] count] == 1; }), "the first wish is begun");
        [descriptions wishForEntries:@[d, c]];
        [[store gate] unlock];
        PASS(WaitUntil(^BOOL { return [[listener got] count] == 3; }), "all that is still wished for arrives");
        PASS_EQUAL([[listener got] componentsJoinedByString:@""], @"ADC",
                   "newer wishes come first and older ones are forgotten");
        PASS_EQUAL([descriptions descriptionForEntry:d], @"What D does.", "a description is one line");
        PASS_EQUAL([descriptions licenseForEntry:d], @"Free", "the license comes with it");
        PASS([descriptions licenseForEntry:b] == nil, "and is not known without it");
        PASS([store mostAtOnce] == 1, "one is fetched at a time");

        [descriptions wishForEntries:@[a, d]];
        [store setFails:YES];
        [descriptions wishForEntries:@[a, b]];
        PASS(WaitUntil(^BOOL { return [[store asked] count] == 4; }), "what is known is not fetched again");
        PASS([descriptions descriptionForEntry:b] == nil, "a failure leaves no description");
        [store setFails:NO];
        PASS(WaitUntil(^BOOL { return [descriptions isAtRest]; }), "it comes to rest");
        [descriptions wishForEntries:@[b]];
        PASS([descriptions isAtRest] && [[store asked] count] == 4, "what failed is not tried again and again");
        [descriptions forgetFailures];
        [descriptions wishForEntries:@[b]];
        PASS(WaitUntil(^BOOL { return [descriptions descriptionForEntry:b] != nil; }), "but when asked to");
        PASS(WaitUntil(^BOOL { return [descriptions isAtRest]; }), "it comes to rest again");
        [descriptions setDelegate:nil];
    END_SET("fetching")

    START_SET("keeping")
        BTTestStore *store = [[[BTTestStore alloc] initWithDirectory:folder] autorelease];
        BTProgramDescriptions *descriptions = [[[BTProgramDescriptions alloc] initWithStore:store path:path
            language:@"en"] autorelease];
        PASS_EQUAL([descriptions descriptionForEntry:b], @"What B does.", "descriptions are there the next time");
        PASS_EQUAL([descriptions repositoriesForEntry:b], (@[@"maker/b"]), "and where the program comes from");
        PASS_EQUAL([descriptions licenseForEntry:b], @"Free", "and the license");

        PASS_EQUAL([[descriptions detailsForEntry:b] objectForKey:@"PackageVersion"], [b version], "and the version");
        PASS([[descriptions detailsForEntry:b] objectForKey:@"PrivacyUrl"] == nil, "but nothing that is not said");
        PASS_EQUAL([descriptions iconURLStringForEntry:b], @"https://example.org/icon.png",
                   "and the address of the icon");
        PASS_EQUAL([descriptions iconSHA256ForEntry:b], [b versionListSHA256], "with its checksum");

        BTCatalogEntry *newer = [[[BTCatalogEntry alloc] initWithIdentifier:@"B.B" name:@"B" version:@"2.0"
            moniker:nil tags:[NSArray array]
            sha256:[@"" stringByPaddingToLength:64 withString:@"f" startingAtIndex:0]] autorelease];
        PASS_EQUAL([descriptions descriptionForEntry:newer], @"What B does.", "a new version keeps the old one");
        [descriptions wishForEntries:@[newer]];
        PASS(WaitUntil(^BOOL { return [[store asked] count] == 1; }), "until the new one is fetched");
        PASS(WaitUntil(^BOOL { return [descriptions isAtRest]; }), "which ends");

        descriptions = [[[BTProgramDescriptions alloc] initWithStore:store path:path language:@"de"] autorelease];
        PASS([descriptions descriptionForEntry:b] == nil, "another language begins anew");
        [@{@"Language": @"en", @"Programs": @{@"A.A": @"damaged", @"B.B": @{@"Description": @[]}}}
            writeToFile:path atomically:YES];
        descriptions = [[[BTProgramDescriptions alloc] initWithStore:store path:path language:@"en"] autorelease];
        PASS([descriptions descriptionForEntry:a] == nil && [descriptions descriptionForEntry:b] == nil,
             "a damaged file counts for nothing");
        [@{@"Language": @"en", @"Programs": @{@"A.A": @{@"Description": @"Old.", @"License": @"Free",
                                                       @"Repositories": @[]}}}
            writeToFile:path atomically:YES];
        descriptions = [[[BTProgramDescriptions alloc] initWithStore:store path:path language:@"en"] autorelease];
        PASS([descriptions descriptionForEntry:a] == nil, "one kept without its icon is fetched again");
    END_SET("keeping")

    START_SET("native programs")
        NSString *feed = [folder stringByAppendingPathComponent:@"feed.json"];
        [@"{\"items\": [ 7, {\"name\": \"No_Links\", \"links\": null},"
          "{\"name\": \"Sound_Editor\", \"links\": [{\"type\": \"GitHub\", \"url\": \"Maker/B\"},"
          "{\"type\": \"Download\", \"url\": \"https://github.com/Maker/B/releases\"}]},"
          "{\"name\": \"B\", \"links\": [{\"type\": \"GitHub\", \"url\": \"someone/else\"}]}]}"
            writeToFile:feed atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        BTNativePrograms *natives = [[[BTNativePrograms alloc] initWithPath:feed] autorelease];
        PASS_EQUAL([natives nameForRepositories:(@[@"other/x", @"maker/b"])], @"Sound Editor",
                   "the same repository is the same program, whatever its name");
        PASS([natives nameForRepositories:@[@"maker/c"]] == nil, "another repository is none");
        PASS([natives nameForRepositories:nil] == nil, "nor is an unknown one");
        natives = [[[BTNativePrograms alloc] initWithPath:[folder stringByAppendingPathComponent:@"none"]] autorelease];
        PASS([natives nameForRepositories:@[@"maker/b"]] == nil, "without a list there are no native programs");
    END_SET("native programs")

    [fm removeItemAtPath:folder error:NULL];
    [pool release];
    return 0;
}
