#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "CLMController.h"
#import "CLMStreamOperation.h"
#import "CLMSourceAddress.h"

@interface CLMApplicationDelegate : NSObject <NSApplicationDelegate>
@property (nonatomic, strong) CLMController *controller;
@end

@implementation CLMApplicationDelegate
/* Open With in the file manager hands an .iso or .img over, which then
 * becomes the image to write. */
- (BOOL)application:(NSApplication *)sender openFile:(NSString *)filename
{
    BOOL isDirectory = NO;
    if (![[NSFileManager defaultManager] fileExistsAtPath:filename isDirectory:&isDirectory] || isDirectory) {
        return NO;
    }
    /* Open With offers the assistant for every .xz or .gz, a .tar.xz too. */
    if (![CLMStreamOperation isImageAssetName:[filename lastPathComponent]]) {
        return NO;
    }
    return [_controller selectLocalImage:filename];
}

/* Edit > Paste ends up here when no text field takes it: an address pasted
 * onto the image list counts as entered under Other... */
- (void)paste:(id)sender
{
    NSString *address = CLMSourceAddress([[NSPasteboard generalPasteboard]
                                             stringForType:NSStringPboardType]);
    NSDebugLLog(@"gwcomp", @"CreateLiveMediaAssistant: paste: address %@", address);
    if (!address || ![_controller selectImageSource:address]) {
        NSBeep();
    }
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    NSDebugLLog(@"gwcomp", @"CreateLiveMediaAssistant: Last window closed, terminating application");
    return YES;
}
@end

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        NSDebugLLog(@"gwcomp", @"CreateLiveMediaAssistant: main() starting (uid=%d)", getuid());

        NSApplication *app = [NSApplication sharedApplication];

        // Load and set application icon
        NSImage *appIcon = nil;
        NSString *iconPath = [[NSBundle mainBundle] pathForResource:@"Create_Live_Media"
                                                             ofType:@"png"];
        if (!iconPath && argv[0]) {
            NSString *exeDir = [[NSString stringWithUTF8String:argv[0]]
                stringByDeletingLastPathComponent];
            if ([exeDir length] > 0) {
                iconPath = [exeDir stringByAppendingPathComponent:
                    @"Resources/Create_Live_Media.png"];
            }
        }
        if (iconPath) {
            appIcon = [[NSImage alloc] initWithContentsOfFile:iconPath];
        }
        if (appIcon) {
            [app setApplicationIconImage:appIcon];
            [appIcon setName:@"Create_Live_Media"];
        }

        CLMApplicationDelegate *appDelegate = [[CLMApplicationDelegate alloc] init];
        [app setDelegate:appDelegate];

        CLMController *controller = [[CLMController alloc] init];
        [controller showAssistant];
        [appDelegate setController:controller];

        [app run];
    }

    NSDebugLLog(@"gwcomp", @"CreateLiveMediaAssistant: main() exiting");
    return 0;
}
