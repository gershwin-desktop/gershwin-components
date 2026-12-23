/* t_BundleWriter.m - the application made for one Windows program: its files,
   its Info.plist, and that nothing is left when it is not completed.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "BTTestFolder.h"
#import "Testing.h"
#import "BTBundleKeys.h"
#import "BTBundleWriter.h"

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = newTestFolder();
    NSString *folder = [root stringByAppendingPathComponent:@"Applications"];
    NSString *launcher = putFile(root, @"launcher", @"launcher");
    putFile(root, @"WindowsMenus/MenuHelper64.exe", @"helper");
    putFile(root, @"German.lproj/Localizable.strings", @"texts");
    putFile(root, @"German.lproj/InfoPlist.strings", @"about Bottler");
    NSError *error = nil;

    PASS_EQUAL([BTBundleWriter fileNameForName:@" ..A/B: C\n"], @"A B C", "a name that can be a file name");

    BTBundleWriter *empty = [[[BTBundleWriter alloc] initWithName:@"/" folder:folder] autorelease];
    PASS(![empty beginWithError:&error] && error != nil, "a name with nothing usable is refused");

    BTBundleWriter *writer = [[[BTBundleWriter alloc] initWithName:@"npp-setup" folder:folder] autorelease];
    PASS([writer beginWithError:&error] && [fm fileExistsAtPath:[writer windowsDirectory]], "it can be begun");
    PASS(![fm fileExistsAtPath:[writer destination]]
         && [[[fm contentsOfDirectoryAtPath:folder error:NULL] lastObject] hasPrefix:@"."],
         "nobody sees it before it is complete");
    putFile([writer windowsDirectory], @"system.reg", @"registry");
    [writer setName:@"Notepad++"];
    NSDictionary *info = @{ BTProgramKey: @"C:\\Program Files\\Notepad++\\Notepad++.exe",
                            BTWineVersionKey: @"11.0", @"NSApplicationVersion": @"8.9" };
    PASS([writer writeInfo:info iconPNG:[@"png" dataUsingEncoding:NSUTF8StringEncoding]
                  launcher:launcher error:&error]
         && [writer finishWithError:&error], "it can be completed");
    NSString *application = [folder stringByAppendingPathComponent:@"Notepad++.app"];
    PASS([[fm contentsOfDirectoryAtPath:folder error:NULL] isEqual:@[@"Notepad++.app"]], "only the application is there");
    PASS_EQUAL(readFile([application stringByAppendingPathComponent:@"Resources/WindowsMenus/MenuHelper64.exe"]),
               @"helper", "what reads its menus is inside");
    PASS_EQUAL(readFile([application stringByAppendingPathComponent:@"Resources/German.lproj/Localizable.strings"]),
               @"texts", "and its texts in other languages");
    PASS([[fm contentsOfDirectoryAtPath:[application stringByAppendingPathComponent:@"Resources/German.lproj"]
                                  error:NULL] count] == 1, "but not what Bottler says about itself");
    PASS([fm isExecutableFileAtPath:[application stringByAppendingPathComponent:@"Notepad++"]], "it can be started");
    PASS_EQUAL(readFile([application stringByAppendingPathComponent:@"Resources/Windows/system.reg"]), @"registry",
               "its Windows folder is inside");
    NSDictionary *written = [NSDictionary dictionaryWithContentsOfFile:
        [application stringByAppendingPathComponent:@"Resources/Info.plist"]];
    PASS([[written objectForKey:@"NSExecutable"] isEqual:@"Notepad++"]
         && [[written objectForKey:@"NSIcon"] isEqual:@"Notepad++.png"]
         && [fm fileExistsAtPath:[application stringByAppendingPathComponent:@"Resources/Notepad++.png"]],
         "it names its program and its icon");
    PASS_EQUAL([written objectForKey:@"GSX11WindowClass"], @"notepad++.exe", "and the class of its windows");
    PASS([[written objectForKey:BTWineVersionKey] isEqual:@"11.0"]
         && [[written objectForKey:@"NSApplicationVersion"] isEqual:@"8.9"], "and what it was given");

    BTBundleWriter *second = [[[BTBundleWriter alloc] initWithName:@"Notepad++" folder:folder] autorelease];
    PASS(![second beginWithError:&error], "an existing application is not replaced");
    BTBundleWriter *other = [[[BTBundleWriter alloc] initWithName:@"Other" folder:folder] autorelease];
    [other beginWithError:NULL];
    [fm removeItemAtPath:[[other windowsDirectory] stringByDeletingLastPathComponent] error:NULL];
    error = nil;
    PASS(![other writeInfo:info iconPNG:nil launcher:launcher error:&error]
         && [[error localizedDescription] length] > 0, "a full or read-only disk is reported");
    [other discard];
    PASS([[fm contentsOfDirectoryAtPath:folder error:NULL] isEqual:@[@"Notepad++.app"]],
         "a discarded one leaves nothing");

    [fm removeItemAtPath:root error:NULL];
    [pool release];
    return 0;
}
