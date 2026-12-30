# Sound Preferences Pane

Sound pane that allows you to configure your audio input and output devices, volume levels, and sound effects.
We support ALSA (Advanced Linux Sound Architecture) as the primary backend for Linux systems, OSS on FreeBSD and DragonFly, NextBSD's audiod, and the native sound systems of OpenBSD (sndio) and NetBSD (audio(4)).

On OpenBSD, `BSDSoundBackend` works through sndiod, as sndioctl(1) does: only root may open the mixers themselves. Volume, mute and the choice of the output are sndiod's, so they apply to every program. On NetBSD it uses each device's mixer (`/dev/mixerN`), and choosing another output changes what `/dev/audio`, `/dev/sound`, `/dev/audioctl` and `/dev/mixer` point to, as `audiocfg default` does; that takes sudo.

On NextBSD, /dev/dsp is audiod's system mixer (a virtual_oss), so `NextBSDBackend` lists the devices under the names audiod gives them (`SoundAudiod.c`), Bluetooth headsets included (read from bluetoothd's entries in the dynamic store with scutil), shows the output and input audiod reports in /var/run/audiod.plist, and asks SettingsHelper (org.nextbsd.SettingsHelper, over Mach) to choose another one, through the `gershwin-sound-device` tool (`NextBSDSoundDevice.c`): NextBSD's Mach libraries bring NextBSD's libdispatch, which must never be loaded next to GNUstep's in one process; audiod then moves the sound of running programs. SettingsHelper answers only the console session, which LoginWindow records in /var/run/loginwindow/<uid>.session (`LoginWindow/LWConsoleSession.m`). Volume and mute stay with each device: a kernel device's OSS mixer, or a userspace device's (or headset's) virtual_oss control device, called in a child process with a time limit because a headset's mixer can block while the headset is away.

## Architecture

The Sound preference pane uses a cross-platform architecture with a backend abstraction layer:

```
┌─────────────────────────────────────────────────────────────────┐
│                          SoundPane                               │
│                      (NSPreferencePane)                          │
└──────────────────────────┬──────────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────────┐
│                      SoundController                             │
│               (UI logic, device lists, controls)                 │
│                                                                  │
│  • Output devices tab                                            │
│  • Input devices tab                                             │
│  • Sound Effects tab                                             │
│  • Volume controls and meters                                    │
└──────────────────────────┬──────────────────────────────────────┘
                           │
                           │ SoundBackend protocol
                           │
┌──────────────────────────▼──────────────────────────────────────┐
│                    Backend Abstraction                           │
│                  (SoundBackend.h protocol)                       │
└─────────┬───────────────────────────────────────┬───────────────┘
          │                                       │
┌─────────▼─────────┐                   ┌─────────▼─────────┐
│   ALSABackend     │                   │  Future Backends  │
│      (ALSA)       │                   │    (OSS, etc)     │
│                   │                   │                   │
│ Uses amixer for   │                   │ BSD OSS           │
│ all operations    │                   │ PulseAudio        │
└───────────────────┘                   └───────────────────┘
```

### Files

| File | Description |
|------|-------------|
| `SoundPane.h/m` | Preference pane entry point, lifecycle management |
| `SoundController.h/m` | Main UI controller, handles all user interaction |
| `SoundBackend.h` | Protocol defining the backend interface |
| `SoundModels.m` | Data model implementations (AudioDevice, AudioControl, etc.) |
| `ALSABackend.h/m` | ALSA backend using amixer and asound library |
| `OSSBackend.h/m` | OSS backend (FreeBSD, DragonFly) |
| `BSDSoundBackend.h/m` | OpenBSD and NetBSD backend |
| `SoundControlsOpenBSD.c`, `SoundControlsNetBSD.c` | sndiod's controls and NetBSD's mixers, read and changed as one table, plain C |
| `SoundControls.h/c` | What that table means: levels, mute, devices, hardware names, plain C, built everywhere |
| `NextBSDBackend.h/m` | NextBSD backend: audiod's devices, chosen through SettingsHelper |
| `NextBSDAudio.h/c`, `NextBSDSettingsHelper.defs` | NextBSD's Mach client of SettingsHelper and virtual_oss control calls, plain C |
| `SoundAudiod.h/c` | audiod's device names and virtual_oss gain steps, plain C, built everywhere |
| `SoundInfo.plist` | Bundle metadata |
| `GNUmakefile` | Build configuration |
| `Sound.png` | Preference pane icon (48x48) |
| `alert.aiff` | Default alert sound |
| `sounds/` | Directory containing system alert sounds |

### Data Models

- **AudioDevice**: Represents an audio device (output or input)
- **AudioControl**: Represents a mixer control (volume, mute, balance)
- **AudioPort**: Represents a physical port on a device (headphones, speakers, etc.)

### Backend Protocol

The `SoundBackend` protocol defines the interface for audio management backends:

```objc
@protocol SoundBackend <NSObject>
// Identification
- (NSString *)backendName;
- (BOOL)isAvailable;

// Output device management
- (NSArray *)outputDevices;
- (AudioDevice *)defaultOutputDevice;
- (BOOL)setDefaultOutputDevice:(AudioDevice *)device;

// Input device management
- (NSArray *)inputDevices;
- (AudioDevice *)defaultInputDevice;
- (BOOL)setDefaultInputDevice:(AudioDevice *)device;

// Volume control
- (float)outputVolume;
- (BOOL)setOutputVolume:(float)volume;
- (BOOL)isOutputMuted;
- (BOOL)setOutputMuted:(BOOL)muted;

- (float)inputVolume;
- (BOOL)setInputVolume:(float)volume;
- (BOOL)isInputMuted;
- (BOOL)setInputMuted:(BOOL)muted;

// Alert sounds
- (float)alertVolume;
- (BOOL)setAlertVolume:(float)volume;
- (BOOL)playAlertSound:(NSString *)soundName;
@end
```

### Adding a New Backend

To add support for a new audio system:

1. Create a new class that conforms to `SoundBackend` protocol
2. Implement all required methods
3. In `SoundController.m`, add logic to select the appropriate backend

Example for a FreeBSD OSS backend:

```objc
@interface OSSBackend : NSObject <SoundBackend>
// Implementation using /dev/mixer and /dev/dsp
@end
```

### UI Design

The Sound preference pane follows the classic system preferences design:

**Output Tab:**
- List of output devices (speakers, headphones, HDMI, USB audio)
- Device selection
- Output volume slider with mute checkbox
- Balance slider for stereo devices

**Input Tab:**
- List of input devices (microphone, line-in)
- Device selection
- Input volume slider with mute checkbox
- Input level meter

**Sound Effects Tab:**
- Alert sound selection list with preview
- Alert volume slider
- Output device for alerts popup
- "Play sound effects through" option

### JACK (Linux, only shown when jackd is installed)

Tick "Use JACK" on the Output tab; nothing else is needed.

- The Sound menu extra starts jackd on the output device selected in the list.
- Selecting another output device later bridges it into the running JACK;
  jackd is not restarted and the pane never asks for a restart.
- Applications that only speak ALSA are routed into JACK automatically.
- Input selection works the same way; volume and mute stay on the card's mixer.
- "Buffer size" and "Sample rate" are optional; the status line shows what is running.

### Building

```bash
cd Sound
gmake
sudo -A -E gmake install
```

### Dependencies

- GNUstep Base
- GNUstep GUI  
- PreferencePanes framework
- ALSA library (libasound2) - for Linux
- amixer command line tool

### Future Enhancements

- PulseAudio backend support
- PipeWire backend support
- FreeBSD OSS backend
- Audio MIDI Setup equivalent functionality
- Per-application volume control
- Audio device hotplug detection
