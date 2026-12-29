/* t_Installation.m - an installer turned into an application, with a script
   in the place of Wine.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "BTTestFolder.h"
#import "BTTestIcons.h"
#import "BTTestShortcut.h"
#import "BTTestZip.h"
#import "Testing.h"
#import "BTInstallation.h"
#import "BTProgramFolder.h"

/* Prepares a Windows folder, and installs by copying what is in "brings". */
static NSString * const script =
    @"#!/bin/sh\n"
    @"cd \"$WINEPREFIX\" || exit 9\n"
    @"echo \"$@\" >> \"$TEST_ROOT/calls\"\n"
    @"if [ \"$1\" = wineboot ]; then\n"
    @"    mkdir -p drive_c/windows/system32 \"drive_c/users/$TEST_USER/Desktop\" \"drive_c/users/$TEST_USER/Documents\"\n"
    @"    printf 'WINE REGISTRY Version 2\\n' > system.reg\n"
    @"    cp system.reg user.reg\n"
    @"    exit 0\n"
    @"fi\n"
    @"case \"$*\" in */silent) [ -f \"$TEST_ROOT/silent\" ] && exit $(cat \"$TEST_ROOT/silent\");; esac\n"
    @"cp -R \"$TEST_ROOT/brings/.\" drive_c/\n"
    @"cat \"$TEST_ROOT/registry\" >> system.reg\n"
    @"exit $(cat \"$TEST_ROOT/status\")\n";

static NSString *root;
static BTWineStore *store;

static BTInstallation *installation(NSString *file)
{
    BTInstallation *made = [[[BTInstallation alloc] initWithPath:[root stringByAppendingPathComponent:file] store:store
        launcherPath:[root stringByAppendingPathComponent:@"launcher"]] autorelease];
    [made setPersonalFolders:@{ @"Documents": [root stringByAppendingPathComponent:@"Documents"] }];
    [made setFolder:[root stringByAppendingPathComponent:@"Applications"]];
    return made;
}

static NSArray *applications(void)
{
    return [[[NSFileManager defaultManager] contentsOfDirectoryAtPath:[root stringByAppendingPathComponent:@"Applications"]
                                                                error:NULL] sortedArrayUsingSelector:@selector(compare:)];
}

static void putData(NSString *name, NSData *data)
{
    putFile(root, name, @"");
    [data writeToFile:[root stringByAppendingPathComponent:name] atomically:YES];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *error = nil;
    root = newTestFolder();
    NSString *text = [script stringByReplacingOccurrencesOfString:@"$TEST_ROOT" withString:root];
    text = [text stringByReplacingOccurrencesOfString:@"$TEST_USER" withString:NSUserName()];

    store = [[BTWineStore alloc] initWithDirectory:[root stringByAppendingPathComponent:@"Support"] version:@"1"];
    putWine([store wineDirectory]);
    NSString *wine = putFile([store wineDirectory], @"bin/wine", text);
    NSString *server = putFile([store wineDirectory], @"bin/wineserver", @"#!/bin/sh\nexit 0\n");
    chmod([wine fileSystemRepresentation], 0755);
    chmod([server fileSystemRepresentation], 0755);
    putFile(root, @"launcher", @"launcher");
    putFile(root, @"WindowsMenus/MenuHelper64.exe", @"helper");
    putFile(root, @"status", @"0");
    putData(@"setup.exe", BTTestPE(@{}));
    putData(@"brings/Program Files/Pad/pad.exe", testProgramWithIcons(@[@1, @2]));
    putData(@"brings/Program Files/Pad/help.exe", BTTestPE(@{ @"imports": @[@"nobody.dll"] }));
    putData(@"brings/ProgramData/Microsoft/Windows/Start Menu/Programs/Pad.lnk",
            makeShortcut(@"C:\\Program Files\\Pad\\pad.exe", @"C:\\Program Files\\Pad", @"--one \"t w o\"", nil, 0, YES));
    putFile(root, @"registry", @"\n[Software\\\\Microsoft\\\\Windows\\\\CurrentVersion\\\\Uninstall\\\\Pad] 1\n"
            @"\"DisplayName\"=\"Pad 2.5 (x64)\"\n\"DisplayVersion\"=\"2.5\"\n"
            @"\n[Software\\\\Classes\\\\.pad] 1\n@=\"Pad.File\"\n"
            @"\n[Software\\\\Classes\\\\Pad.File\\\\shell\\\\open\\\\command] 1\n"
            @"@=\"\\\"C:\\\\Program Files\\\\Pad\\\\pad.exe\\\" \\\"%1\\\"\"\n");

    PASS([BTInstallation isInstallerAtPath:[root stringByAppendingPathComponent:@"setup.exe"]]
         && ![BTInstallation isInstallerAtPath:[root stringByAppendingPathComponent:@"brings/Program Files/Pad/pad.exe"]],
         "an installer is told from a program");
    PASS(![BTInstallation checkFileAtPath:[root stringByAppendingPathComponent:@"registry"] error:&error]
         && [[error localizedDescription] length] > 0, "a text is neither");

    __block BTInstallation *pad = installation(@"setup.exe");
    [pad setInstallerArguments:@"/S /D=\"a b\""];
    [pad setCatalogIdentifier:@"Some.Pad"];
    [pad setEnvironment:@{ @"A": @"b" }];
    [pad setHiddenLibraries:@[@"speech"]];
    NSString *path = [pad runWithError:&error];
    PASS_EQUAL([path lastPathComponent], @"Pad.app", "the application has the name of the product");
    PASS([readFile([root stringByAppendingPathComponent:@"calls"]) rangeOfString:@"setup.exe /S /D=a b"].length > 0,
         "the installer got its arguments");
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[path stringByAppendingPathComponent:@"Resources/Info.plist"]];
    NSDictionary *expected = @{ @"BottlerProgram": @"C:\\Program Files\\Pad\\pad.exe", @"NSApplicationVersion": @"2.5",
                                @"BottlerArguments": @[@"--one", @"t w o"], @"BottlerCatalogIdentifier": @"Some.Pad",
                                @"BottlerWorkingFolder": @"C:\\Program Files\\Pad", @"BottlerWineVersion": @"1",
                                @"NSIcon": @"Pad.png", @"BottlerEnvironment": @{ @"A": @"b" },
                                @"BottlerHiddenLibraries": @[@"speech"] };
    for (NSString *key in expected) {
        PASS_EQUAL([info objectForKey:key], [expected objectForKey:key], "%s", [key UTF8String]);
    }
    PASS_EQUAL([[[info objectForKey:@"NSTypes"] lastObject] objectForKey:@"NSUnixExtensions"], @[@"pad"],
               "the documents it opens");
    PASS_EQUAL(readFile([path stringByAppendingPathComponent:@"Pad"]), @"launcher", "the launcher is inside");
    PASS([[pad missingFiles] count] == 1
         && [[[[pad missingFiles] lastObject] fileName] isEqual:@"nobody.dll"], "a missing library is reported");
    PASS(linkAt([path stringByAppendingPathComponent:@"Resources/Windows/dosdevices"]) != nil,
         "no file named like a drive is inside");

    PASS([installation(@"setup.exe") runWithError:&error] == nil && [applications() count] == 1,
         "an application that exists is not replaced");
    [fm removeItemAtPath:path error:NULL];
    putFile(root, @"status", @"194");
    PASS([installation(@"setup.exe") runWithError:&error] != nil, "a wish to restart Windows is a success");
    [fm removeItemAtPath:path error:NULL];
    putFile(root, @"status", @"5");
    PASS([installation(@"setup.exe") runWithError:&error] != nil && [applications() count] == 1,
         "an installer whose windows were seen is believed when it registered its program");
    [fm removeItemAtPath:path error:NULL];
    NSString *registry = readFile([root stringByAppendingPathComponent:@"registry"]);
    putFile(root, @"registry", @"");
    PASS([installation(@"setup.exe") runWithError:&error] != nil, "or put it into the start menu");
    [fm removeItemAtPath:path error:NULL];
    NSString *shortcut = @"brings/ProgramData/Microsoft/Windows/Start Menu/Programs/Pad.lnk";
    putData(shortcut, makeShortcut(@"C:\\Program Files\\Pad\\gone.exe", nil, nil, nil, 0, YES));
    PASS([installation(@"setup.exe") runWithError:&error] == nil
         && [error code] == BTInstallationErrorInstaller && [applications() count] == 0, "a failure leaves nothing");
    putData(shortcut, makeShortcut(@"C:\\Program Files\\Pad\\pad.exe", @"C:\\Program Files\\Pad",
                                   @"--one \"t w o\"", nil, 0, YES));
    pad = installation(@"setup.exe");
    [pad setSuccessCodes:@[@261]];
    PASS([pad runWithError:&error] != nil, "unless the list calls it a success");
    putFile(root, @"registry", registry);
    [fm removeItemAtPath:path error:NULL];
    putFile(root, @"status", @"0");

    putFile(root, @"calls", @"");
    pad = installation(@"setup.exe");
    [pad setSilentArguments:@"/silent"];
    [pad setInstallerArguments:@"/custom"];
    PASS([pad runWithError:&error] != nil && [readFile([root stringByAppendingPathComponent:@"calls"])
         rangeOfString:@"/custom"].length == 0, "a silent installation needs no second one");
    [fm removeItemAtPath:path error:NULL];
    putFile(root, @"silent", @"2");
    pad = installation(@"setup.exe");
    [pad setSilentArguments:@"/silent"];
    [pad setInstallerArguments:@"/custom"];
    __block NSUInteger notes = 0;
    [pad setStatus:^(NSString *text) {
        notes += [text rangeOfString:@"window"].length > 0;
    }];
    NSMutableArray *shown = [NSMutableArray array];
    [pad setInstallerShown:^(BOOL isShown) {
        [shown addObject:@(isShown)];
    }];
    PASS([pad runWithError:&error] != nil && [readFile([root stringByAppendingPathComponent:@"calls"])
         rangeOfString:@"/custom"].length > 0 && notes == 1, "one that fails silently is shown, and the person told");
    PASS_EQUAL(shown, (@[@NO, @YES, @NO]), "its own windows are announced only for the second try");
    [fm removeItemAtPath:path error:NULL];

    pad = installation(@"setup.exe");
    [pad setWantedProgram:@"other.exe"];
    PASS([pad runWithError:&error] == nil && [error code] == BTInstallationErrorNoProgram
         && [[error localizedDescription] rangeOfString:@"pad.exe"].length > 0, "an unknown program: names those there are");
    pad = installation(@"setup.exe");
    [pad cancel];
    PASS([pad runWithError:&error] == nil && [error code] == BTInstallationErrorCanceled && [applications() count] == 0,
         "canceled, and nothing is left");
    pad = installation(@"setup.exe");
    [pad setStatus:^(NSString *status) {
        if ([status hasPrefix:@"Making"]) {
            [pad cancel];
        }
    }];
    PASS([pad runWithError:&error] == nil && [error code] == BTInstallationErrorCanceled && [applications() count] == 0,
         "canceled in the last step, and nothing is left");
    pad = installation(@"setup.exe");
    [pad setKeepsUnfinished:YES];
    [pad cancel];
    PASS([pad runWithError:&error] == nil && [applications() count] == 1, "unless it is to be kept");
    [fm removeItemAtPath:[root stringByAppendingPathComponent:@"Applications"] error:NULL];

    path = [installation(@"brings/Program Files/Pad/pad.exe") runWithError:&error];
    PASS_EQUAL([path lastPathComponent], @"pad.app", "a program without an installer");
    PASS([fm fileExistsAtPath:[path stringByAppendingPathComponent:@"Resources/Windows/drive_c/Program Files/pad/pad.exe"]],
         "has a folder like an installed one");

    [fm removeItemAtPath:[root stringByAppendingPathComponent:@"Applications"] error:NULL];

    NSData *tool = BTTestPE(@{});
    putData(@"Tool-1.0.zip", testZip(@[@"Tool-1.0/tool.exe", tool, @"Tool-1.0/data/a.txt", @"a"], 0));
    path = [installation(@"Tool-1.0.zip") runWithError:&error];
    NSString *files = [path stringByAppendingPathComponent:@"Resources/Windows/drive_c/Program Files/tool"];
    PASS([[path lastPathComponent] isEqual:@"tool.app"]
         && [fm fileExistsAtPath:[files stringByAppendingPathComponent:@"data/a.txt"]], "a program in a zip file");
    PASS([[[fm contentsOfDirectoryAtPath:[path stringByAppendingPathComponent:@"Resources"] error:NULL]
          sortedArrayUsingSelector:@selector(compare:)] isEqual:(@[@"Info.plist", @"Windows", @"WindowsMenus"])], "nothing else is left");
    [fm removeItemAtPath:path error:NULL];
    putData(@"Folder/tool.exe", tool);
    putFile(root, @"Folder/a.txt", @"a");
    path = [installation(@"Folder") runWithError:&error];
    PASS(path != nil && [fm fileExistsAtPath:[root stringByAppendingPathComponent:@"Folder/tool.exe"]],
         "a folder is copied, not moved");
    [fm removeItemAtPath:path error:NULL];
    putData(@"Folder/other.exe", tool);
    BTInstallation *chosen = installation(@"Folder");
    [chosen setPathInside:@"other.exe"];
    path = [chosen runWithError:&error];
    files = [path stringByAppendingPathComponent:@"Resources/Windows/drive_c/Program Files/other"];
    PASS([[path lastPathComponent] isEqual:@"other.app"]
         && [fm fileExistsAtPath:[files stringByAppendingPathComponent:@"tool.exe"]]
         && [fm fileExistsAtPath:[files stringByAppendingPathComponent:@"a.txt"]],
         "the program that was opened, with all of its folder");
    [fm removeItemAtPath:path error:NULL];
    putData(@"Pad.zip", testZip(@[@"readme.txt", @"read", @"setup.exe", tool], 0));
    path = [installation(@"Pad.zip") runWithError:&error];
    PASS_EQUAL([path lastPathComponent], @"Pad.app", "an installer in a zip file is run");
    [fm removeItemAtPath:path error:NULL];
    pad = installation(@"Tool-1.0.zip");
    [pad setName:@"The Tool"];
    [pad setIsInstaller:NO];
    [pad setPathInside:@"Tool-1.0/tool.exe"];
    path = [pad runWithError:&error];
    info = [NSDictionary dictionaryWithContentsOfFile:[path stringByAppendingPathComponent:@"Resources/Info.plist"]];
    PASS_EQUAL([info objectForKey:@"BottlerProgram"], @"C:\\Program Files\\The Tool\\Tool-1.0\\tool.exe",
               "the list knows which file is meant");

    [fm removeItemAtPath:root error:NULL];
    [store release];
    [pool release];
    return 0;
}
