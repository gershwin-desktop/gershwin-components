/* t_NotificationIcon.m - where a notification's icon is looked for: icon
 * theme names in the hicolor tree, the Icon= line of a desktop file.
 * Headless; the files it looks for are made in a directory of its own.
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "NotificationIcon.h"

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
                      [NSString stringWithFormat:@"t_NotificationIcon-%d", (int)getpid()]];
    NSString *small = [root stringByAppendingPathComponent:@"icons/hicolor/48x48/apps"];
    NSString *large = [root stringByAppendingPathComponent:@"icons/hicolor/256x256/apps"];
    [fm createDirectoryAtPath:small withIntermediateDirectories:YES attributes:nil error:NULL];
    [fm createDirectoryAtPath:large withIntermediateDirectories:YES attributes:nil error:NULL];
    [fm createDirectoryAtPath:[root stringByAppendingPathComponent:@"pixmaps"]
  withIntermediateDirectories:YES attributes:nil error:NULL];
    [@"x" writeToFile:[small stringByAppendingPathComponent:@"demo.png"] atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    [@"x" writeToFile:[large stringByAppendingPathComponent:@"demo.png"] atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    [@"x" writeToFile:[small stringByAppendingPathComponent:@"only-small.png"] atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    [@"x" writeToFile:[root stringByAppendingPathComponent:@"pixmaps/loose.png"] atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    NSArray *roots = @[ [root stringByAppendingPathComponent:@"icons"] ];

    PASS_EQUAL([GWNotificationIcon pathForIconNamed:@"demo" inRoots:roots],
               [large stringByAppendingPathComponent:@"demo.png"], "the largest size wins");
    PASS_EQUAL([GWNotificationIcon pathForIconNamed:@"only-small" inRoots:roots],
               [small stringByAppendingPathComponent:@"only-small.png"], "a smaller size is used when it is all there is");
    PASS_EQUAL([GWNotificationIcon pathForIconNamed:@"loose" inRoots:roots],
               [[root stringByAppendingPathComponent:@"pixmaps"] stringByAppendingPathComponent:@"loose.png"],
               "a pixmap is found beside the icon tree");
    PASS([GWNotificationIcon pathForIconNamed:@"missing" inRoots:roots] == nil, "an unknown name is not found");
    NSString *file = [small stringByAppendingPathComponent:@"demo.png"];
    PASS_EQUAL([GWNotificationIcon pathForIconNamed:file inRoots:roots], file, "a path is returned as it is");

    PASS_EQUAL([GWNotificationIcon iconNameInDesktopFileContents:
                @"[Desktop Action x]\nIcon=wrong\n[Desktop Entry]\nName=Demo\nIcon=demo\n"],
               @"demo", "the Icon= of the Desktop Entry group is read");
    PASS([GWNotificationIcon iconNameInDesktopFileContents:@"[Desktop Entry]\nName=Demo\n"] == nil,
         "a desktop file without an icon gives none");

    [fm removeItemAtPath:root error:NULL];
    [arp release];
    return 0;
}
