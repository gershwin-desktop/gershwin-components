/* t_Layered.m - applications in layers: the shared Windows is made once, an
   application keeps only what its installer added, and what the person
   changes stays outside of both; with a script in the place of the loader and
   a web server on the loopback address.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "BTTestFolder.h"
#import "BTTestIcons.h"
#import "BTTestShortcut.h"
#import "Testing.h"
#import "BTBundleKeys.h"
#import "BTInstallation.h"
#import "BTLayeredPrefix.h"
#import "BTAdministrator.h"
#import "BTLayeredStore.h"
#import "TestHTTPServer.h"

/* Writes where the real one would: into the first layer of the last folder. */
static NSString * const script =
    @"#!/bin/sh\n"
    @"case $1 in */tree/opt/wine/bin/wineserver) exit 0 ;; */tree/opt/wine/bin/wine) shift ;; *) exit 8 ;; esac\n"
    @"layer=$(awk '/^folder/ { getline; first = substr($0, 7) } END { print first }' \"$LAYERED_FOLDERS\")\n"
    @"cd \"$layer\" || exit 9\n"
    @"echo \"$USER $LAYERED_FOLDERS_OUTSIDE_USER $@\" >> \"$TEST_ROOT/calls\"\n"
    @"if [ \"$2\" = -i ]; then\n"
    @"    mkdir -p drive_c/windows \"drive_c/users/User/Documents\"\n"
    @"    printf 'WINE REGISTRY Version 2\\n\\n[Software\\\\\\\\Base] 1\\n\"A\"=\"1\"\\n' > system.reg\n"
    @"    cp system.reg user.reg; cp system.reg userdef.reg\n"
    @"fi\n"
    @"[ \"$1\" = wineboot ] && exit 0\n"
    @"mkdir -p \"drive_c/Program Files\" drive_c/users/User/Documents\n"
    @"cp -R \"$TEST_ROOT/brings/.\" \"drive_c/Program Files/\"\n"
    @"menu='drive_c/ProgramData/Microsoft/Windows/Start Menu/Programs'; mkdir -p \"$menu\"\n"
    @"cp \"$TEST_ROOT/menu/Pad.lnk\" \"$menu/\"\n"
    @"echo sample > drive_c/users/User/Documents/sample.txt\n"
    @": > drive_c/users/User/Documents/.wh.gone\n"
    @"printf '\\n[Software\\\\\\\\Microsoft\\\\\\\\Windows\\\\\\\\CurrentVersion\\\\\\\\Uninstall\\\\\\\\Pad] 1\\n\"DisplayName\"=\"Pad\"\\n' >> system.reg\n"
    @"exit 0\n";

static NSString *root;

static BOOL contains(NSString *path, NSString *text)
{
    return [readFile(path) rangeOfString:text].length > 0;
}

static void run(NSString *folder, NSArray *arguments)
{
    NSTask *task = [[[NSTask alloc] init] autorelease];
    [task setLaunchPath:@"/usr/bin/env"];
    [task setCurrentDirectoryPath:folder];
    [task setArguments:arguments];
    [task launch];
    [task waitUntilExit];
}

static NSDictionary *partFor(NSString *archive, NSString *address, NSDictionary *more)
{
    NSMutableDictionary *part = [NSMutableDictionary dictionaryWithDictionary:more];
    [part addEntriesFromDictionary:@{ @"URL": [address stringByAppendingFormat:@"/%@", [archive lastPathComponent]],
        @"SHA256": [BTDownload sha256OfFile:archive],
        @"Size": @([[NSData dataWithContentsOfFile:archive] length]) }];
    return part;
}

/* An ar archive with members of odd and even length, as Debian makes them. */
static NSString *makePackage(NSString *name, NSString *archive)
{
    NSMutableData *data = [NSMutableData dataWithBytes:"!<arch>\n" length:8];
    NSDictionary *members = @{ @"1": @[@"debian-binary", [NSData dataWithBytes:"2.0\n1" length:5]],
                               @"2": @[@"data.tar.xz", [NSData dataWithContentsOfFile:archive]] };
    for (NSString *key in @[@"1", @"2"]) {
        NSData *content = [[members objectForKey:key] objectAtIndex:1];
        char header[61];
        snprintf(header, sizeof header, "%-16s%-12d%-6d%-6d%-8s%-10lu`\n",
                 [[[members objectForKey:key] objectAtIndex:0] UTF8String], 0, 0, 0, "100644", (unsigned long)[content length]);
        [data appendBytes:header length:60];
        [data appendData:content];
        if ([content length] % 2 != 0) {
            [data appendBytes:"\n" length:1];
        }
    }
    NSString *path = [root stringByAppendingPathComponent:name];
    [data writeToFile:path atomically:YES];
    return path;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *error = nil;
    root = newTestFolder();
    setenv("DISPLAY", ":999", 0);
    NSString *directory = [root stringByAppendingPathComponent:@"Support"];
    NSString *shared = [root stringByAppendingPathComponent:@"Shared"];
    NSString *support = [directory stringByAppendingPathComponent:@"Layers/1-7"];
    NSString *tree = [support stringByAppendingPathComponent:@"tree"];
    NSString *bottler = [root stringByAppendingPathComponent:@"Resources"];
    putFile(bottler, @"loader", [script stringByReplacingOccurrencesOfString:@"$TEST_ROOT" withString:root]);
    putFile(bottler, @"Libraries.sites", @"table");
    [@{ @"Version": @"7", @"Packages": @[], @"Settings": @{ @"etc/some.conf": @"one\ntwo\n", @"etc/empty": @"" } }
        writeToFile:[bottler stringByAppendingPathComponent:@"Libraries.plist"] atomically:YES];

    putWine([root stringByAppendingPathComponent:@"wine-1.0-amd64"]);
    run(root, @[@"tar", @"-cJf", @"wine.tar.xz", @"wine-1.0-amd64"]);
    NSString *package = [root stringByAppendingPathComponent:@"package"];
    putFile(package, @"usr/lib/x/libone.so.1.2", @"one");
    putFile(package, @"usr/share/doc/one", @"not needed");
    symlink("/etc", [[package stringByAppendingPathComponent:@"usr/lib/out"] fileSystemRepresentation]);
    run(package, @[@"tar", @"-cJf", @"../one.tar.xz", @"."]);
    NSString *deb = makePackage(@"one.deb", [root stringByAppendingPathComponent:@"one.tar.xz"]);
    NSString *odd = putFile(root, @"odd.deb", @"no package at all, but longer than its header would be");

    TestHTTPServer *server = [[TestHTTPServer alloc] initWithHandler:
        ^NSData *(NSString *path, NSDictionary *headers) {
            (void)headers;
            NSData *body = [NSData dataWithContentsOfFile:[root stringByAppendingString:path]];
            NSString *head = [NSString stringWithFormat:@"HTTP/1.1 200 OK\r\nContent-Length: %lu\r\nConnection: close\r\n\r\n",
                              (unsigned long)[body length]];
            NSMutableData *answer = [[[head dataUsingEncoding:NSUTF8StringEncoding] mutableCopy] autorelease];
            [answer appendData:body];
            return answer;
        }];
    NSString *address = [server base];
    NSDictionary *wine = partFor([root stringByAppendingPathComponent:@"wine.tar.xz"], address, @{ @"Folder": @"" });
    NSDictionary *files = @{ @"Files": @[@"usr/lib/x/libone.so.1.2"],
                             @"Links": @{ @"usr/lib/x/libone.so.1": @"usr/lib/x/libone.so.1.2" } };
    BTLayeredStore *store = [[[BTLayeredStore alloc] initWithDirectory:directory
        systemDirectory:shared version:@"1" libraries:@"7"] autorelease];
    [store setSourceFolders:@[bottler]];
    PASS([store partsWithError:&error] == nil && [error code] == BTWineStoreErrorUnknownVersion,
         "an unknown version of Wine is an error");
    [@{ @"Version": @"1", @"Parts": @[] } writeToFile:[bottler stringByAppendingPathComponent:@"Wine.plist"] atomically:YES];
    PASS([[store partsWithError:&error] isEqual:@[]], "a known one has parts");
    PASS(![store isInstalled], "nothing is there");
    PASS(![store installParts:(@[wine, partFor(odd, address, files)]) progress:nil error:&error]
         && [error code] == BTWineStoreErrorUnpack && ![store isInstalled], "what is no package is refused");
    PASS(![store installParts:(@[wine, partFor(deb, address, @{ @"Files": @[@"usr/lib/x/other"] })]) progress:nil error:&error]
         && ![store isInstalled], "a package without a file of the list too");
    PASS([store installParts:(@[wine, partFor(deb, address, files)]) progress:nil error:&error]
         && [store isInstalled] && [[store changedFiles] count] == 0, "everything is installed: %s",
         [[error localizedDescription] UTF8String]);
    PASS([readFile([[store wineDirectory] stringByAppendingPathComponent:@"bin/wine"]) isEqual:@"program"]
         && [[store wineDirectory] isEqual:[tree stringByAppendingPathComponent:@"opt/wine"]], "Wine is part of the tree");
    PASS([readFile([tree stringByAppendingPathComponent:@"usr/lib/x/libone.so.1.2"]) isEqual:@"one"]
         && [readFile([tree stringByAppendingPathComponent:@"usr/lib/x/libone.so.1"]) isEqual:@"one"],
         "a library has all its names");
    PASS([[fm attributesOfItemAtPath:[tree stringByAppendingPathComponent:@"usr/lib/x/libone.so.1"] error:NULL]
            fileType] == NSFileTypeRegular
         && linkAt([tree stringByAppendingPathComponent:@"usr/lib/out"]) == nil
         && ![fm fileExistsAtPath:[tree stringByAppendingPathComponent:@"usr/share"]], "links and other files stay out");
    PASS([readFile([tree stringByAppendingPathComponent:@"etc/some.conf"]) isEqual:@"one\ntwo\n"]
         && [readFile([tree stringByAppendingPathComponent:@"etc/empty"]) isEqual:@""]
         && [readFile([tree stringByAppendingPathComponent:@"sites"]) isEqual:@"table"], "with settings and the table");
    PASS([[[fm contentsOfDirectoryAtPath:directory error:NULL] sortedArrayUsingSelector:@selector(compare:)]
            isEqual:(@[@".lock", @"Layers"])], "the downloads are deleted");
    putFile(tree, @"usr/lib/x/libone.so.1.2", @"changed");
    PASS([[store changedFiles] count] > 0, "a changed library is noticed");
    PASS([store installParts:(@[wine, partFor(deb, address, files)]) progress:nil error:&error]
         && [[store changedFiles] count] == 0, "and repaired");
    [server release];

    NSString *calls = [root stringByAppendingPathComponent:@"calls"];
    PASS(![store isReady], "without its Windows it is not ready");
    PASS([store prepareWithError:&error] && [store isReady], "with it it is");
    NSString *base = [store baseFolder];
    PASS_EQUAL(base, [directory stringByAppendingPathComponent:@"Base/1"], "the shared Windows is made");
    PASS([[readFile(calls) componentsSeparatedByString:@"\n"] count] == 3, "with a second start that ends what waits for one");
    PASS(contains(calls, [NSString stringWithFormat:@"User %@ wineboot -i", NSUserName()]),
         "under a name everyone can use, which programs outside do not get");
    PASS([fm fileExistsAtPath:[base stringByAppendingPathComponent:@"system.reg"]]
         && [[fm contentsOfDirectoryAtPath:[base stringByDeletingLastPathComponent] error:NULL]
             containsObject:@".making"] == NO, "nothing else is left");
    NSString *before = readFile(calls);
    PASS([store prepareWithError:&error] && [readFile(calls) isEqual:before], "once only");

    putFile(root, @"launcher", @"launcher");
    putFile(root, @"WindowsMenus/MenuHelper64.exe", @"helper");
    [BTTestPE(@{}) writeToFile:[root stringByAppendingPathComponent:@"setup.exe"] atomically:YES];
    putFile(root, @"brings/Pad/x", @"");
    [testProgramWithIcons(@[@1]) writeToFile:[root stringByAppendingPathComponent:@"brings/Pad/pad.exe"] atomically:YES];
    putFile(root, @"menu/Pad.lnk", @"");
    [makeShortcut(@"C:\\Program Files\\Pad\\pad.exe", @"C:\\Program Files\\Pad", nil, nil, 0, YES)
        writeToFile:[root stringByAppendingPathComponent:@"menu/Pad.lnk"] atomically:YES];
    BTInstallation *pad = [[[BTInstallation alloc] initWithPath:[root stringByAppendingPathComponent:@"setup.exe"]
        store:store launcherPath:[root stringByAppendingPathComponent:@"launcher"]] autorelease];
    [pad setPersonalFolders:@{ @"Documents": [root stringByAppendingPathComponent:@"Documents"] }];
    [pad setFolder:[root stringByAppendingPathComponent:@"Applications"]];
    [pad setUserSettings:@"\n[Software\\\\Font]\n\"F\"=\"1\"\n"];
    NSString *path = [pad runWithError:&error];
    PASS_EQUAL([path lastPathComponent], @"Pad.app", "a program is installed: %s", [[error localizedDescription] UTF8String]);
    NSString *resources = [path stringByAppendingPathComponent:@"Resources"];
    NSString *layer = [resources stringByAppendingPathComponent:@"Windows"];
    PASS_EQUAL([[fm contentsOfDirectoryAtPath:layer error:NULL] sortedArrayUsingSelector:@selector(compare:)],
               (@[@"drive_c", @"system.diff", @"user.diff", @"userdef.diff"]), "the application has only what is new");
    PASS(contains([layer stringByAppendingPathComponent:@"system.diff"], @"\\\\Pad]")
         && !contains([layer stringByAppendingPathComponent:@"system.diff"], @"\\\\Base]")
         && contains([layer stringByAppendingPathComponent:@"user.diff"], @"\\\\Font]"), "of the registry too");
    PASS([fm fileExistsAtPath:[resources stringByAppendingPathComponent:@"Run"]] == NO
         && [fm fileExistsAtPath:[resources stringByAppendingPathComponent:@"Run.layers"]] == NO, "no helper file stays");
    PASS([[fm contentsOfDirectoryAtPath:[root stringByAppendingPathComponent:@"Documents"] error:NULL] isEqual:@[@"sample.txt"]],
         "a document of the installer is the person's");

    PASS([[[fm contentsOfDirectoryAtPath:[resources stringByAppendingPathComponent:@"Layers"] error:NULL]
            sortedArrayUsingSelector:@selector(compare:)]
            isEqual:(@[@"Libraries.plist", @"Libraries.sites", @"Wine.plist"])], "it says where the layers come from");

    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[resources stringByAppendingPathComponent:@"Info.plist"]];
    PASS([[BTWineStore storeForApplicationInfo:info] isKindOfClass:[BTLayeredStore class]]
         && ![[BTWineStore storeForApplicationInfo:@{ BTWineVersionKey: @"1" }] isKindOfClass:[BTLayeredStore class]]
         && [BTWineStore storeForApplicationInfo:@{}] == nil, "an application knows how it was made");
    NSArray *lower = @[layer, base];
    NSString *personal = [root stringByAppendingPathComponent:@"Personal/1"];
    NSString *changes = [personal stringByAppendingPathComponent:@"Changes"];
    BTLayeredPrefix *prefix = [[[BTLayeredPrefix alloc] initWithDirectory:[personal stringByAppendingPathComponent:@"Windows"]
        layers:[@[changes] arrayByAddingObjectsFromArray:lower] support:support] autorelease];
    PASS([prefix joinLayersWithError:&error], "it can be started");
    NSString *whole = [changes stringByAppendingPathComponent:@"system.reg"];
    PASS(contains(whole, @"\\\\Pad]") && contains(whole, @"\\\\Base]"), "with the registry of all layers");
    NSString *drives = [prefix drivesFolderWithError:&error];
    PASS_EQUAL(readFile([personal stringByAppendingPathComponent:@"Windows.layers"]),
               ([NSString stringWithFormat:@"%@folder %@/Windows/dosdevices\nlayer %@\nfolder %@/Windows\nlayer %@\nlayer %@\nlayer %@\n",
                 readFile([support stringByAppendingPathComponent:@"layers.conf"]), personal, drives, personal, changes, layer, base]),
               "and the list of them");
    PASS_EQUAL(linkAt([drives stringByAppendingString:@"/c:"]),
               [personal stringByAppendingPathComponent:@"Windows/drive_c"], "drive C is all of them");

    NSString *program = [layer stringByAppendingPathComponent:@"drive_c/Program Files/Pad/pad.exe"];
    PASS_EQUAL([prefix pathForWindowsPath:@"C:\\program files\\PAD\\pad.exe"], program, "a file is found in a lower layer");
    PASS_EQUAL([prefix windowsPathForPath:program], @"C:\\Program Files\\Pad\\pad.exe", "and the other way");
    NSString *mine = putFile(changes, @"drive_c/Program Files/Pad/pad.exe", @"newer");
    PASS_EQUAL([prefix pathForWindowsPath:@"C:\\Program Files\\Pad\\pad.exe"], mine, "the person's comes first");
    [fm removeItemAtPath:mine error:NULL];
    putFile(changes, @"drive_c/Program Files/Pad/.wh.pad.exe", @"");
    PASS([prefix pathForWindowsPath:@"C:\\Program Files\\Pad\\pad.exe"] == nil, "what the person removed is gone");

    [[readFile(whole) stringByAppendingString:@"\n[Software\\\\Mine] 1\n\"M\"=\"1\"\n"] writeToFile:whole atomically:YES
        encoding:NSUTF8StringEncoding error:NULL];
    PASS([prefix finishAfterEndWithError:&error] && ![fm fileExistsAtPath:whole], "after the end only the changes stay");
    NSString *kept = [changes stringByAppendingPathComponent:@"system.diff"];
    PASS(contains(kept, @"\\\\Mine]") && !contains(kept, @"\\\\Pad]"), "those of the person alone");
    PASS([prefix joinLayersWithError:&error] && contains(whole, @"\\\\Mine]"), "and are there at the next start");
    [[readFile(whole) stringByAppendingString:@"\n[Software\\\\Late] 1\n\"L\"=\"1\"\n"] writeToFile:whole atomically:YES
        encoding:NSUTF8StringEncoding error:NULL];
    PASS([prefix joinLayersWithError:&error] && contains(whole, @"\\\\Late]") && contains(kept, @"\\\\Late]"),
         "as is what a crash of the computer left");

    /* chown is only for the administrator, and this test need not be him. */
    NSString *sudo = putFile(root, @"tools/sudo", [NSString stringWithFormat:
        @"#!/bin/sh\nPATH=%@/tools:$PATH\n[ \"$1\" = -A ] && shift && exec \"$@\"\n", root]);
    NSString *chown = putFile(root, @"tools/chown", [NSString stringWithFormat:@"#!/bin/sh\necho \"$@\" >> %@/chown\n", root]);
    NSString *refuses = putFile(root, @"tools/refuses", @"#!/bin/sh\nexit 1\n");
    for (NSString *tool in @[sudo, chown, refuses]) {
        chmod([tool fileSystemRepresentation], 0755);
    }
    PASS([[[BTAdministrator alloc] initWithSudo:refuses] autorelease] == nil
         && [[[BTAdministrator alloc] initWithSudo:nil] autorelease] == nil, "without the password nobody is administrator");
    BTAdministrator *administrator = [[[BTAdministrator alloc] initWithSudo:sudo] autorelease];
    PASS(administrator != nil, "with it somebody is");
    PASS(![administrator moveItemAtPath:[root stringByAppendingPathComponent:@"none"]
                                 toPath:[shared stringByAppendingPathComponent:@"none"] error:&error]
         && [[error localizedDescription] rangeOfString:@"none"].location != NSNotFound
         && ![fm fileExistsAtPath:[shared stringByAppendingPathComponent:@"none.new"]], "a failure has its reason");
    BTLayeredStore *(^found)(void) = ^BTLayeredStore *{
        BTLayeredStore *other = [[[BTLayeredStore alloc] initWithDirectory:directory systemDirectory:shared
                                                                   version:@"1" libraries:@"7"] autorelease];
        [other setSourceFolders:@[bottler]];
        return other;
    };
    PASS([found() isReady] && ![found() isSystemwide], "the person's own is found");
    NSString *hidden = [root stringByAppendingPathComponent:@"Hidden"];
    [fm moveItemAtPath:directory toPath:hidden error:NULL];
    server = [[TestHTTPServer alloc] initWithHandler:^NSData *(NSString *path, NSDictionary *headers) {
        (void)headers;
        NSData *body = [NSData dataWithContentsOfFile:[root stringByAppendingString:path]];
        NSMutableData *answer = [NSMutableData dataWithData:[[NSString stringWithFormat:
            @"HTTP/1.1 200 OK\r\nContent-Length: %lu\r\nConnection: close\r\n\r\n", (unsigned long)[body length]]
            dataUsingEncoding:NSUTF8StringEncoding]];
        [answer appendData:body];
        return answer;
    }];
    wine = partFor([root stringByAppendingPathComponent:@"wine.tar.xz"], [server base], @{ @"Folder": @"" });
    BTLayeredStore *common = found();
    [common installWithAdministrator:administrator];
    PASS([common installParts:(@[wine, partFor(deb, [server base], files)]) progress:nil error:&error]
         && [common prepareWithError:&error] && [common isReady] && [common isSystemwide],
         "all users can share it: %s", [[error localizedDescription] UTF8String]);
    [server release];
    PASS_EQUAL([common baseFolder], [shared stringByAppendingPathComponent:@"Base/1"], "its Windows too");
    PASS(contains([shared stringByAppendingPathComponent:@"Layers/1-7/layers.conf"], [shared stringByAppendingPathComponent:@"Layers/1-7"])
         && !contains([shared stringByAppendingPathComponent:@"Layers/1-7/layers.conf"], directory), "with paths of its own");
    PASS(contains([root stringByAppendingPathComponent:@"chown"], @"-hR 0:0"), "it belongs to the administrator");
    PASS([found() isReady] && [found() isSystemwide], "and is found when the person has none");
    putFile(bottler, @"loader", [[NSString stringWithContentsOfFile:[bottler stringByAppendingPathComponent:@"loader"]
        encoding:NSUTF8StringEncoding error:NULL] stringByAppendingString:@"# newer\n"]);
    PASS([common isOutdated] && [common prepareWithError:&error] && ![common isOutdated] && [common isReady],
         "a newer loader takes its place");
    [fm removeItemAtPath:directory error:NULL];
    [fm moveItemAtPath:hidden toPath:directory error:NULL];
    PASS([found() isReady] && ![found() isSystemwide]
         && [[found() baseFolder] isEqual:[directory stringByAppendingPathComponent:@"Base/1"]],
         "of two the person's own is used");
    [fm removeItemAtPath:[directory stringByAppendingPathComponent:@"Base"] error:NULL];
    PASS([found() isReady] && ![found() isSystemwide]
         && [[found() baseFolder] isEqual:[shared stringByAppendingPathComponent:@"Base/1"]], "layer by layer");
    [administrator end];
    PASS(![administrator moveItemAtPath:bottler toPath:shared error:&error], "the permission has an end");

    [fm removeItemAtPath:root error:NULL];
    [pool release];
    return 0;
}
