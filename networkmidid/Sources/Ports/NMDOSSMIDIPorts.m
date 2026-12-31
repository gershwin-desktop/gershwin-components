/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import "NMDOSSMIDIPorts.h"
#import "NMDDescriptorWatcher.h"
#import "NMDMIDIStreamParser.h"
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <string.h>
#include <unistd.h>

/* devfs announces neither new nor removed nodes to a user process. */
#define NMD_OSS_RESCAN_INTERVAL 3.0
/* A device that stops taking bytes must not freeze the daemon; a long sysex
 * to a slow synthesizer needs some of this. */
#define NMD_OSS_WRITE_TIMEOUT_MS 500

static NSError *NMDOSSError(NSString *what, int err)
{
  return [NSError errorWithDomain: NSPOSIXErrorDomain code: err
    userInfo: @{NSLocalizedDescriptionKey:
      [NSString stringWithFormat: @"%@: %s", what, strerror(err)]}];
}

@interface NMDOSSInput : NSObject
{
@public
  int fd;
  NMDDescriptorWatcher *watcher;
  NMDMIDIStreamParser *parser;
}
@end

@implementation NMDOSSInput
- (void) dealloc
{
  [watcher invalidate];
  close(fd);
}
@end

@interface NMDOSSOutput : NSObject
{
@public
  int fd;
}
@end

@implementation NMDOSSOutput
- (void) dealloc
{
  close(fd);
}
@end

/* The devices a session port is routed to */
@interface NMDOSSPort : NSObject
{
@public
  NSMutableSet *inputs;
  NSMutableSet *outputs;
}
@end

@implementation NMDOSSPort
- (instancetype) init
{
  if ((self = [super init]) != nil)
    {
      inputs = [NSMutableSet set];
      outputs = [NSMutableSet set];
    }
  return self;
}
@end

@implementation NMDOSSMIDIPorts
{
  NSString *_directory;
  NSMutableDictionary *_ports;    /* port number -> NMDOSSPort */
  NSMutableDictionary *_inputs;   /* device name -> NMDOSSInput */
  NSMutableDictionary *_outputs;  /* device name -> NMDOSSOutput */
  NSArray *_known;
  NSTimer *_timer;
  int _nextPort;
}

@synthesize delegate = _delegate;

- (instancetype) initWithDeviceDirectory: (NSString *)directory
{
  if ((self = [super init]) == nil) return nil;
  _directory = [directory copy];
  _ports = [NSMutableDictionary dictionary];
  _inputs = [NSMutableDictionary dictionary];
  _outputs = [NSMutableDictionary dictionary];
  _known = [self deviceNames];
  _timer = [NSTimer scheduledTimerWithTimeInterval: NMD_OSS_RESCAN_INTERVAL
                                            target: self
                                          selector: @selector(rescan)
                                          userInfo: nil
                                           repeats: YES];
  return self;
}

- (NSString *) pathOfDevice: (NSString *)name
{
  return [_directory stringByAppendingPathComponent: name];
}

- (NSArray *) deviceNames
{
  NSMutableArray *names = [NSMutableArray array];
  for (NSString *name in [[NSFileManager defaultManager]
         contentsOfDirectoryAtPath: _directory error: NULL])
    if ([name hasPrefix: @"umidi"])
      [names addObject: name];
  [names sortUsingSelector: @selector(compare:)];
  return names;
}

- (NSArray *) localPorts
{
  NSMutableArray *out = [NSMutableArray array];
  for (NSString *name in [self deviceNames])
    {
      const char *path = [[self pathOfDevice: name] fileSystemRepresentation];
      BOOL canSend = access(path, R_OK) == 0;
      BOOL canReceive = access(path, W_OK) == 0;
      /* A device the user may not open is no port to offer. */
      if (!canSend && !canReceive) continue;
      [out addObject: @{
        NMDLocalPortIdentifier: name,
        NMDLocalPortName: name,
        NMDLocalPortCanSend: @(canSend),
        NMDLocalPortCanReceive: @(canReceive) }];
    }
  return out;
}

- (int) createPortNamed: (NSString *)name error: (NSError **)error
{
  int port = _nextPort++;
  [_ports setObject: [NMDOSSPort new] forKey: @(port)];
  return port;
}

- (void) renamePort: (int)port to: (NSString *)name
{
  /* No program sees the port, so it has no name to change. */
}

/* Closes the devices no session port is routed to any more. */
- (void) closeUnusedDevices
{
  NSMutableSet *inputs = [NSMutableSet set];
  NSMutableSet *outputs = [NSMutableSet set];

  for (NMDOSSPort *p in [_ports allValues])
    {
      [inputs unionSet: p->inputs];
      [outputs unionSet: p->outputs];
    }
  for (NSString *name in [_inputs allKeys])
    if (![inputs containsObject: name]) [_inputs removeObjectForKey: name];
  for (NSString *name in [_outputs allKeys])
    if (![outputs containsObject: name]) [_outputs removeObjectForKey: name];
}

- (void) removePort: (int)port
{
  [_ports removeObjectForKey: @(port)];
  [self closeUnusedDevices];
}

- (void) drain: (NSString *)name
{
  NMDOSSInput *input = [_inputs objectForKey: name];
  uint8_t buf[256];
  ssize_t n;

  if (input == nil) return;
  while ((n = read(input->fd, buf, sizeof buf)) > 0)
    {
      NSArray *messages = [input->parser messagesFromBytes: buf
                                                    length: (NSUInteger)n];
      if ([messages count] == 0) continue;
      for (NSNumber *port in [_ports allKeys])
        {
          NMDOSSPort *p = [_ports objectForKey: port];
          if ([p->inputs containsObject: name])
            [_delegate ports: self didReceiveMessages: messages
                      onPort: [port intValue]];
        }
    }
  /* The device is gone (unplugged); keeping it watched would spin. */
  if (n == 0 || (errno != EAGAIN && errno != EINTR))
    {
      [_inputs removeObjectForKey: name];
      [self rescan];
    }
}

- (BOOL) openInput: (NSString *)name error: (NSError **)error
{
  NMDOSSInput *input;
  int fd;

  if ([_inputs objectForKey: name] != nil) return YES;
  fd = open([[self pathOfDevice: name] fileSystemRepresentation],
    O_RDONLY | O_NONBLOCK | O_CLOEXEC);
  if (fd < 0)
    {
      if (error)
        *error = NMDOSSError([NSString stringWithFormat:
          @"cannot read %@", name], errno);
      return NO;
    }
  input = [NMDOSSInput new];
  input->fd = fd;
  input->parser = [NMDMIDIStreamParser new];
  __weak NMDOSSMIDIPorts *weakSelf = self;
  input->watcher = [[NMDDescriptorWatcher alloc]
    initWithDescriptor: fd handler: ^{ [weakSelf drain: name]; }];
  [_inputs setObject: input forKey: name];
  return YES;
}

- (BOOL) openOutput: (NSString *)name error: (NSError **)error
{
  NMDOSSOutput *output;
  int fd;

  if ([_outputs objectForKey: name] != nil) return YES;
  fd = open([[self pathOfDevice: name] fileSystemRepresentation],
    O_WRONLY | O_NONBLOCK | O_CLOEXEC);
  if (fd < 0)
    {
      if (error)
        *error = NMDOSSError([NSString stringWithFormat:
          @"cannot write %@", name], errno);
      return NO;
    }
  output = [NMDOSSOutput new];
  output->fd = fd;
  [_outputs setObject: output forKey: name];
  return YES;
}

- (BOOL) connectPort: (int)port
         toLocalPort: (NSString *)identifier
               input: (BOOL)input
               error: (NSError **)error
{
  NMDOSSPort *p = [_ports objectForKey: @(port)];

  if (p == nil)
    {
      if (error) *error = NMDOSSError(@"no such port", EINVAL);
      return NO;
    }
  if (input ? ![self openInput: identifier error: error]
            : ![self openOutput: identifier error: error])
    return NO;
  [input ? p->inputs : p->outputs addObject: identifier];
  return YES;
}

- (void) disconnectPort: (int)port
          fromLocalPort: (NSString *)identifier
                  input: (BOOL)input
{
  NMDOSSPort *p = [_ports objectForKey: @(port)];
  if (p == nil) return;
  [input ? p->inputs : p->outputs removeObject: identifier];
  [self closeUnusedDevices];
}

- (void) writeData: (NSData *)data to: (NSString *)name
{
  NMDOSSOutput *output = [_outputs objectForKey: name];
  const uint8_t *b = [data bytes];
  size_t left = [data length];

  if (output == nil) return;
  while (left > 0)
    {
      ssize_t n = write(output->fd, b, left);
      if (n > 0)
        {
          b += n;
          left -= (size_t)n;
          continue;
        }
      if (n < 0 && errno == EINTR) continue;
      if (n < 0 && errno == EAGAIN)
        {
          struct pollfd pfd = { output->fd, POLLOUT, 0 };
          if (poll(&pfd, 1, NMD_OSS_WRITE_TIMEOUT_MS) > 0) continue;
        }
      NSLog(@"networkmidid: output to %@ failed, message lost: %s",
        name, strerror(errno));
      return;
    }
}

- (void) sendMessages: (NSArray *)messages fromPort: (int)port
{
  NMDOSSPort *p = [_ports objectForKey: @(port)];
  if (p == nil) return;
  for (NSString *name in p->outputs)
    for (NSData *m in messages)
      [self writeData: m to: name];
}

- (void) rescan
{
  NSArray *now = [self deviceNames];
  if ([now isEqual: _known]) return;
  _known = now;
  for (NMDOSSPort *p in [_ports allValues])
    {
      [p->inputs intersectSet: [NSSet setWithArray: now]];
      [p->outputs intersectSet: [NSSet setWithArray: now]];
    }
  [self closeUnusedDevices];
  [_delegate portsDidChangeLocalPorts: self];
}

- (NSString *) addressOfPort: (int)port
{
  return [NSString stringWithFormat: @"raw port %d", port];
}

- (NSString *) portLayerDescription
{
  return [NSString stringWithFormat: @"raw MIDI devices in %@", _directory];
}

- (void) close
{
  [_timer invalidate];
  _timer = nil;
  [_ports removeAllObjects];
  [self closeUnusedDevices];
}

@end

#if NMD_HAVE_OSS
id<NMDMIDIPorts> NMDMIDIPortsOpen(NSString *clientName,
  MIDINetworkMIDISystem **problem)
{
  return [[NMDOSSMIDIPorts alloc] initWithDeviceDirectory: @"/dev"];
}
#endif
