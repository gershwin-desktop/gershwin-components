/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "CaptureWindowController.h"
#import "PlayerViews.h"
#import "AppearanceMetrics.h"

static NSString * const CaptureDefaultsCamera = @"CaptureCamera";
static NSString * const CaptureDefaultsMicrophone = @"CaptureMicrophone";
static NSString * const CaptureDefaultsQuality = @"CaptureQuality";
static NSString * const CaptureDefaultsVolume = @"CaptureVolume";

#define CAPTURE_RECORD_DIAMETER 32.0
#define CAPTURE_BAR_HEIGHT (CAPTURE_RECORD_DIAMETER + 2 * METRICS_SPACE_16)
#define CAPTURE_PREVIEW_WIDTH 640.0
#define CAPTURE_PREVIEW_HEIGHT 360.0
#define CAPTURE_MIN_WIDTH 520.0
#define CAPTURE_TIME_WIDTH 96.0
#define CAPTURE_VOLUME_WIDTH 120.0
#define CAPTURE_ARROW_WIDTH 40.0

/* A red disc, or the square that ends a recording. */
static NSImage *recordImage(BOOL recording)
{
    CGFloat d = CAPTURE_RECORD_DIAMETER - 2 * METRICS_SPACE_8 / 2;
    NSImage *image = [[[NSImage alloc] initWithSize:NSMakeSize(d, d)] autorelease];
    [image lockFocus];
    [[NSColor colorWithCalibratedRed:0.85 green:0.1 blue:0.1 alpha:1.0] set];
    if (recording) {
        NSRectFill(NSMakeRect(d / 4, d / 4, d / 2, d / 2));
    } else {
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(2, 2, d - 4, d - 4)] fill];
    }
    [image unlockFocus];
    return image;
}

@interface CaptureWindowController ()
- (void)rebuildOptions;
- (BOOL)startSession;
- (void)layout;
- (void)updateControls;
@end

@implementation CaptureWindowController

@synthesize delegate = _delegate;

+ (NSString *)moviePathInFolder:(NSString *)folder name:(NSString *)name
{
    NSString *path = [folder stringByAppendingPathComponent:
        [name stringByAppendingPathExtension:@"mov"]];
    int number = 2;
    while ([[NSFileManager defaultManager] fileExistsAtPath:path]) {
        path = [folder stringByAppendingPathComponent:
            [NSString stringWithFormat:@"%@ %d.mov", name, number++]];
    }
    return path;
}

- (NSWindow *)window
{
    return _window;
}

- (void)dealloc
{
    [_timer invalidate];
    [_session setDelegate:nil];
    [_session release];
    [_window setDelegate:nil];
    [_window release];
    [_cameras release];
    [_microphones release];
    [_camera release];
    [_microphone release];
    [_movie release];
    [super dealloc];
}

static CaptureDevice *deviceNamed(NSString *name, NSArray *devices)
{
    for (CaptureDevice *device in devices) {
        if ([[device name] isEqualToString:name]) {
            return device;
        }
    }
    return nil;
}

- (void)chooseDevices
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    CaptureDevice *camera = deviceNamed([defaults stringForKey:CaptureDefaultsCamera], _cameras);
    if (!camera) {
        camera = [_cameras objectAtIndex:0];
    }
    ASSIGN(_camera, camera);
    CaptureDevice *microphone = [CaptureDevices microphoneForCamera:camera from:_microphones];
    NSString *last = [defaults stringForKey:CaptureDefaultsMicrophone];
    if (!microphone && last) {
        microphone = deviceNamed(last, _microphones);
    }
    ASSIGN(_microphone, microphone);
    _quality = (CaptureQuality)[defaults integerForKey:CaptureDefaultsQuality];
    if (_quality == CaptureQualityHigh && ![CaptureRecorder canRecordHighQuality]) {
        _quality = CaptureQualityMaximum;
    }
}

- (void)createWindow
{
    NSRect frame = NSMakeRect(0, 0, CAPTURE_PREVIEW_WIDTH,
                              CAPTURE_PREVIEW_HEIGHT + CAPTURE_BAR_HEIGHT);
    _window = [[NSWindow alloc] initWithContentRect:frame
        styleMask:NSTitledWindowMask | NSClosableWindowMask
            | NSMiniaturizableWindowMask | NSResizableWindowMask
          backing:NSBackingStoreBuffered
            defer:NO];
    [_window setTitle:NSLocalizedString(@"Movie Recording", @"")];
    [_window setReleasedWhenClosed:NO];
    [_window setDelegate:(id)self];
    [_window setContentMinSize:NSMakeSize(CAPTURE_MIN_WIDTH, 240.0 + CAPTURE_BAR_HEIGHT)];

    NSView *content = [_window contentView];
    _preview = [[[VideoRenderView alloc] initWithFrame:NSZeroRect] autorelease];
    [_preview setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [content addSubview:_preview];
    _bar = [[[NSView alloc] initWithFrame:NSZeroRect] autorelease];
    [_bar setAutoresizingMask:NSViewWidthSizable | NSViewMaxYMargin];
    [content addSubview:_bar];

    _time = PlayerMakeLabel([NSFont userFixedPitchFontOfSize:0]);
    [_bar addSubview:_time];

    _recordButton = [[[NSButton alloc] initWithFrame:NSZeroRect] autorelease];
    [_recordButton setImagePosition:NSImageOnly];
    [_recordButton setTarget:self];
    [_recordButton setAction:@selector(toggleRecording:)];
    [_recordButton setRefusesFirstResponder:YES];
    [_bar addSubview:_recordButton];

    _options = [[[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES] autorelease];
    [_options setAutoenablesItems:NO];
    [_options setRefusesFirstResponder:YES];
    [_bar addSubview:_options];

    _volume = [[[NSSlider alloc] initWithFrame:NSZeroRect] autorelease];
    [_volume setMinValue:0.0];
    [_volume setMaxValue:1.0];
    // Silent at first: a microphone heard through the speakers feeds back
    [_volume setDoubleValue:[[NSUserDefaults standardUserDefaults]
        doubleForKey:CaptureDefaultsVolume]];
    [_volume setTarget:self];
    [_volume setAction:@selector(volumeChanged:)];
    [_volume setToolTip:NSLocalizedString(@"Volume of what is heard", @"")];
    [_bar addSubview:_volume];

    [self layout];
    [_window center];
}

- (void)layout
{
    NSSize size = [[_window contentView] bounds].size;
    [_bar setFrame:NSMakeRect(0, 0, size.width, CAPTURE_BAR_HEIGHT)];
    [_preview setFrame:NSMakeRect(0, CAPTURE_BAR_HEIGHT, size.width,
                                  size.height - CAPTURE_BAR_HEIGHT)];
    CGFloat middle = CAPTURE_BAR_HEIGHT / 2.0;
    CGFloat left = floor((size.width - CAPTURE_RECORD_DIAMETER) / 2.0);
    [_recordButton setFrame:NSMakeRect(left, METRICS_SPACE_16,
                                       CAPTURE_RECORD_DIAMETER, CAPTURE_RECORD_DIAMETER)];
    [_options setFrame:NSMakeRect(left + CAPTURE_RECORD_DIAMETER + METRICS_SPACE_8,
                                  floor(middle - METRICS_BUTTON_HEIGHT / 2.0),
                                  CAPTURE_ARROW_WIDTH, METRICS_BUTTON_HEIGHT)];
    [_time setFrame:NSMakeRect(METRICS_SPACE_16, floor(middle - METRICS_BUTTON_HEIGHT / 2.0),
                               CAPTURE_TIME_WIDTH, METRICS_BUTTON_HEIGHT)];
    [_volume setFrame:NSMakeRect(size.width - METRICS_SPACE_16 - CAPTURE_VOLUME_WIDTH,
                                 floor(middle - METRICS_BUTTON_HEIGHT / 2.0),
                                 CAPTURE_VOLUME_WIDTH, METRICS_BUTTON_HEIGHT)];
    [_session setPreviewSize:[_preview convertSize:[_preview bounds].size toView:nil]];
}

- (BOOL)show
{
    ASSIGN(_cameras, [CaptureDevices cameras]);
    ASSIGN(_microphones, [CaptureDevices microphones]);
    if ([_cameras count] == 0) {
        NSRunAlertPanel(NSLocalizedString(@"No Camera", @""),
            NSLocalizedString(@"Connect a camera or a capture device and try again.", @""),
            NSLocalizedString(@"OK", @""), nil, nil);
        return NO;
    }
    [self chooseDevices];
    [self createWindow];
    [self rebuildOptions];
    [self updateControls];
    [_window makeKeyAndOrderFront:nil];
    if (![self startSession]) {
        [_window orderOut:nil];
        return NO;
    }
    return YES;
}

- (BOOL)startSession
{
    [_session setDelegate:nil];
    [_session stop];
    [_session release];
    [_preview clear];
    _session = [[CaptureSession alloc] initWithCamera:_camera microphone:_microphone];
    [_session setDelegate:self];
    [_session setPreviewSize:[_preview convertSize:[_preview bounds].size toView:nil]];
    [_session setMonitorVolume:(float)[_volume doubleValue]];
    NSError *error = nil;
    if (![_session start:&error]) {
        NSRunAlertPanel(NSLocalizedString(@"Cannot Show the Camera", @""), @"%@",
                        NSLocalizedString(@"OK", @""), nil, nil, [error localizedDescription]);
        return NO;
    }
    return YES;
}

#pragma mark - The menu beside the record button

- (NSMenuItem *)addOption:(NSString *)title action:(SEL)action
                   object:(id)object checked:(BOOL)checked
{
    NSMenu *menu = [_options menu];
    NSMenuItem *item = (NSMenuItem *)[menu addItemWithTitle:title action:action keyEquivalent:@""];
    [item setTarget:self];
    [item setRepresentedObject:object];
    [item setState:checked ? NSOnState : NSOffState];
    return item;
}

- (void)addHeading:(NSString *)title
{
    [[self addOption:title action:NULL object:nil checked:NO] setEnabled:NO];
}

- (void)rebuildOptions
{
    [_options removeAllItems];
    // The title of a pull-down button is its first item
    [_options addItemWithTitle:@""];
    [self addHeading:NSLocalizedString(@"Camera", @"")];
    for (CaptureDevice *camera in _cameras) {
        [self addOption:[camera name] action:@selector(chooseCamera:) object:camera
                checked:camera == _camera];
    }
    [[_options menu] addItem:[NSMenuItem separatorItem]];
    [self addHeading:NSLocalizedString(@"Microphone", @"")];
    [self addOption:NSLocalizedString(@"None", @"") action:@selector(chooseMicrophone:)
             object:nil checked:_microphone == nil];
    for (CaptureDevice *microphone in _microphones) {
        [self addOption:[microphone name] action:@selector(chooseMicrophone:) object:microphone
                checked:microphone == _microphone];
    }
    [[_options menu] addItem:[NSMenuItem separatorItem]];
    [self addHeading:NSLocalizedString(@"Quality", @"")];
    NSMenuItem *high = [self addOption:NSLocalizedString(@"High", @"")
                                action:@selector(chooseQuality:) object:@(CaptureQualityHigh)
                               checked:_quality == CaptureQualityHigh];
    [high setEnabled:[CaptureRecorder canRecordHighQuality]];
    [self addOption:NSLocalizedString(@"Maximum", @"") action:@selector(chooseQuality:)
             object:@(CaptureQualityMaximum) checked:_quality == CaptureQualityMaximum];
}

- (void)chooseCamera:(NSMenuItem *)sender
{
    CaptureDevice *camera = [sender representedObject];
    if (camera != _camera) {
        ASSIGN(_camera, camera);
        [[NSUserDefaults standardUserDefaults] setObject:[camera name] forKey:CaptureDefaultsCamera];
        CaptureDevice *own = [CaptureDevices microphoneForCamera:camera from:_microphones];
        if (own) {
            ASSIGN(_microphone, own);
        }
        [self startSession];
    }
    [self rebuildOptions];
}

- (void)chooseMicrophone:(NSMenuItem *)sender
{
    ASSIGN(_microphone, [sender representedObject]);
    [[NSUserDefaults standardUserDefaults] setObject:_microphone ? [_microphone name] : @""
                                              forKey:CaptureDefaultsMicrophone];
    [self startSession];
    [self rebuildOptions];
}

- (void)chooseQuality:(NSMenuItem *)sender
{
    _quality = (CaptureQuality)[[sender representedObject] intValue];
    [[NSUserDefaults standardUserDefaults] setInteger:_quality forKey:CaptureDefaultsQuality];
    [self rebuildOptions];
}

- (void)volumeChanged:(id)sender
{
    [[NSUserDefaults standardUserDefaults] setDouble:[_volume doubleValue]
                                              forKey:CaptureDefaultsVolume];
    [_session setMonitorVolume:(float)[_volume doubleValue]];
}

#pragma mark - Recording

- (void)updateControls
{
    BOOL recording = [_session isRecording];
    [_recordButton setImage:recordImage(recording)];
    [_recordButton setToolTip:recording ? NSLocalizedString(@"Stop Recording", @"")
                                        : NSLocalizedString(@"Record", @"")];
    // Devices and quality are fixed for the length of a movie
    [_options setEnabled:!recording];
    int seconds = (int)[_session recordedDuration];
    [_time setStringValue:[NSString stringWithFormat:@"%02d:%02d:%02d",
        seconds / 3600, seconds / 60 % 60, seconds % 60]];
}

- (void)tick:(NSTimer *)timer
{
    [self updateControls];
}

- (void)toggleRecording:(id)sender
{
    if ([_session isRecording]) {
        [_window performClose:nil];
        return;
    }
    NSString *folder = [NSHomeDirectory() stringByAppendingPathComponent:@"Movies"];
    NSError *error = nil;
    if (![[NSFileManager defaultManager] createDirectoryAtPath:folder
            withIntermediateDirectories:YES attributes:nil error:&error]
        || ![_session startRecordingToPath:
                [[self class] moviePathInFolder:folder
                                           name:NSLocalizedString(@"Movie Recording", @"")]
                                   quality:_quality error:&error]) {
        NSRunAlertPanel(NSLocalizedString(@"Cannot Record", @""), @"%@",
                        NSLocalizedString(@"OK", @""), nil, nil, [error localizedDescription]);
        return;
    }
    _timer = [NSTimer scheduledTimerWithTimeInterval:0.25 target:self selector:@selector(tick:)
                                            userInfo:nil repeats:YES];
    [self updateControls];
}

// Ends the timer and the recording; the movie, if any, is kept in _movie
- (void)finishRecording
{
    [_timer invalidate];
    _timer = nil;
    if ([_session isRecording]) {
        ASSIGN(_movie, [_session stopRecording]);
        if (!_movie) {
            NSRunAlertPanel(NSLocalizedString(@"Cannot Record", @""),
                NSLocalizedString(@"The movie could not be written. The disk may be full.", @""),
                NSLocalizedString(@"OK", @""), nil, nil);
        }
    }
}

- (void)stopForTermination
{
    [self finishRecording];
    [_session setDelegate:nil];
    [_session stop];
}

#pragma mark - CaptureSessionDelegate

- (void)captureSession:(CaptureSession *)session
          didReadFrame:(NSData *)rgba width:(int)width height:(int)height
{
    [_preview setFrameData:rgba width:width height:height];
}

- (void)captureSession:(CaptureSession *)session didFail:(NSString *)reason
{
    [self finishRecording];
    NSRunAlertPanel(NSLocalizedString(@"Capture Stopped", @""), @"%@",
                    NSLocalizedString(@"OK", @""), nil, nil, reason);
    [_window performClose:nil];
}

#pragma mark - Window

- (void)windowDidResize:(NSNotification *)notification
{
    [self layout];
}

- (void)windowWillClose:(NSNotification *)notification
{
    if (_closed) {
        return;
    }
    _closed = YES;
    [self stopForTermination];
    // The delegate releases us; the window is still closing
    [[self retain] autorelease];
    [_delegate captureWindowDidClose:self movie:_movie];
}

@end
