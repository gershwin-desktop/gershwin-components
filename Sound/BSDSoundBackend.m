/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BSDSoundBackend.h"
#import "SoundBalance.h"
#import "SoundControls.h"
#import "WavScale.h"
#import <AppKit/AppKit.h>

#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#ifdef __NetBSD__
static NSString *const PlayerPath = @"/usr/bin/audioplay";
#else
static NSString *const PlayerPath = @"/usr/bin/aucat";
#endif
static const float VolumeWithoutMemory = 0.5f;

enum { Playing, Recording };

static const char *const NodeNames[] = { "output", "input" };

#pragma mark - Changes, decided on a fresh reading of the controls

typedef struct {
    const char *node;
    float volume;
    float balance;      // used only when the volume is not silent already
    BOOL keepBalance;
    BOOL muted;
    const char *device;
} Change;

/* SoundBalance counts in percent; a level keeps its full precision. */
static void LevelsForBalance(float volume, float balance, float *left, float *right)
{
    int l, r;

    SoundLevelsForBalance(100, balance, &l, &r);
    *left = volume * (float)l / 100.0f;
    *right = volume * (float)r / 100.0f;
}

static float BalanceOfLevels(float left, float right)
{
    float louder = MAX(left, right);

    if (louder <= 0.0f) {
        return 0.5f;
    }
    return SoundBalanceOfLevels((int)(left / louder * 100.0f + 0.5f),
                                (int)(right / louder * 100.0f + 0.5f));
}

static int DecideVolume(const SoundControl *c, int count, void *arg,
                        unsigned int *addr, unsigned int *value)
{
    Change *change = arg;
    float left, right;

    if (SoundControlsLevels(c, count, change->node, &left, &right) == 2
        && change->keepBalance && (left > 0.0f || right > 0.0f)) {
        change->balance = BalanceOfLevels(left, right);
    }
    LevelsForBalance(change->volume, change->balance, &left, &right);
    return SoundControlsSetLevels(c, count, change->node, left, right, addr, value);
}

static int DecideBalance(const SoundControl *c, int count, void *arg,
                         unsigned int *addr, unsigned int *value)
{
    Change *change = arg;
    float left, right;

    if (SoundControlsLevels(c, count, change->node, &left, &right) != 2) {
        return 0;
    }
    // the louder channel is the volume, which the balance keeps
    LevelsForBalance(MAX(left, right), change->balance, &left, &right);
    return SoundControlsSetLevels(c, count, change->node, left, right, addr, value);
}

static int DecideMute(const SoundControl *c, int count, void *arg,
                      unsigned int *addr, unsigned int *value)
{
    Change *change = arg;

    return SoundControlsSetMuted(c, count, change->node, change->muted, addr, value);
}

static int DecideDevice(const SoundControl *c, int count, void *arg,
                        unsigned int *addr, unsigned int *value)
{
    Change *change = arg;

    return SoundControlsSetDevice(c, count, change->device, addr, value);
}

@implementation BSDSoundBackend

@synthesize delegate;

#pragma mark - Initialization

- (id)init
{
    self = [super init];
    if (self) {
        alertVolumeValue = 1.0f;
        playUIEffects = YES;
        playVolumeChangeFeedback = YES;
        outputBalanceValue = 0.5f;
        volumeBeforeMute[Playing] = VolumeWithoutMemory;
        volumeBeforeMute[Recording] = VolumeWithoutMemory;
        defaultsFilePath = [[NSHomeDirectory() stringByAppendingPathComponent:
                             @".config/gershwin/sound-defaults.plist"] retain];

        [self enumerateDevices];
        [self loadAlertSounds];
        [self loadPreferences];
    }
    return self;
}

- (void)dealloc
{
    [cachedOutputDevices release];
    [cachedInputDevices release];
    [cachedAlertSounds release];
    [currentAlert release];
    [defaultsFilePath release];
    [super dealloc];
}

#pragma mark - Identification

- (NSString *)backendName
{
#ifdef __NetBSD__
    return @"NetBSD audio";
#else
    return @"sndio";
#endif
}

- (NSString *)backendVersion
{
    return @"1.0";
}

// Not every device has a volume (HDMI often has none), so that is no sign.
- (BOOL)isAvailable
{
    SoundControl c[SOUND_CONTROLS_MAX];
    SoundControlsDevice device;
    int count = SoundControlsRead(c, SOUND_CONTROLS_MAX);

    return SoundControlsDevices(c, count, &device, 1) > 0;
}

#pragma mark - Devices

- (AudioDevice *)deviceFrom:(const SoundControlsDevice *)d
                  direction:(AudioDeviceDirection)direction
             kernelMessages:(const char *)messages
{
    AudioDevice *device = [[[AudioDevice alloc] init] autorelease];
    BOOL output = direction == AudioDeviceDirectionOutput;
    char hardware[128];
    NSString *description = nil;

    if (messages != NULL
        && SoundHardwareName(messages, d->name, hardware, sizeof(hardware))) {
        description = [NSString stringWithUTF8String:hardware];
    }
    if (description == nil && d->name[0] != '\0') {
        description = [NSString stringWithUTF8String:d->name];
    }
    // the choice begins with a number given in the order the hardware was
    // found in, so the name goes with it to tell whether a saved choice is
    // still the same device
    NSString *choice = [NSString stringWithUTF8String:d->choice];
    device.identifier = [NSString stringWithFormat:@"%@: %@", choice, description ?: @""];
    device.stableDeviceId = device.identifier;
    device.name = choice;
    device.cardName = description;
    device.displayName = description ?: [NSString stringWithFormat:@"Audio Device %@", choice];
    device.cardIndex = atoi(d->choice);
    device.deviceIndex = 0;
    device.direction = direction;
    device.state = AudioDeviceStateAvailable;
    device.isDefault = d->inUse != 0;
    device.type = output ? AudioDeviceTypeBuiltInSpeaker : AudioDeviceTypeBuiltInMicrophone;
    if (strncmp(d->name, "uaudio", 6) == 0) {
        device.type = AudioDeviceTypeUSBAudio;
    } else if (strstr(d->name, " HDMI") != NULL) {
        device.type = AudioDeviceTypeHDMI;
    } else if (strstr(d->name, " DP") != NULL) {
        device.type = AudioDeviceTypeDisplayPort;
    } else if (strstr(d->name, " DIG") != NULL) {
        device.type = AudioDeviceTypeSPDIF;
    }

    AudioControl *control = [[AudioControl alloc] init];
    control.identifier = output ? @"output" : @"input";
    control.name = output ? @"Output" : @"Input";
    control.hasMuteControl = YES;
    device.volumeControl = control;
    [control release];
    return device;
}

- (void)enumerateDevices
{
    SoundControl c[SOUND_CONTROLS_MAX];
    SoundControlsDevice devices[SOUND_CONTROLS_MAX];
    int count = SoundControlsRead(c, SOUND_CONTROLS_MAX);
    float left, right;
    BOOL canRecord = SoundControlsLevels(c, count, NodeNames[Recording], &left, &right) > 0;
    int found = SoundControlsDevices(c, count, devices, SOUND_CONTROLS_MAX);
    NSCountedSet *names = [NSCountedSet set];

    NSMutableArray *outputs = [NSMutableArray array];
    NSMutableArray *inputs = [NSMutableArray array];

    char *messages = SoundKernelMessages();
    for (int i = 0; i < found; i++) {
        AudioDevice *device = [self deviceFrom:&devices[i] direction:AudioDeviceDirectionOutput
                             kernelMessages:messages];
        [names addObject:device.displayName];
        [outputs addObject:device];
        // Recording follows the device in use. Listing the others as inputs
        // would offer a choice that also moves the output, and one without
        // an input volume records nothing.
        if (devices[i].inUse && canRecord && [inputs count] == 0) {
            [inputs addObject:[self deviceFrom:&devices[i]
                                     direction:AudioDeviceDirectionInput
                                kernelMessages:messages]];
        }
    }
    free(messages);
    // two of a kind: the number tells them apart
    for (AudioDevice *device in [outputs arrayByAddingObjectsFromArray:inputs]) {
        if ([names countForObject:device.displayName] > 1) {
            device.displayName = [NSString stringWithFormat:@"%@ (%@)", device.displayName, device.name];
        }
    }
    @synchronized (self) {
        ASSIGNCOPY(cachedOutputDevices, outputs);
        ASSIGNCOPY(cachedInputDevices, inputs);
    }
}

- (AudioDevice *)deviceInUse:(NSArray *)devices
{
    for (AudioDevice *device in devices) {
        if (device.isDefault) {
            return device;
        }
    }
    return nil;
}

- (AudioDevice *)deviceWithIdentifier:(NSString *)identifier in:(NSArray *)devices
{
    for (AudioDevice *device in devices) {
        if ([device.identifier isEqualToString:identifier]) {
            return device;
        }
    }
    return nil;
}

- (BOOL)isInUse:(AudioDevice *)device
{
    return device != nil
        && [[self deviceInUse:[self outputDevices]].identifier isEqualToString:device.identifier];
}

- (BOOL)useDevice:(AudioDevice *)device
{
    if (device == nil) {
        return NO;
    }
    if ([self isInUse:device]) {
        return YES;
    }
    Change change = { .device = [device.name UTF8String] };
    if (SoundControlsChange(DecideDevice, &change) != 0) {
        return NO;
    }
    // sndiod says no by staying with the device it has
    [self enumerateDevices];
    return [self isInUse:device];
}

- (NSArray *)outputDevices
{
    @synchronized (self) {
        return [[cachedOutputDevices retain] autorelease];
    }
}

- (AudioDevice *)defaultOutputDevice
{
    return [self deviceInUse:[self outputDevices]];
}

- (BOOL)setDefaultOutputDevice:(AudioDevice *)device
{
    BOOL success = [self useDevice:device];

    if (success) {
        [self savePreferences];
    }
    return success;
}

- (AudioDevice *)outputDeviceWithIdentifier:(NSString *)identifier
{
    return [self deviceWithIdentifier:identifier in:[self outputDevices]];
}

- (BOOL)forceImmediateOutputDeviceSwitch:(AudioDevice *)device
{
    // OpenBSD moves the sound of running programs along; on NetBSD they
    // stay where they are until they open the device again
    return [self setDefaultOutputDevice:device];
}

- (NSArray *)inputDevices
{
    @synchronized (self) {
        return [[cachedInputDevices retain] autorelease];
    }
}

- (AudioDevice *)defaultInputDevice
{
    return [self deviceInUse:[self inputDevices]];
}

- (BOOL)setDefaultInputDevice:(AudioDevice *)device
{
    return [self setDefaultOutputDevice:device];
}

- (AudioDevice *)inputDeviceWithIdentifier:(NSString *)identifier
{
    return [self deviceWithIdentifier:identifier in:[self inputDevices]];
}

- (BOOL)forceImmediateInputDeviceSwitch:(AudioDevice *)device
{
    return [self setDefaultInputDevice:device];
}

#pragma mark - Volume

- (float)volumeOf:(int)way
{
    SoundControl c[SOUND_CONTROLS_MAX];
    float left = 0.0f, right = 0.0f;
    int count = SoundControlsRead(c, SOUND_CONTROLS_MAX);

    SoundControlsLevels(c, count, NodeNames[way], &left, &right);
    return MAX(left, right);
}

- (BOOL)setVolume:(float)volume of:(int)way
{
    Change change = {
        .node = NodeNames[way],
        .volume = MAX(0.0f, MIN(volume, 1.0f)),
        .keepBalance = YES,
        .balance = way == Playing ? outputBalanceValue : 0.5f
    };
    BOOL success = SoundControlsChange(DecideVolume, &change) == 0;

    if (success && way == Playing) {
        outputBalanceValue = change.balance;
    }
    return success;
}

- (BOOL)isMuted:(int)way
{
    SoundControl c[SOUND_CONTROLS_MAX];
    int count = SoundControlsRead(c, SOUND_CONTROLS_MAX);
    int muted = SoundControlsMuted(c, count, NodeNames[way]);
    float left, right;

    if (muted >= 0) {
        return muted;
    }
    return SoundControlsLevels(c, count, NodeNames[way], &left, &right) > 0
        && MAX(left, right) <= 0.0f;
}

- (BOOL)setMuted:(BOOL)muted of:(int)way
{
    Change change = { .node = NodeNames[way], .muted = muted };

    if (SoundControlsChange(DecideMute, &change) == 0) {
        return YES;
    }
    // no mute switch: silence is volume 0, and unmuting goes back
    float volume = [self volumeOf:way];
    if (muted) {
        if (volume > 0.0f) {
            volumeBeforeMute[way] = volume;
        }
        return [self setVolume:0.0f of:way];
    }
    return volume > 0.0f || [self setVolume:volumeBeforeMute[way] of:way];
}

- (float)outputVolume
{
    return [self volumeOf:Playing];
}

- (BOOL)setOutputVolume:(float)volume
{
    BOOL success = [self setVolume:volume of:Playing];

    if (success && playVolumeChangeFeedback) {
        [self playAlertSound:currentAlert];
    }
    return success;
}

- (BOOL)isOutputMuted
{
    return [self isMuted:Playing];
}

- (BOOL)setOutputMuted:(BOOL)muted
{
    return [self setMuted:muted of:Playing];
}

- (float)outputBalance
{
    SoundControl c[SOUND_CONTROLS_MAX];
    float left, right;
    int count = SoundControlsRead(c, SOUND_CONTROLS_MAX);

    // a silent device says nothing of the balance
    if (SoundControlsLevels(c, count, NodeNames[Playing], &left, &right) > 0
        && MAX(left, right) > 0.0f) {
        outputBalanceValue = BalanceOfLevels(left, right);
    }
    return outputBalanceValue;
}

- (BOOL)setOutputBalance:(float)balance
{
    Change change = {
        .node = NodeNames[Playing],
        .balance = MAX(0.0f, MIN(balance, 1.0f))
    };
    BOOL success = SoundControlsChange(DecideBalance, &change) == 0;

    if (success) {
        outputBalanceValue = change.balance;
    }
    return success;
}

- (float)inputVolume
{
    return [self volumeOf:Recording];
}

- (BOOL)setInputVolume:(float)volume
{
    return [self setVolume:volume of:Recording];
}

- (BOOL)isInputMuted
{
    return [self isMuted:Recording];
}

- (BOOL)setInputMuted:(BOOL)muted
{
    return [self setMuted:muted of:Recording];
}

#pragma mark - Volume of one device

// Only the device in use has controls (sndiod does not show the others).
- (int)wayOf:(AudioDevice *)device
{
    return device.direction == AudioDeviceDirectionInput ? Recording : Playing;
}

- (float)volumeForDevice:(AudioDevice *)device
{
    return [self isInUse:device] ? [self volumeOf:[self wayOf:device]] : 0.0f;
}

- (BOOL)setVolume:(float)volume forDevice:(AudioDevice *)device
{
    return [self isInUse:device] && [self setVolume:volume of:[self wayOf:device]];
}

- (BOOL)isMutedForDevice:(AudioDevice *)device
{
    return [self isInUse:device] && [self isMuted:[self wayOf:device]];
}

- (BOOL)setMuted:(BOOL)muted forDevice:(AudioDevice *)device
{
    return [self isInUse:device] && [self setMuted:muted of:[self wayOf:device]];
}

- (BOOL)setActivePort:(AudioPort *)port forDevice:(AudioDevice *)device
{
    // the driver chooses between speaker and headphones
    return NO;
}

#pragma mark - Input level

// Not measured: that would keep the microphone open.
- (float)inputLevel
{
    return 0.0f;
}

- (BOOL)startInputLevelMonitoring
{
    return NO;
}

- (BOOL)stopInputLevelMonitoring
{
    return YES;
}

#pragma mark - Preferences

- (void)loadPreferences
{
    NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:defaultsFilePath];

    if (prefs == nil) {
        return;
    }
    NSString *alertName = [prefs objectForKey:@"alertSound"];
    for (AlertSound *sound in cachedAlertSounds) {
        if ([sound.name isEqualToString:alertName]) {
            ASSIGN(currentAlert, sound);
            break;
        }
    }
    if ([prefs objectForKey:@"alertVolume"] != nil) {
        alertVolumeValue = [[prefs objectForKey:@"alertVolume"] floatValue];
    }
    if ([prefs objectForKey:@"playUIEffects"] != nil) {
        playUIEffects = [[prefs objectForKey:@"playUIEffects"] boolValue];
    }
    if ([prefs objectForKey:@"playVolumeFeedback"] != nil) {
        playVolumeChangeFeedback = [[prefs objectForKey:@"playVolumeFeedback"] boolValue];
    }
    // sndiod starts with the first device again after a restart, and NetBSD
    // with the first way out of a device
    AudioDevice *device = [self outputDeviceWithIdentifier:[prefs objectForKey:@"defaultOutput"]];
#ifdef __NetBSD__
    // the default device itself lasts, and changing it may ask for a password
    if (device.cardIndex != [self defaultOutputDevice].cardIndex) {
        return;
    }
#endif
    [self useDevice:device];
}

// Keeps what other parts of the desktop store in the same file.
- (BOOL)savePreferences
{
    NSMutableDictionary *prefs = [NSMutableDictionary dictionaryWithContentsOfFile:defaultsFilePath];
    AudioDevice *device = [self defaultOutputDevice];

    if (prefs == nil) {
        prefs = [NSMutableDictionary dictionary];
    }
    if (device != nil) {
        [prefs setObject:device.identifier forKey:@"defaultOutput"];
    }
    if (currentAlert != nil) {
        [prefs setObject:currentAlert.name forKey:@"alertSound"];
    }
    [prefs setObject:@(alertVolumeValue) forKey:@"alertVolume"];
    [prefs setObject:@(playUIEffects) forKey:@"playUIEffects"];
    [prefs setObject:@(playVolumeChangeFeedback) forKey:@"playVolumeFeedback"];

    NSError *error = nil;
    if (![[NSFileManager defaultManager]
            createDirectoryAtPath:[defaultsFilePath stringByDeletingLastPathComponent]
      withIntermediateDirectories:YES attributes:nil error:&error]) {
        [self reportError:error];
        return NO;
    }
    return [prefs writeToFile:defaultsFilePath atomically:YES];
}

- (void)reportError:(NSError *)error
{
    if (error != nil && [delegate respondsToSelector:@selector(soundBackend:didEncounterError:)]) {
        [delegate soundBackend:self didEncounterError:error];
    }
}

#pragma mark - Alert sounds

- (void)loadAlertSounds
{
    NSString *userDir = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Sounds"];
    NSArray *dirs = @[@"/System/Library/Sounds", @"/Local/Library/Sounds",
                      @"/Network/Library/Sounds", userDir];
    // what the player understands
#ifdef __NetBSD__
    NSArray *extensions = @[@"wav", @"au", @"snd"];
#else
    NSArray *extensions = @[@"aiff", @"aif", @"wav", @"au", @"snd"];
#endif
    NSMutableArray *sounds = [NSMutableArray array];

    for (NSString *dir in dirs) {
        for (NSString *file in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL]) {
            NSString *name = [file stringByDeletingPathExtension];
            // "Glass" is reserved for progress bars reaching 100% and must
            // never be selectable as an alert sound
            if (![extensions containsObject:[[file pathExtension] lowercaseString]]
                || [name isEqualToString:@"Glass"]) {
                continue;
            }
            AlertSound *sound = [[[AlertSound alloc] init] autorelease];
            sound.name = name;
            sound.displayName = name;
            sound.path = [dir stringByAppendingPathComponent:file];
            sound.isSystemSound = ![dir isEqualToString:userDir];
            [sounds addObject:sound];
        }
    }
    [sounds sortUsingComparator:^NSComparisonResult(AlertSound *a, AlertSound *b) {
        return [a.displayName compare:b.displayName];
    }];
    ASSIGNCOPY(cachedAlertSounds, sounds);
    if (currentAlert == nil && [sounds count] > 0) {
        ASSIGN(currentAlert, [sounds objectAtIndex:0]);
    }
}

- (NSArray *)availableAlertSounds
{
    return cachedAlertSounds;
}

- (AlertSound *)currentAlertSound
{
    return currentAlert;
}

- (BOOL)setCurrentAlertSound:(AlertSound *)sound
{
    if (sound == nil) {
        return NO;
    }
    ASSIGN(currentAlert, sound);
    return [self savePreferences];
}

- (float)alertVolume
{
    return alertVolumeValue;
}

- (BOOL)setAlertVolume:(float)volume
{
    alertVolumeValue = MAX(0.0f, MIN(volume, 1.0f));
    return [self savePreferences];
}

- (NSArray *)playerArgumentsForFile:(NSString *)path
{
#ifdef __NetBSD__
    return @[path];
#else
    // aucat would guess the format from the suffix, but knows fewer of them
    NSString *extension = [[path pathExtension] lowercaseString];
    NSString *format = [extension hasPrefix:@"aif"] ? @"aiff"
                     : [extension isEqualToString:@"wav"] ? @"wav" : @"au";

    return @[@"-h", format, @"-i", path];
#endif
}

- (BOOL)playAlertSound:(AlertSound *)sound
{
    NSString *path = sound.path;
    NSString *quietPath = nil;
    BOOL success = NO;

    if (path == nil || ![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        NSBeep();
        return YES;
    }
    // scale the sound itself so that only the alert plays quieter
    if (alertVolumeValue < 0.99f) {
        NSData *wav = [NSData dataWithContentsOfFile:path];
        NSData *quiet = wav != nil ? SoundScaleWavData(wav, alertVolumeValue) : nil;
        quietPath = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"gs-alert-%d.wav", getpid()]];
        if ([quiet writeToFile:quietPath atomically:YES]) {
            path = quietPath;
        }
    }

    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:PlayerPath];
    [task setArguments:[self playerArgumentsForFile:path]];
    @try {
        [task launch];
        [task waitUntilExit];
        success = [task terminationStatus] == 0;
    } @catch (NSException *e) {
        NSDebugLLog(@"gwcomp", @"BSDSoundBackend: cannot run %@: %@", PlayerPath, e);
    }
    [task release];

    if (path == quietPath) {
        [[NSFileManager defaultManager] removeItemAtPath:quietPath error:NULL];
    }
    return success;
}

- (AudioDevice *)alertSoundDevice
{
    return [self defaultOutputDevice];
}

// Alerts play like all other sound, on the device in use.
- (BOOL)setAlertSoundDevice:(AudioDevice *)device
{
    return [self isInUse:device];
}

#pragma mark - Sound effects

- (BOOL)playUserInterfaceSoundEffects
{
    return playUIEffects;
}

- (BOOL)setPlayUserInterfaceSoundEffects:(BOOL)play
{
    playUIEffects = play;
    return [self savePreferences];
}

- (BOOL)playFeedbackWhenVolumeIsChanged
{
    return playVolumeChangeFeedback;
}

- (BOOL)setPlayFeedbackWhenVolumeIsChanged:(BOOL)play
{
    playVolumeChangeFeedback = play;
    return [self savePreferences];
}

#pragma mark - Refresh

- (void)refresh
{
    [self enumerateDevices];
    if ([delegate respondsToSelector:@selector(soundBackend:didUpdateOutputDevices:)]) {
        [delegate soundBackend:self didUpdateOutputDevices:[self outputDevices]];
    }
    if ([delegate respondsToSelector:@selector(soundBackend:didUpdateInputDevices:)]) {
        [delegate soundBackend:self didUpdateInputDevices:[self inputDevices]];
    }
}

@end
