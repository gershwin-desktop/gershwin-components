/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_StreamPlayer.m - the FFmpeg player that plays local files: timing,
 * pause, seeking and the end-of-track callback.  Plays without the sound
 * device, so it is silent and works headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "StreamPlayer.h"
#import "TestMedia.h"
#include <unistd.h>
#include <pthread.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <libavutil/pixfmt.h>
#include <libavcodec/avcodec.h>

/* The decode thread's error counting, called here with a generation of
 * our choosing */
@interface StreamPlayer (DecodeErrors)
- (void)countDecodeError:(int)code generation:(NSUInteger)generation;
@end

/* The audio output a test chooses: libao's null driver accepts every
 * write at once, so a device exists without a sound card */
@interface StreamPlayer (AudioOutput)
- (void)setAudioDriverName:(NSString *)name;
- (BOOL)writeAudio:(const char *)bytes length:(int)length;
@end

/* An audio output whose one write fails, as when the device goes away */
@interface FlakyDevicePlayer : StreamPlayer
{
@public
  int writes;
  int failingWrite;
}
@end

@implementation FlakyDevicePlayer
- (BOOL)writeAudio:(const char *)bytes length:(int)length
{
  if (++writes == failingWrite)
    {
      return NO;
    }
  return [super writeAudio: bytes length: length];
}
@end

/* Keeps the last samples written to the audio output */
@interface TappedPlayer : StreamPlayer
{
@public
  volatile int lastSample;
  volatile int writes;
}
@end

@implementation TappedPlayer
- (BOOL)writeAudio:(const char *)bytes length:(int)length
{
  if (length >= 2)
    {
      lastSample = ((const int16_t *)bytes)[0];
      writes++;
    }
  return [super writeAudio: bytes length: length];
}
@end

/* Puts a fixed level on every sample, so its effect can be heard */
@interface LevelProcessor : NSObject <StreamPlayerAudioProcessor>
{
@public
  volatile int calls;
  volatile int lastRate;
}
@end

@implementation LevelProcessor
- (void)processSamples:(int16_t *)samples frames:(int)frames sampleRate:(int)rate
{
  int i;
  for (i = 0; i < frames * 2; i++)
    {
      samples[i] = 1000;
    }
  calls++;
  lastRate = rate;
}
@end

@interface StopRecorder : NSObject <StreamPlayerDelegate>
{
@public
  int stops;
  int starts;
  int failures;
  BOOL onMainThread;
  BOOL startOnMainThread;
  int devicesLost;
  BOOL deviceLostOnMainThread;
  NSMutableArray *buffering;   /* each change, in order, with its time */
  NSString *lastError;          /* why the player gave up, for the messages */
}
@end

@implementation StopRecorder
- (void)streamPlayerDidStop:(StreamPlayer *)player
{
  stops++;
  onMainThread = [NSThread isMainThread];
}
- (void)streamPlayerDidStartPlaying:(StreamPlayer *)player
{
  starts++;
  startOnMainThread = [NSThread isMainThread];
}
- (void)streamPlayer:(StreamPlayer *)player didFailWithError:(NSError *)error
{
  failures++;
  [lastError release];
  lastError = [[error localizedDescription] copy];
}
- (void)streamPlayerDidLoseAudioDevice:(StreamPlayer *)player
{
  devicesLost++;
  deviceLostOnMainThread = [NSThread isMainThread];
}
- (void)streamPlayer:(StreamPlayer *)player didChangeBuffering:(BOOL)isBuffering
{
  if (!buffering)
    buffering = [NSMutableArray new];
  [buffering addObject: [NSNumber numberWithBool: isBuffering]];
}
@end

/* The size of the frames delivered */
@interface FrameRecorder : NSObject <StreamPlayerDelegate>
{
@public
  volatile int frames;
  int width;
  int height;
  NSUInteger bytes;
}
@end

@implementation FrameRecorder
- (void)streamPlayer:(StreamPlayer *)player didDecodeVideoFrameData:(NSData *)rgbaData
              width:(int)w height:(int)h
{
  frames++;
  width = w;
  height = h;
  bytes = [rgbaData length];
}
@end

/* A decoder that fails after its tenth packet, as the graphics card can:
 * playback goes on in software */
@interface FailingDecoderPlayer : StreamPlayer
{
@public
  int packets;
  volatile BOOL switched;
}
@end

@interface StreamPlayer (VideoDecoding)
- (void)decodeVideoPacket:(AVPacket *)pkt;
- (void)switchToSoftwareDecoder;
@end

/* Offers a V4L2 decoder for any stream, as on a board with a video block;
   on a machine without one it cannot be opened */
@interface DecoderDevicePlayer : StreamPlayer
{
@public
  volatile BOOL offered;
}
@end

@interface StreamPlayer (DecoderDevices)
- (const AVCodec *)memToMemDecoderFor:(const AVCodec *)codec;
@end

@implementation DecoderDevicePlayer
- (const AVCodec *)memToMemDecoderFor:(const AVCodec *)codec
{
  offered = YES;
  return avcodec_find_decoder_by_name("h264_v4l2m2m");
}
@end

@implementation FailingDecoderPlayer
- (void)decodeVideoPacket:(AVPacket *)pkt
{
  if (++packets == 10)
    {
      /* What a refused packet or picture sets */
      [self setValue: [NSNumber numberWithBool: YES] forKey: @"_needsSoftwareDecoder"];
    }
  [super decodeVideoPacket: pkt];
}
- (void)switchToSoftwareDecoder
{
  [super switchToSoftwareDecoder];
  switched = YES;
}
@end

/* Plays the video until a frame came, and returns the recorder */
static FrameRecorder *firstFrameOf(NSString *path, NSSize box)
{
  StreamPlayer *sp = [[[StreamPlayer alloc] init] autorelease];
  FrameRecorder *rec = [[FrameRecorder new] autorelease];
  [sp setDelegate: rec];
  if (box.width > 0)
    {
      [sp setVideoOutputSize: box];
    }
  if ([sp openURL: path error: NULL])
    {
      [sp play];
      TestMediaWaitFor(5.0, ^{ return (BOOL)(rec->frames > 0); });
    }
  [sp close];
  [sp setDelegate: nil];
  return rec;
}

/* One HTTP client served from a thread of its own: the first part of the
 * body at once, the rest after a stall, as a network stream that runs dry */
typedef struct {
  int listener;
  NSData *body;
  NSUInteger firstPart;
  double stall;
} StallingServer;

static void *serveStalling(void *arg)
{
  StallingServer *server = arg;
  int client = accept(server->listener, NULL, NULL);
  if (client >= 0)
    {
      char request[2048];
      (void)recv(client, request, sizeof(request), 0);
      /* No length, as a radio stream: FFmpeg cannot seek around in it, so
       * it reads the one connection this server answers from front to end */
      const char *h = "HTTP/1.0 200 OK\r\nContent-Type: audio/x-wav\r\n\r\n";
      const char *bytes = [server->body bytes];
      (void)send(client, h, strlen(h), 0);
      (void)send(client, bytes, server->firstPart, 0);
      usleep((useconds_t)(server->stall * 1e6));
      (void)send(client, bytes + server->firstPart, [server->body length] - server->firstPart, 0);
      close(client);
    }
  close(server->listener);
  return NULL;
}

static int startStallingServer(StallingServer *server)
{
  struct sockaddr_in addr;
  socklen_t len = sizeof(addr);
  memset(&addr, 0, sizeof(addr));
  addr.sin_family = AF_INET;
  addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  server->listener = socket(AF_INET, SOCK_STREAM, 0);
  if (server->listener < 0
      || bind(server->listener, (struct sockaddr *)&addr, sizeof(addr)) < 0
      || listen(server->listener, 1) < 0
      || getsockname(server->listener, (struct sockaddr *)&addr, &len) < 0)
    {
      return -1;
    }
  pthread_t thread;
  pthread_create(&thread, NULL, serveStalling, server);
  pthread_detach(thread);
  return ntohs(addr.sin_port);
}

/* Holds every thread that is about to exit, as an NSConnection does while
 * another thread is inside a message it sends: base takes the lock of each
 * connection before a thread counts as finished.  Gives up after a while, so
 * a player that waits for the thread's exit fails the test, not hangs it. */
@interface ThreadExitHolder : NSObject
{
@public
  NSConditionLock *gate;  /* 1: threads may exit */
  NSUInteger held;
}
@end

@implementation ThreadExitHolder
- (id)init
{
  if ((self = [super init]) != nil)
    {
      gate = [[NSConditionLock alloc] initWithCondition: 0];
      [[NSNotificationCenter defaultCenter]
        addObserver: self selector: @selector(threadWillExit:)
               name: NSThreadWillExitNotification object: nil];
    }
  return self;
}
- (void)threadWillExit:(NSNotification *)n
{
  @synchronized(self) { held++; }
  if ([gate lockWhenCondition: 1
                   beforeDate: [NSDate dateWithTimeIntervalSinceNow: 3.0]])
    {
      [gate unlock];
    }
  @synchronized(self) { held--; }
}
- (NSUInteger)held
{
  @synchronized(self) { return held; }
}
- (void)letGo
{
  [gate lock];
  [gate unlockWithCondition: 1];
  TestMediaWaitFor(5.0, ^BOOL { return [self held] == 0; });
  [[NSNotificationCenter defaultCenter] removeObserver: self];
}
- (void)dealloc
{
  [gate release];
  [super dealloc];
}
@end

static void spin(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:
    [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *wav = TestMediaWriteSilentWAV(@"sp", 2.0);
  NSString *shortWav = TestMediaWriteSilentWAV(@"spshort", 0.6);

  START_SET("opening")
    StreamPlayer *sp = [[[StreamPlayer alloc] init] autorelease];
    NSError *err = nil;
    PASS(![sp openURL: @"/nonexistent/file.mp3" error: &err] && err != nil,
         "a missing file fails with an error");
    PASS([sp openURL: wav error: &err], "a WAV file opens");
    PASS(fabs([sp duration] - 2.0) < 0.05, "its duration is known (%f)", [sp duration]);
    PASS(![sp hasVideo], "it has no video");
    [sp close];
  END_SET("opening")

  START_SET("playing without the sound device keeps real time")
    StreamPlayer *sp = [[[StreamPlayer alloc] init] autorelease];
    [sp setUsesAudioDevice: NO];
    [sp openURL: wav error: NULL];
    [sp play];
    spin(0.5);
    NSTimeInterval t = [sp currentTime];
    PASS(t > 0.25 && t < 0.8, "after half a second about half a second played (%f)", t);
    PASS([sp isPlaying], "still playing");

    [sp pause];
    spin(0.1);
    NSTimeInterval paused = [sp currentTime];
    spin(0.4);
    PASS(fabs([sp currentTime] - paused) < 0.05, "time stands still while paused");

    [sp seekToTime: 1.5];
    spin(0.2);
    PASS(fabs([sp currentTime] - 1.5) < 0.1,
         "seeking while paused moves the position (%f)", [sp currentTime]);

    [sp play];
    spin(0.25);
    t = [sp currentTime];
    PASS(t > 1.55 && t < 2.0, "playing resumes from the new position (%f)", t);

    [sp seekToTime: 0.2];
    spin(0.2);
    t = [sp currentTime];
    PASS(t > 0.15 && t < 0.7, "seeking back while playing works (%f)", t);
    [sp close];
  END_SET("playing without the sound device keeps real time")

  START_SET("without the sound device the clock goes at the speed chosen")
    NSString *longWav = TestMediaWriteSilentWAV(@"sprate", 4.0);
    StreamPlayer *sp = [[[StreamPlayer alloc] init] autorelease];
    [sp setUsesAudioDevice: NO];
    [sp setPlaybackRate: 2.0f];
    [sp openURL: longWav error: NULL];
    [sp play];
    spin(0.5);
    NSTimeInterval t = [sp currentTime];
    PASS(t > 0.7 && t < 1.4, "at 2x half a second plays about a second (%f)", t);
    [sp setPlaybackRate: 1.0f];
    NSTimeInterval at = [sp currentTime];
    spin(0.5);
    t = [sp currentTime] - at;
    PASS(t > 0.3 && t < 0.75, "back at 1x it goes on in real time from there (%f)", t);
    [sp seekToTime: 0.5];
    [sp setPlaybackRate: 0.5f];
    spin(0.4);
    t = [sp currentTime];
    PASS(t > 0.55 && t < 0.85, "at 0.5x it goes half as fast (%f)", t);
    [sp close];
  END_SET("without the sound device the clock goes at the speed chosen")

  START_SET("seeking before playing")
    StreamPlayer *sp = [[[StreamPlayer alloc] init] autorelease];
    [sp setUsesAudioDevice: NO];
    [sp openURL: wav error: NULL];
    [sp seekToTime: 1.0];
    PASS(fabs([sp currentTime] - 1.0) < 0.1, "position is where it was sought to");
    [sp play];
    spin(0.3);
    PASS([sp currentTime] > 1.1, "playback starts there (%f)", [sp currentTime]);
    [sp close];
  END_SET("seeking before playing")

  START_SET("a playback thread that cannot exit yet")
    /* The thread's exit may need a lock the caller holds, so waiting for the
     * exit would be a deadlock; the end of the playback loop is enough. */
    StreamPlayer *sp = [[[StreamPlayer alloc] init] autorelease];
    [sp setUsesAudioDevice: NO];
    ThreadExitHolder *holder = [[[ThreadExitHolder alloc] init] autorelease];

    [sp openURL: wav error: NULL];
    [sp play];
    spin(0.2);
    NSDate *start = [NSDate date];
    [sp stop];
    NSTimeInterval took = -[start timeIntervalSinceNow];
    PASS(took < 1.0, "-stop does not wait for its exit (%f s)", took);
    PASS(TestMediaWaitFor(2.0, ^BOOL { return [holder held] == 1; }),
         "the thread is still on its way out");

    [sp play];
    spin(0.2);
    PASS([sp isPlaying], "the stream plays again meanwhile");

    start = [NSDate date];
    [sp close];
    took = -[start timeIntervalSinceNow];
    PASS(took < 1.0, "-close does not wait for its exit (%f s)", took);

    [sp playURL: wav];
    PASS(TestMediaWaitFor(2.0, ^BOOL { return [sp isPlaying]; }),
         "another stream opens and plays meanwhile");
    start = [NSDate date];
    [sp close];
    took = -[start timeIntervalSinceNow];
    PASS(took < 1.0, "-close does not wait for a stream it opened itself (%f s)", took);

    StopRecorder *rec = [[StopRecorder new] autorelease];
    [sp setDelegate: rec];
    [sp openURL: shortWav error: NULL];
    [sp play];
    PASS(TestMediaWaitFor(3.0, ^BOOL { return rec->stops == 1; }),
         "the end of a track is reported");
    [sp play];
    PASS([sp isPlaying], "and it can be played again at once");
    [sp close];
    [holder letGo];
  END_SET("a playback thread that cannot exit yet")

  START_SET("end of track")
    StreamPlayer *sp = [[[StreamPlayer alloc] init] autorelease];
    StopRecorder *rec = [[StopRecorder new] autorelease];
    [sp setUsesAudioDevice: NO];
    [sp setDelegate: rec];
    [sp openURL: shortWav error: NULL];
    [sp play];
    spin(0.3);
    PASS(rec->stops == 0, "the track does not end early");
    spin(0.8);
    PASS(rec->stops == 1, "the delegate hears once that the track ended");
    PASS(rec->onMainThread, "on the main thread");
    PASS(![sp isPlaying], "the player is no longer playing");

    rec->stops = 0;
    [sp openURL: shortWav error: NULL];
    [sp play];
    spin(0.1);
    [sp stop];
    spin(0.8);
    PASS(rec->stops == 0, "stopping by hand is not reported as the track ending");
    [sp setDelegate: nil];
    [sp close];
  END_SET("end of track")

  START_SET("opening in the background")
    StreamPlayer *sp = [[[StreamPlayer alloc] init] autorelease];
    StopRecorder *rec = [[StopRecorder new] autorelease];
    [sp setUsesAudioDevice: NO];
    [sp setDelegate: rec];
    [sp playURL: wav];
    PASS(rec->starts == 0, "playURL: returns before the stream is open");
    spin(0.5);
    PASS(rec->starts == 1 && rec->startOnMainThread,
         "the delegate hears on the main thread when playback starts");
    PASS([sp isPlaying] && [sp currentTime] > 0.1, "and it plays (%f)", [sp currentTime]);
    PASS(fabs([sp duration] - 2.0) < 0.05, "the duration is known once open");
    [sp close];

    rec->starts = 0;
    [sp playURL: @"/nonexistent/stream.mp3"];
    spin(0.5);
    PASS(rec->failures == 1 && rec->starts == 0, "a stream that cannot be opened is reported");
    PASS(![sp isPlaying], "and does not play");

    /* An address that never answers: connecting would hang for seconds */
    rec->failures = 0;
    NSDate *before = [NSDate date];
    [sp playURL: TestMediaSilentServerURL()];
    NSTimeInterval callTime = -[before timeIntervalSinceNow];
    PASS(callTime < 0.1, "connecting does not block the caller (%f s)", callTime);
    PASS([sp isConnecting], "the player says it is connecting");
    spin(0.3);
    before = [NSDate date];
    [sp close];
    NSTimeInterval closeTime = -[before timeIntervalSinceNow];
    PASS(closeTime < 1.0, "closing gives up the connection attempt at once (%f s)", closeTime);
    PASS(![sp isConnecting], "and the player is no longer connecting");
    spin(0.3);
    PASS(rec->starts == 0 && rec->failures == 0,
         "an abandoned attempt reports nothing");

    /* Opens, but holds nothing to play: a subtitle file */
    NSString *srt = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"player-sub-%d.srt", (int)getpid()]];
    [@"1\n00:00:01,000 --> 00:00:02,000\nHello\n\n" writeToFile: srt atomically: YES
      encoding: NSUTF8StringEncoding error: NULL];
    rec->failures = 0;
    [sp playURL: srt];
    spin(0.5);
    PASS(rec->failures == 1, "a file without audio or video is reported");
    before = [NSDate date];
    [sp close];
    PASS(-[before timeIntervalSinceNow] < 0.5, "and the player can still be closed");
    [[NSFileManager defaultManager] removeItemAtPath: srt error: NULL];

    rec->failures = 0;
    [sp playURL: TestMediaSilentServerURL()];
    spin(0.2);
    [sp playURL: shortWav];
    TestMediaWaitFor(5.0, ^BOOL{ return rec->starts > 0 || rec->failures > 0; });
    PASS(rec->starts == 1 && rec->failures == 0,
         "a new stream replaces one that is still connecting");
    [sp setDelegate: nil];
    [sp close];
  END_SET("opening in the background")

  START_SET("seeking while the stream opens")
    StreamPlayer *sp = [[[StreamPlayer alloc] init] autorelease];
    StopRecorder *rec = [[StopRecorder new] autorelease];
    [sp setUsesAudioDevice: NO];
    [sp setDelegate: rec];
    [sp playURL: wav];
    [sp seekToTime: 1.0];
    spin(0.4);
    PASS(rec->starts == 1, "the stream opens");
    NSTimeInterval t = [sp currentTime];
    PASS(t > 0.95 && t < 1.7, "a seek asked for while opening is applied once open (%f)", t);
    [sp setDelegate: nil];
    [sp close];
  END_SET("seeking while the stream opens")

  START_SET("errors of an earlier stream")
    StreamPlayer *sp = [[[StreamPlayer alloc] init] autorelease];
    StopRecorder *rec = [[StopRecorder new] autorelease];
    [sp setUsesAudioDevice: NO];
    [sp setDelegate: rec];
    PASS([sp openURL: wav error: NULL], "a stream is open");
    int i;
    for (i = 0; i < 12; i++)
      {
        [sp countDecodeError: -1 generation: 0];
      }
    spin(0.2);
    PASS(rec->failures == 0, "decode errors of an earlier stream do not fail this one");
    [sp setDelegate: nil];
    [sp close];
  END_SET("errors of an earlier stream")

  START_SET("losing the audio output")
    FlakyDevicePlayer *sp = [[[FlakyDevicePlayer alloc] init] autorelease];
    StopRecorder *rec = [[StopRecorder new] autorelease];
    sp->failingWrite = 5;
    [sp setAudioDriverName: @"null"];
    [sp setDelegate: rec];
    [sp playURL: wav];
    spin(0.5);
    PASS(rec->devicesLost == 1 && rec->deviceLostOnMainThread,
         "a write the audio output refuses is reported, on the main thread");
    PASS(rec->stops == 0 && rec->failures == 0, "as neither the end nor a failure");
    NSTimeInterval t = [sp currentTime];
    spin(0.3);
    PASS(fabs([sp currentTime] - t) < 0.02,
         "the player holds still instead of playing on unheard (%f, %f)", t, [sp currentTime]);
    [sp play];
    spin(2.5);
    PASS(rec->stops == 1 && rec->devicesLost == 1,
         "play goes on with the audio output opened again, to the end");
    [sp setDelegate: nil];
    [sp close];
  END_SET("losing the audio output")

  START_SET("a network stream that runs dry")
    /* 8 kHz mono, 16000 bytes a second.  FFmpeg reads the first five
     * seconds before it reports the stream open, so the stall comes after
     * six and a half */
    NSString *longWav = TestMediaWriteSilentWAV(@"spstall", 10.0);
    StallingServer server;
    server.body = [NSData dataWithContentsOfFile: longWav];
    server.firstPart = 44 + 6.5 * 16000;
    server.stall = 8.0;
    int port = startStallingServer(&server);
    PASS(port > 0, "a local server serves the stream");
    StreamPlayer *sp = [[[StreamPlayer alloc] init] autorelease];
    StopRecorder *rec = [[StopRecorder new] autorelease];
    [sp setUsesAudioDevice: NO];
    [sp setDelegate: rec];
    [sp playURL: [NSString stringWithFormat: @"http://127.0.0.1:%d/stall.wav", port]];
    spin(4.0);
    if (rec->starts == 0 && rec->failures == 0)
      {
        /* An older FFmpeg (5.1, Debian 12) reads past the gap before it
         * reports the stream open, so the stream starts only once the data
         * is back and never runs dry while playing */
        spin(6.0);
        PASS(rec->starts == 1 && rec->failures == 0,
             "an FFmpeg that reads past the gap still plays once the data is back (%d starts, %s)",
             rec->starts, rec->lastError ? [rec->lastError UTF8String] : "no error");
      }
    else
      {
        PASS(rec->starts == 1 && [rec->buffering count] == 0,
             "while data comes in nothing is buffering (%d starts, %lu changes, %d failures: %s)",
             rec->starts, (unsigned long)[rec->buffering count], rec->failures,
             rec->lastError ? [rec->lastError UTF8String] : "none");
        spin(3.5);
        PASS([rec->buffering count] == 1 && [[rec->buffering objectAtIndex: 0] boolValue],
             "once the data runs out the player says it is buffering");
        spin(2.0);
        PASS([rec->buffering count] == 2 && ![[rec->buffering lastObject] boolValue],
             "and that it is not once the data is back (%lu changes)",
             (unsigned long)[rec->buffering count]);
      }
    [sp setDelegate: nil];
    [sp close];
    [[NSFileManager defaultManager] removeItemAtPath: longWav error: NULL];

    StreamPlayer *local = [[[StreamPlayer alloc] init] autorelease];
    StopRecorder *localRec = [[StopRecorder new] autorelease];
    [local setUsesAudioDevice: NO];
    [local setDelegate: localRec];
    [local playURL: wav];
    spin(2.5);
    PASS(localRec->stops == 1 && localRec->buffering == nil,
         "a local file plays to its end without buffering");
    [local setDelegate: nil];
    [local close];
  END_SET("a network stream that runs dry")

  START_SET("fading")
    StreamPlayer *sp = [[[StreamPlayer alloc] init] autorelease];
    PASS([sp fadeGain] == 1.0f, "a new player is not faded");
    [sp setFadeGain: 0.0f];
    PASS([sp fadeGain] == 0.0f, "the gain can be set at once");
    [sp fadeToGain: 1.0f duration: 0.4];
    spin(0.2);
    float mid = [sp fadeGain];
    PASS(mid > 0.25f && mid < 0.75f, "half way through a fade the gain is in between (%f)", mid);
    spin(0.3);
    PASS([sp fadeGain] == 1.0f, "a fade ends at its target");
    [sp fadeToGain: 0.0f duration: 0.0];
    PASS([sp fadeGain] == 0.0f, "a fade without duration is immediate");
    [sp setVolume: 0.7f];
    PASS(fabsf([sp volume] - 0.7f) < 0.001f, "fading leaves the volume alone");
  END_SET("fading")

  START_SET("an audio processor")
    TappedPlayer *sp = [[[TappedPlayer alloc] init] autorelease];
    LevelProcessor *proc = [[LevelProcessor new] autorelease];
    PASS([sp audioProcessor] == nil, "a new player has no processor");
    [sp setAudioProcessor: proc];
    PASS([sp audioProcessor] == proc, "the processor is kept");
    [sp setAudioDriverName: @"null"];
    [sp setVolume: 0.5f];
    [sp playURL: wav];
    spin(0.5);
    PASS(proc->calls > 0 && proc->lastRate > 0,
         "the processor sees the frames played (%d calls, %d Hz)", proc->calls, proc->lastRate);
    PASS(sp->writes > 0 && sp->lastSample == 500,
         "what it makes is heard, with the volume after it (%d)", sp->lastSample);
    [sp setAudioProcessor: nil];
    int calls = proc->calls;
    [sp playURL: wav];
    spin(0.5);
    PASS(proc->calls == calls && sp->lastSample == 0,
         "once removed it is no longer called (%d)", sp->lastSample);
    [sp close];
  END_SET("an audio processor")

  START_SET("the size frames are delivered at")
    int w, h;
    StreamPlayerVideoOutputSize(3840, 2160, 0, 0, &w, &h);
    PASS(w == 3840 && h == 2160, "without a size, the video's own (%dx%d)", w, h);
    StreamPlayerVideoOutputSize(3840, 2160, 1280, 720, &w, &h);
    PASS(w == 1280 && h == 720, "4K into 720p fits exactly (%dx%d)", w, h);
    StreamPlayerVideoOutputSize(3840, 2160, 1000, 1000, &w, &h);
    PASS(w == 1000 && h == 563, "a box of another shape keeps the video's (%dx%d)", w, h);
    StreamPlayerVideoOutputSize(3840, 2160, 3000, 400, &w, &h);
    PASS(w == 711 && h == 400, "a wide box is fitted by its height (%dx%d)", w, h);
    StreamPlayerVideoOutputSize(640, 360, 1920, 1080, &w, &h);
    PASS(w == 640 && h == 360, "a small video is not made larger (%dx%d)", w, h);
    StreamPlayerVideoOutputSize(640, 360, 1920, 200, &w, &h);
    PASS(w == 356 && h == 200, "but is made smaller where the box is (%dx%d)", w, h);
    StreamPlayerVideoOutputSize(4000, 2, 100, 100, &w, &h);
    PASS(w == 100 && h == 1, "a frame never shrinks to nothing (%dx%d)", w, h);
    StreamPlayerVideoOutputSize(0, 0, 100, 100, &w, &h);
    PASS(w == 0 && h == 0, "no video, no frame (%dx%d)", w, h);
  END_SET("the size frames are delivered at")

  START_SET("frames are delivered at the size they are shown at")
    NSString *video = TestMediaWriteY4M(@"spvideo", 640, 360, 30, 30);
    FrameRecorder *rec;
    PASS(video != nil, "a video is written");
    rec = firstFrameOf(video, NSZeroSize);
    PASS(rec->frames > 0 && rec->width == 640 && rec->height == 360
         && rec->bytes == (NSUInteger)640 * 360 * 4,
         "without a size, at the video's own (%dx%d)", rec->width, rec->height);
    rec = firstFrameOf(video, NSMakeSize(320, 320));
    PASS(rec->frames > 0 && rec->width == 320 && rec->height == 180
         && rec->bytes == (NSUInteger)320 * 180 * 4,
         "in a smaller view, scaled down to fit it (%dx%d)", rec->width, rec->height);
    rec = firstFrameOf(video, NSMakeSize(1920, 1080));
    PASS(rec->frames > 0 && rec->width == 640 && rec->height == 360,
         "in a larger view, at the video's own (%dx%d)", rec->width, rec->height);
    [[NSFileManager defaultManager] removeItemAtPath: video error: NULL];
  END_SET("frames are delivered at the size they are shown at")

  START_SET("the picture format asked of the decoder")
    int softOnly[] = { AV_PIX_FMT_YUV420P, AV_PIX_FMT_NV12, AV_PIX_FMT_NONE };
    int withCard[] = { AV_PIX_FMT_VAAPI, AV_PIX_FMT_YUV420P, AV_PIX_FMT_NONE };
    int cardLast[] = { AV_PIX_FMT_YUV420P, AV_PIX_FMT_VAAPI, AV_PIX_FMT_NONE };
    int otherCard[] = { AV_PIX_FMT_VDPAU, AV_PIX_FMT_NV12, AV_PIX_FMT_NONE };
    int cardOnly[] = { AV_PIX_FMT_VAAPI, AV_PIX_FMT_NONE };
    PASS(StreamPlayerPickPixelFormat(withCard, YES) == AV_PIX_FMT_VAAPI,
         "VA-API when it is offered");
    PASS(StreamPlayerPickPixelFormat(cardLast, YES) == AV_PIX_FMT_VAAPI,
         "wherever it stands in the list");
    PASS(StreamPlayerPickPixelFormat(withCard, NO) == AV_PIX_FMT_YUV420P,
         "software when hardware decoding is off");
    PASS(StreamPlayerPickPixelFormat(softOnly, YES) == AV_PIX_FMT_YUV420P,
         "software when the card cannot decode the stream");
    PASS(StreamPlayerPickPixelFormat(otherCard, YES) == AV_PIX_FMT_NV12,
         "never another hardware format");
    PASS(StreamPlayerPickPixelFormat(cardOnly, NO) == AV_PIX_FMT_NONE,
         "nothing when only the card is offered and may not be used");
  END_SET("the picture format asked of the decoder")

  START_SET("sound and pictures leave in the order of their times")
    StreamPlayerOutputState s;
    memset(&s, 0, sizeof(s));
    s.soundToCome = YES;
    s.pictureToCome = YES;
    PASS(StreamPlayerNextOutput(s) == StreamPlayerOutputNothing,
         "with nothing decoded, it reads on");
    s.hasSound = YES;
    s.soundTime = 0.0;
    PASS(StreamPlayerNextOutput(s) == StreamPlayerOutputNothing,
         "sound waits for the next picture, which may lie inside it");
    s.soundFull = YES;
    PASS(StreamPlayerNextOutput(s) == StreamPlayerOutputSound,
         "unless there is no room left for more");
    s.soundFull = NO;
    s.hasPicture = YES;
    s.pictureTime = 0.1;
    PASS(StreamPlayerNextOutput(s) == StreamPlayerOutputSound,
         "the earlier sound before a later picture");
    s.soundTime = 0.2;
    PASS(StreamPlayerNextOutput(s) == StreamPlayerOutputPicture,
         "the earlier picture before later sound");
    s.hasSound = NO;
    s.pictureTime = 0.5;
    s.clock = 0.2;
    PASS(StreamPlayerNextOutput(s) == StreamPlayerOutputNothing,
         "a picture not yet due waits for the sound before it");
    s.clock = 0.6;
    PASS(StreamPlayerNextOutput(s) == StreamPlayerOutputPicture,
         "a picture that is due is shown");
    s.clock = 0.2;
    s.pictureFull = YES;
    PASS(StreamPlayerNextOutput(s) == StreamPlayerOutputPicture,
         "so is one with no room left behind it");
    s.pictureFull = NO;
    s.soundToCome = NO;
    PASS(StreamPlayerNextOutput(s) == StreamPlayerOutputPicture,
         "pictures do not wait for sound the stream does not have");
    memset(&s, 0, sizeof(s));
    s.hasSound = YES;
    s.soundToCome = YES;
    PASS(StreamPlayerNextOutput(s) == StreamPlayerOutputSound,
         "nor sound for pictures");
  END_SET("sound and pictures leave in the order of their times")

  START_SET("video plays with and without hardware decoding")
    NSString *video = TestMediaWriteY4M(@"sphw", 320, 240, 30, 30);
    BOOL modes[2] = { YES, NO };
    int i;
    for (i = 0; i < 2; i++)
      {
        StreamPlayer *sp = [[[StreamPlayer alloc] init] autorelease];
        FrameRecorder *rec = [[FrameRecorder new] autorelease];
        [sp setUsesHardwareDecoding: modes[i]];
        [sp setDelegate: rec];
        PASS([sp openURL: video error: NULL], "the video opens (hardware %d)", modes[i]);
        [sp play];
        PASS(TestMediaWaitFor(5.0, ^{ return (BOOL)(rec->frames > 0); })
             && rec->width == 320 && rec->height == 240,
             "its frames arrive (hardware %d, %dx%d)", modes[i], rec->width, rec->height);
        [sp close];
        [sp setDelegate: nil];
      }
    [[NSFileManager defaultManager] removeItemAtPath: video error: NULL];
  END_SET("video plays with and without hardware decoding")

  START_SET("the V4L2 decoder for a codec")
    const char *h264 = StreamPlayerMemToMemDecoderName(AV_CODEC_ID_H264);
    BOOL built = avcodec_find_decoder_by_name("h264_v4l2m2m") != NULL;
    PASS(built ? (h264 && strcmp(h264, "h264_v4l2m2m") == 0) : h264 == NULL,
         "H.264 has the one FFmpeg was built with (%s)", h264 ? h264 : "none");
    const char *mpeg2 = StreamPlayerMemToMemDecoderName(AV_CODEC_ID_MPEG2VIDEO);
    PASS(!built || (mpeg2 && strcmp(mpeg2, "mpeg2_v4l2m2m") == 0),
         "found by codec, not by name (%s)", mpeg2 ? mpeg2 : "none");
    PASS(StreamPlayerMemToMemDecoderName(AV_CODEC_ID_RAWVIDEO) == NULL,
         "a codec no device decodes has none");
    PASS(StreamPlayerMemToMemDecoderName(AV_CODEC_ID_NONE) == NULL,
         "nor has no codec");
  END_SET("the V4L2 decoder for a codec")

  START_SET("without a decoder device, video plays in software")
    NSString *video = TestMediaWriteY4M(@"spm2m", 160, 120, 30, 30);
    DecoderDevicePlayer *sp = [[[DecoderDevicePlayer alloc] init] autorelease];
    FrameRecorder *rec = [[FrameRecorder new] autorelease];
    [sp setUsesHardwareDecoding: YES];
    [sp setDelegate: rec];
    PASS([sp openURL: video error: NULL], "the video opens");
    PASS(sp->offered, "a V4L2 decoder is tried where the card has none");
    [sp play];
    PASS(TestMediaWaitFor(5.0, ^{ return (BOOL)(rec->frames > 5); }),
         "and when it cannot be opened, frames come from software (%d)", rec->frames);
    [sp close];
    [sp setDelegate: nil];
    [[NSFileManager defaultManager] removeItemAtPath: video error: NULL];
  END_SET("without a decoder device, video plays in software")

  START_SET("a decoder that fails goes on in software")
    NSString *video = TestMediaWriteY4M(@"spfail", 160, 120, 60, 30);
    FailingDecoderPlayer *sp = [[[FailingDecoderPlayer alloc] init] autorelease];
    FrameRecorder *rec = [[FrameRecorder new] autorelease];
    [sp setDelegate: rec];
    [sp openURL: video error: NULL];
    [sp play];
    PASS(TestMediaWaitFor(5.0, ^{ return (BOOL)sp->switched; }),
         "the failure brings in a software decoder");
    int framesThen = rec->frames;
    PASS(TestMediaWaitFor(5.0, ^{ return (BOOL)(rec->frames > framesThen + 5); }),
         "and frames keep coming after it (%d, then %d)", framesThen, rec->frames);
    [sp close];
    [sp setDelegate: nil];
    [[NSFileManager defaultManager] removeItemAtPath: video error: NULL];
  END_SET("a decoder that fails goes on in software")

  START_SET("whether there is a sound output")
    StreamPlayer *sp = [[[StreamPlayer alloc] init] autorelease];
    [sp setAudioDriverName: @"null"];
    PASS(![sp hasAudioDevice], "none before a stream is opened");
    [sp openURL: wav error: NULL];
    PASS([sp hasAudioDevice], "one while playing through a driver");
    [sp close];
    [sp setAudioDriverName: @"no-such-driver"];
    [sp openURL: wav error: NULL];
    PASS(![sp hasAudioDevice], "none when the driver does not exist");
    [sp close];
  END_SET("whether there is a sound output")

  [[NSFileManager defaultManager] removeItemAtPath: wav error: NULL];
  [[NSFileManager defaultManager] removeItemAtPath: shortWav error: NULL];
  [arp release];
  return 0;
}
