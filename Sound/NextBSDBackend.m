/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NextBSDBackend.h"
#import "NextBSDAudio.h"
#import "SoundAudiod.h"

#include <sys/types.h>
#include <sys/sysctl.h>
#include <fcntl.h>
#include <math.h>
#include <string.h>
#include <unistd.h>

// audiod rewrites this after every change of output or input; it is absent
// while audiod runs no mixer (no sound device at all)
static NSString *const NextBSDAudiodRoutePath = @"/var/run/audiod.plist";

// Asks SettingsHelper for the change in a process of its own, which keeps
// NextBSD's Mach libraries and their libdispatch out of the settings app
// (NextBSDSoundDevice.c). The makefile says where it is installed.
static NSString *const NextBSDSoundDeviceTool = @SOUND_DEVICE_TOOL;

@interface OSSBackend (NextBSDBackendInherited)
- (void)playVolumeFeedback;
@end

@implementation NextBSDBackend

+ (BOOL)isNextBSD
{
    char type[32];
    size_t length = sizeof(type);

    // uname can be told to lie by a compatibility layer; kern.ostype cannot
    if (sysctlbyname("kern.ostype", type, &length, NULL, 0) != 0) {
        return NO;
    }
    return strcmp(type, "NextBSD") == 0;
}

- (NSString *)backendName
{
    return @"NextBSD";
}

- (BOOL)isAvailable
{
    return [NextBSDBackend isNextBSD];
}

// A userspace device (a virtual_oss) has no unit and no kernel mixer.
- (BOOL)isVirtualDevice:(AudioDevice *)device
{
    return device.cardIndex < 0;
}

#pragma mark - Mixer

- (BOOL)openMixerForUnit:(int)unit
{
    [self closeMixer];
    if (unit < 0) {
        return NO;
    }
    // /dev/mixer follows hw.snd.default_unit, which audiod moves on its own
    // schedule, so the device's own mixer is opened by its unit
    NSString *path = [NSString stringWithFormat:@"/dev/mixer%d", unit];
    mixerFd = open([path fileSystemRepresentation], O_RDWR);
    if (mixerFd < 0) {
        NSDebugLLog(@"gwcomp", @"NextBSDBackend: cannot open %@", path);
        return NO;
    }
    return YES;
}

#pragma mark - Devices

- (AudioDevice *)deviceFrom:(const SoundAudiodDevice *)d
                  direction:(AudioDeviceDirection)direction
{
    AudioDevice *device = [[[AudioDevice alloc] init] autorelease];
    NSString *desc = [NSString stringWithUTF8String:d->desc];
    NSString *ident = [NSString stringWithUTF8String:d->ident];
    BOOL output = direction == AudioDeviceDirectionOutput;

    // audiod's name is what SettingsHelper takes and audiod reports
    device.identifier = [NSString stringWithUTF8String:d->name];
    device.name = device.identifier;
    device.stableDeviceId = ident;
    device.cardName = desc;
    device.cardIndex = d->unit;
    device.deviceIndex = 0;
    device.direction = direction;
    device.state = AudioDeviceStateAvailable;
    device.isDefault = NO;
    if (d->userspace) {
        if (d->bluetooth) {
            device.displayName = desc;
            device.type = AudioDeviceTypeBluetooth;
        } else {
            // every virtual_oss calls itself "virtual_oss device": its node
            // tells them apart
            device.displayName = [NSString stringWithFormat:@"%@ (%@)", desc, ident];
            device.type = AudioDeviceTypeVirtual;
        }
        NSString *ctl = [NSString stringWithFormat:@"/dev/%@.ctl", ident];
        if (access([ctl fileSystemRepresentation], R_OK | W_OK) == 0) {
            device.mixerName = ctl;
        }
    } else {
        device.displayName = device.identifier;
        device.type = output ? [self guessDeviceType:ident description:desc]
                             : AudioDeviceTypeBuiltInMicrophone;
    }

    AudioControl *control = [[AudioControl alloc] init];
    control.identifier = output ? @"volume" : @"input";
    control.name = output ? @"Volume" : @"Input";
    control.hasMuteControl = YES;
    device.volumeControl = control;
    [control release];
    return device;
}

// What scutil prints for commands given on its standard input; scutil
// reads the dynamic store bluetoothd publishes to, without bringing the
// system's CoreFoundation into this process.
- (NSString *)scutil:(NSString *)commands
{
    NSTask *task = [[[NSTask alloc] init] autorelease];
    NSPipe *input = [NSPipe pipe];
    NSPipe *output = [NSPipe pipe];

    [task setLaunchPath:@"/usr/sbin/scutil"];
    [task setStandardInput:input];
    [task setStandardOutput:output];
    [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    @try {
        [task launch];
    } @catch (NSException *e) {
        [self reportErrorWithMessage:
            [NSString stringWithFormat:@"Cannot run scutil: %@", [e reason]]];
        return nil;
    }
    [[input fileHandleForWriting] writeData:[commands dataUsingEncoding:NSUTF8StringEncoding]];
    [[input fileHandleForWriting] closeFile];
    NSData *data = [[output fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    return [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
}

// The headsets bluetoothd plays to, read as audiod reads them, so that
// they get the names audiod gives them.
- (int)readHeadsets:(SoundAudiodHeadset *)headsets max:(int)max
{
    NSString *list = [self scutil:@"list State:/Bluetooth/Device/[^/]+/Audio\n"];
    int count = 0;

    for (NSString *line in [list componentsSeparatedByString:@"\n"]) {
        NSRange equals = [line rangeOfString:@" = State:/"];
        if (equals.location == NSNotFound || count >= max) {
            continue;
        }
        NSString *audioKey = [line substringFromIndex:equals.location + 3];
        NSString *deviceKey = [audioKey stringByDeletingLastPathComponent];
        const char *audio = [[self scutil:
            [NSString stringWithFormat:@"show %@\n", audioKey]] UTF8String];
        const char *dev = [[self scutil:
            [NSString stringWithFormat:@"show %@\n", deviceKey]] UTF8String];
        SoundAudiodHeadset *h = &headsets[count];
        char value[64];

        if (audio == NULL || dev == NULL) {
            continue;
        }
        memset(h, 0, sizeof(*h));
        if (!SoundAudiodScutilValue(audio, "Active", value, sizeof(value))
            || strcmp(value, "TRUE") != 0
            || !SoundAudiodScutilValue(audio, "Role", value, sizeof(value))
            || strcmp(value, "Source") != 0
            || !SoundAudiodScutilValue(audio, "Node", h->node, sizeof(h->node))
            || strncmp(h->node, "dsp.bt", 6) != 0) {
            continue;
        }
        h->handsfree = SoundAudiodScutilValue(audio, "HandsFree", value, sizeof(value))
            && strcmp(value, "TRUE") == 0;
        (void)SoundAudiodScutilValue(dev, "Address", h->address, sizeof(h->address));
        if (!SoundAudiodScutilValue(dev, "Name", h->name, sizeof(h->name))
            || h->name[0] == '\0') {
            // audiod's name for a headset that has none
            strlcpy(h->name, "Bluetooth Headphones", sizeof(h->name));
        }
        count++;
    }
    return count;
}

// An HDMI port is a sound device whether or not a display is plugged in;
// the driver says in dev.pcm.<unit>.connected whether one that takes sound
// is there (nextbsd-kernel-extensions-graphics#139), and an empty port is
// not offered. Devices without the node (USB, Bluetooth) are always there.
- (BOOL)hasSinkConnected:(const SoundAudiodDevice *)d
{
    if (d->unit < 0) {
        return YES;
    }
    char name[48];
    int connected = 1;
    size_t length = sizeof(connected);
    snprintf(name, sizeof(name), "dev.pcm.%d.connected", d->unit);
    if (sysctlbyname(name, &connected, &length, NULL, 0) != 0) {
        return YES;
    }
    return connected != 0;
}

- (void)parseSndstat
{
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:@"/dev/sndstat"];
    if (fh == nil) {
        [self reportErrorWithMessage:@"Cannot read /dev/sndstat, the list of sound devices."];
        return;
    }
    NSMutableData *text = [[[fh readDataToEndOfFile] mutableCopy] autorelease];
    [fh closeFile];
    [text appendBytes:"" length:1];

    SoundAudiodHeadset headsets[SoundAudiodMaxDevices];
    int nheadsets = [self readHeadsets:headsets max:SoundAudiodMaxDevices];
    SoundAudiodDevice devices[SoundAudiodMaxDevices];
    int count = SoundAudiodParseSndstat([text bytes], headsets, nheadsets,
                                        devices, SoundAudiodMaxDevices);
    for (int i = 0; i < count; i++) {
        if (devices[i].play && [self hasSinkConnected:&devices[i]]) {
            [cachedOutputDevices addObject:
                [self deviceFrom:&devices[i] direction:AudioDeviceDirectionOutput]];
        }
        if (devices[i].record) {
            [cachedInputDevices addObject:
                [self deviceFrom:&devices[i] direction:AudioDeviceDirectionInput]];
        }
    }
}

- (AudioDevice *)markDefaultIn:(NSArray *)devices
                      matching:(BOOL (^)(AudioDevice *))isDefault
{
    AudioDevice *found = nil;
    for (AudioDevice *device in devices) {
        device.isDefault = found == nil && isDefault(device);
        if (device.isDefault) {
            found = device;
        }
    }
    return found;
}

- (void)enumerateDevices
{
    [cachedOutputDevices removeAllObjects];
    [cachedInputDevices removeAllObjects];
    [defaultOutput release];
    defaultOutput = nil;
    [defaultInput release];
    defaultInput = nil;

    [self parseSndstat];

    NSDictionary *route = [NSDictionary dictionaryWithContentsOfFile:NextBSDAudiodRoutePath];
    if (route != nil) {
        NSString *output = [route objectForKey:@"Output"];
        NSString *input = [route objectForKey:@"Input"];
        defaultOutput = [[self markDefaultIn:cachedOutputDevices matching:^BOOL(AudioDevice *d) {
            return [d.identifier isEqualToString:output];
        }] retain];
        defaultInput = [[self markDefaultIn:cachedInputDevices matching:^BOOL(AudioDevice *d) {
            return [d.identifier isEqualToString:input];
        }] retain];
    } else {
        // no mixer: /dev/dsp is the kernel's, which follows its default unit
        int unit = [self getDefaultUnit];
        defaultOutput = [[self markDefaultIn:cachedOutputDevices matching:^BOOL(AudioDevice *d) {
            return d.cardIndex >= 0 && d.cardIndex == unit;
        }] retain];
        defaultInput = [[self markDefaultIn:cachedInputDevices matching:^BOOL(AudioDevice *d) {
            return d.cardIndex >= 0 && d.cardIndex == unit;
        }] retain];
    }

    defaultUnit = defaultOutput ? defaultOutput.cardIndex : -1;
    [self openMixerForUnit:defaultUnit];
    for (AudioDevice *device in cachedOutputDevices) {
        device.volumeControl.value = [self volumeForDevice:device];
    }
}

// audiod keeps the choice (SettingsHelper writes its preferences), and a
// choice made elsewhere must not be undone by opening the pane
- (BOOL)restoresSavedDefaultDevices
{
    return NO;
}

- (BOOL)chooseDevice:(AudioDevice *)device output:(BOOL)output
{
    if (device == nil) {
        return NO;
    }
    AudioDevice *current = output ? defaultOutput : defaultInput;
    if ([current.identifier isEqualToString:device.identifier]) {
        return YES;
    }

    NSString *what = output ? @"sound output" : @"sound input";
    NSString *problem = nil;
    NSTask *task = [[[NSTask alloc] init] autorelease];
    [task setLaunchPath:NextBSDSoundDeviceTool];
    [task setArguments:@[output ? @"output" : @"input", device.identifier]];
    @try {
        [task launch];
        [task waitUntilExit];
        int status = [task terminationStatus];
        if ([task terminationReason] != NSTaskTerminationReasonExit) {
            problem = [NSString stringWithFormat:@"%@ was ended by a signal",
                NextBSDSoundDeviceTool];
        } else if (status != 0) {
            problem = [NSString stringWithUTF8String:NextBSDAudioStatusString(status)];
        }
    } @catch (NSException *e) {
        problem = [NSString stringWithFormat:@"cannot run %@: %@",
            NextBSDSoundDeviceTool, [e reason]];
    }
    if (problem != nil) {
        [self reportErrorWithMessage:
            [NSString stringWithFormat:@"Could not use \"%@\" for %@: %@.",
                device.displayName, what, problem]];
        // Nothing changed, so the lists are only shown again and select the
        // device audiod really uses. Enumerating anew here would replace
        // them on this thread while the pane's queue may still use them.
        SEL update = output ? @selector(soundBackend:didUpdateOutputDevices:)
                            : @selector(soundBackend:didUpdateInputDevices:);
        if ([delegate respondsToSelector:update]) {
            if (output) {
                [delegate soundBackend:self didUpdateOutputDevices:cachedOutputDevices];
            } else {
                [delegate soundBackend:self didUpdateInputDevices:cachedInputDevices];
            }
        }
        return NO;
    }

    NSArray *devices = output ? cachedOutputDevices : cachedInputDevices;
    AudioDevice *chosen = [self markDefaultIn:devices matching:^BOOL(AudioDevice *d) {
        return [d.identifier isEqualToString:device.identifier];
    }];
    if (output) {
        [defaultOutput release];
        defaultOutput = [chosen retain];
        defaultUnit = chosen ? chosen.cardIndex : -1;
        [self openMixerForUnit:defaultUnit];
    } else {
        [defaultInput release];
        defaultInput = [chosen retain];
    }
    [self savePreferences];
    return YES;
}

- (BOOL)setDefaultOutputDevice:(AudioDevice *)device
{
    return [self chooseDevice:device output:YES];
}

- (BOOL)setDefaultInputDevice:(AudioDevice *)device
{
    return [self chooseDevice:device output:NO];
}

// audiod moves programs' sound while they keep playing, so the choice made
// by -setDefault...Device: is already the switch; asking SettingsHelper
// again after a refusal would only report the refusal twice
- (BOOL)forceImmediateOutputDeviceSwitch:(AudioDevice *)device
{
    return device != nil && [defaultOutput.identifier isEqualToString:device.identifier];
}

- (BOOL)forceImmediateInputDeviceSwitch:(AudioDevice *)device
{
    return device != nil && [defaultInput.identifier isEqualToString:device.identifier];
}

#pragma mark - Userspace device volume

- (BOOL)readVirtual:(AudioDevice *)device output:(BOOL)output
             volume:(int *)volume muted:(int *)muted
{
    if (device.mixerName == nil) {
        return NO;
    }
    return NextBSDAudioVirtualGet([device.mixerName fileSystemRepresentation],
                                  output, volume, muted) == 0;
}

- (BOOL)setVirtual:(AudioDevice *)device output:(BOOL)output volume:(float)volume
{
    if (device.mixerName == nil) {
        return NO;
    }
    int percent = (int)lrintf((volume < 0.0 ? 0.0 : (volume > 1.0 ? 1.0 : volume)) * 100);
    if (NextBSDAudioVirtualSetVolume([device.mixerName fileSystemRepresentation],
                                     output, percent) != 0) {
        return NO;
    }
    int now = 0, muted = 0;
    if ([self readVirtual:device output:output volume:&now muted:&muted]) {
        device.volumeControl.value = now / 100.0;
    }
    return YES;
}

- (BOOL)setVirtual:(AudioDevice *)device output:(BOOL)output muted:(BOOL)muted
{
    if (device.mixerName == nil) {
        return NO;
    }
    if (NextBSDAudioVirtualSetMuted([device.mixerName fileSystemRepresentation],
                                    output, muted) != 0) {
        return NO;
    }
    device.volumeControl.isMuted = muted;
    return YES;
}

#pragma mark - Output volume

- (float)outputVolume
{
    if (defaultOutput == nil || ![self isVirtualDevice:defaultOutput]) {
        return [super outputVolume];
    }
    int volume = 0, muted = 0;
    return [self readVirtual:defaultOutput output:YES volume:&volume muted:&muted]
        ? volume / 100.0 : 0.0;
}

- (BOOL)setOutputVolume:(float)volume
{
    if (defaultOutput == nil || ![self isVirtualDevice:defaultOutput]) {
        return [super setOutputVolume:volume];
    }
    BOOL success = [self setVirtual:defaultOutput output:YES volume:volume];
    if (success && playVolumeChangeFeedback) {
        [self playVolumeFeedback];
    }
    return success;
}

- (BOOL)isOutputMuted
{
    if (defaultOutput == nil || ![self isVirtualDevice:defaultOutput]) {
        return [super isOutputMuted];
    }
    int volume = 0, muted = 0;
    return [self readVirtual:defaultOutput output:YES volume:&volume muted:&muted]
        && muted;
}

- (BOOL)setOutputMuted:(BOOL)muted
{
    if (defaultOutput == nil || ![self isVirtualDevice:defaultOutput]) {
        return [super setOutputMuted:muted];
    }
    return [self setVirtual:defaultOutput output:YES muted:muted];
}

// a virtual_oss's gain is one for all channels, so it has no balance
- (float)outputBalance
{
    if (defaultOutput != nil && [self isVirtualDevice:defaultOutput]) {
        return 0.5;
    }
    return [super outputBalance];
}

- (BOOL)setOutputBalance:(float)balance
{
    if (defaultOutput != nil && [self isVirtualDevice:defaultOutput]) {
        return NO;
    }
    return [super setOutputBalance:balance];
}

#pragma mark - Input volume

- (float)inputVolume
{
    if (defaultInput == nil || ![self isVirtualDevice:defaultInput]) {
        return [super inputVolume];
    }
    int volume = 0, muted = 0;
    return [self readVirtual:defaultInput output:NO volume:&volume muted:&muted]
        ? volume / 100.0 : 0.0;
}

- (BOOL)setInputVolume:(float)volume
{
    if (defaultInput == nil || ![self isVirtualDevice:defaultInput]) {
        return [super setInputVolume:volume];
    }
    return [self setVirtual:defaultInput output:NO volume:volume];
}

- (BOOL)isInputMuted
{
    if (defaultInput == nil || ![self isVirtualDevice:defaultInput]) {
        return [super isInputMuted];
    }
    int volume = 0, muted = 0;
    return [self readVirtual:defaultInput output:NO volume:&volume muted:&muted]
        && muted;
}

- (BOOL)setInputMuted:(BOOL)muted
{
    if (defaultInput == nil || ![self isVirtualDevice:defaultInput]) {
        return [super setInputMuted:muted];
    }
    return [self setVirtual:defaultInput output:NO muted:muted];
}

#pragma mark - Device volume

- (float)volumeForDevice:(AudioDevice *)device
{
    if (device == nil || ![self isVirtualDevice:device]) {
        return [super volumeForDevice:device];
    }
    int volume = 0, muted = 0;
    BOOL output = device.direction == AudioDeviceDirectionOutput;
    return [self readVirtual:device output:output volume:&volume muted:&muted]
        ? volume / 100.0 : 0.0;
}

- (BOOL)setVolume:(float)volume forDevice:(AudioDevice *)device
{
    if (device == nil || ![self isVirtualDevice:device]) {
        return [super setVolume:volume forDevice:device];
    }
    return [self setVirtual:device
                     output:device.direction == AudioDeviceDirectionOutput
                     volume:volume];
}

- (BOOL)isMutedForDevice:(AudioDevice *)device
{
    if (device == nil || ![self isVirtualDevice:device]) {
        return [super isMutedForDevice:device];
    }
    int volume = 0, muted = 0;
    BOOL output = device.direction == AudioDeviceDirectionOutput;
    return [self readVirtual:device output:output volume:&volume muted:&muted]
        && muted;
}

- (BOOL)setMuted:(BOOL)muted forDevice:(AudioDevice *)device
{
    if (device == nil || ![self isVirtualDevice:device]) {
        return [super setMuted:muted forDevice:device];
    }
    return [self setVirtual:device
                     output:device.direction == AudioDeviceDirectionOutput
                      muted:muted];
}

#pragma mark - Alerts

// /dev/dsp is audiod's mixer, which plays to the chosen output; a device's
// own node would bypass it and fail while the mixer holds the device
- (BOOL)playSoundFile:(NSString *)path onUnit:(int)unit
{
    return [super playSoundFile:path onUnit:0];
}

@end
