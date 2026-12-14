/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The application bundle appwrap writes for a command or a desktop entry:
   its layout, the launcher script (run here to see what reaches the
   program), the Info.plist keys Workspace reads and the document icons.
   Drawing the document icons needs an X server, as appwrap itself does. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "GWBundleCreator.h"
#import "DesktopFileParser.h"

static NSString *Run(NSString *launcher, NSArray *args)
{
  NSTask *task = [[NSTask new] autorelease];
  NSPipe *pipe = [NSPipe pipe];
  [task setLaunchPath: launcher];
  [task setArguments: args];
  [task setStandardOutput: pipe];
  [task launch];
  NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
  [task waitUntilExit];
  return [[[NSString alloc] initWithData: data encoding: NSUTF8StringEncoding] autorelease];
}

/* A 64 pixel square PNG in one color, as the desktop entry's icon. */
static BOOL WriteIcon(NSString *path)
{
  NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
    initWithBitmapDataPlanes: NULL pixelsWide: 64 pixelsHigh: 64 bitsPerSample: 8
             samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
                 bytesPerRow: 64 * 4 bitsPerPixel: 32] autorelease];
  unsigned char *pixels = [rep bitmapData];
  for (int i = 0; i < 64 * 64; i++)
    {
      pixels[i * 4] = 40;
      pixels[i * 4 + 1] = 120;
      pixels[i * 4 + 2] = 200;
      pixels[i * 4 + 3] = 255;
    }
  NSData *png = [rep representationUsingType: NSPNGFileType properties: @{}];
  return [png writeToFile: path atomically: YES];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  setenv("APPWRAP_NO_GUI", "1", 1);
  /* As in appwrap: images are drawn through the application's backend. */
  [NSApplication sharedApplication];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_BundleWriter.%d", getpid()]];
  [fm createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];
  GWBundleCreator *creator = [[GWBundleCreator new] autorelease];
  NSString *app = [dir stringByAppendingPathComponent: @"Echo Tool.app"];
  NSString *launcher = [app stringByAppendingPathComponent: @"Echo Tool"];
  NSDictionary *info;

  START_SET("a bundle for a command")
  PASS([creator createBundleFromCommand: @"/bin/echo first %U" appName: @"Echo Tool"
                               iconPath: nil outputDir: dir],
       "the bundle is written");
  BOOL isDir = NO;
  PASS([fm fileExistsAtPath: [app stringByAppendingPathComponent: @"Resources"] isDirectory: &isDir] && isDir,
       "it has a Resources directory");
  PASS([fm isExecutableFileAtPath: launcher], "the launcher carries the name and is executable");
  PASS_EQUAL(Run(launcher, @[@"a b", @"c"]), @"first a b c\n",
             "the field code is gone and the arguments are passed on");
  PASS_EQUAL(Run(launcher, @[@"-GSFilePath", @"/tmp/file.txt"]), @"first /tmp/file.txt\n",
             "-GSFilePath, which only GNUstep programs read, is dropped before the file");
  info = [NSDictionary dictionaryWithContentsOfFile:
    [app stringByAppendingPathComponent: @"Resources/Info.plist"]];
  PASS_EQUAL([info objectForKey: @"NSExecutable"], @"Echo Tool", "the executable is named");
  PASS_EQUAL([info objectForKey: @"CFBundleName"], @"Echo Tool", "the bundle is named");
  PASS_EQUAL([info objectForKey: @"NSApplicationVersion"], @"1.0", "the version defaults to 1.0");
  PASS([info objectForKey: @"NSIcon"] == nil, "without an icon none is named");
  PASS([info objectForKey: @"CFBundleDocumentTypes"] == nil, "a command opens no document types");

  PASS(![creator createBundleFromCommand: nil appName: @"X" iconPath: nil outputDir: dir],
       "no command gives no bundle");
  PASS(![creator createBundleFromCommand: @"%U" appName: @"Only Codes" iconPath: nil outputDir: dir],
       "a command of field codes only gives no launcher");
  END_SET("a bundle for a command")

  START_SET("a bundle for a desktop entry")
  NSString *desktop = [dir stringByAppendingPathComponent: @"viewer.desktop"];
  NSString *icon = [dir stringByAppendingPathComponent: @"viewer-icon.png"];
  PASS(WriteIcon(icon), "the entry's icon is written");
  [[NSString stringWithFormat:
     @"[Desktop Entry]\nName=Viewer/Pro\nExec=/bin/echo view %%f\nVersion=2.5\nIcon=%@\n"
     @"StartupWMClass=org.example.Viewer\n"
     @"MimeType=application/x-gershwin-unit-test;application/x-gershwin-unit-test+json;\n", icon]
    writeToFile: desktop atomically: YES encoding: NSUTF8StringEncoding error: NULL];
  PASS([creator createBundleFromDesktopFile: desktop outputDir: dir], "the bundle is written");
  NSString *viewer = [dir stringByAppendingPathComponent: @"Viewer-Pro.app"];
  info = [NSDictionary dictionaryWithContentsOfFile:
    [viewer stringByAppendingPathComponent: @"Resources/Info.plist"]];
  PASS(info != nil, "the bundle takes the cleaned name");
  PASS_EQUAL([info objectForKey: @"NSApplicationName"], @"Viewer/Pro", "the shown name keeps the slash");
  PASS_EQUAL([info objectForKey: @"NSApplicationVersion"], @"2.5", "the entry's version is used");
  PASS_EQUAL([info objectForKey: @"GSX11WindowClass"], @"org.example.Viewer",
             "the window class lets Workspace find the program's windows");
  NSArray *types = [info objectForKey: @"CFBundleDocumentTypes"];
  PASS([types count] == 2, "one document type per MIME type, the empty item skipped");
  PASS_EQUAL([[types objectAtIndex: 0] objectForKey: @"CFBundleTypeName"], @"application/x-gershwin-unit-test",
             "a document type is named by its MIME type");
  PASS_EQUAL([[types objectAtIndex: 0] objectForKey: @"CFBundleTypeRole"], @"Editor", "it is opened as editor");
  PASS_EQUAL([[types objectAtIndex: 1] objectForKey: @"CFBundleTypeExtensions"], @[@"json"],
             "its extensions come from the type");
  PASS_EQUAL([info objectForKey: @"NSIcon"], @"Viewer-Pro.png", "the icon is copied under the bundle's name");
  PASS([fm fileExistsAtPath: [viewer stringByAppendingPathComponent: @"Resources/Viewer-Pro.png"]],
       "and is in Resources");
  NSString *docIcon = [[types objectAtIndex: 0] objectForKey: @"CFBundleTypeIconFile"];
  PASS_EQUAL(docIcon, @"Viewer-Pro-doc-application-x-gershwin-unit-test.png",
             "each document type gets an icon of its own");
  NSImage *drawn = [[[NSImage alloc] initWithContentsOfFile:
    [[viewer stringByAppendingPathComponent: @"Resources"] stringByAppendingPathComponent: docIcon]] autorelease];
  PASS(drawn != nil && [drawn size].width == 256, "the document icon is drawn at 256 pixels");
  PASS_EQUAL(Run([viewer stringByAppendingPathComponent: @"Viewer-Pro"], @[@"x.png"]), @"view x.png\n",
             "the launcher runs the Exec line with the file");

  NSString *bad = [dir stringByAppendingPathComponent: @"bad.desktop"];
  [@"[Desktop Entry]\nName=No Command\n" writeToFile: bad atomically: YES
                                            encoding: NSUTF8StringEncoding error: NULL];
  PASS(![creator createBundleFromDesktopFile: bad outputDir: dir], "an entry without Exec gives no bundle");
  END_SET("a bundle for a desktop entry")

  [fm removeItemAtPath: dir error: NULL];
  [pool release];
  return 0;
}
