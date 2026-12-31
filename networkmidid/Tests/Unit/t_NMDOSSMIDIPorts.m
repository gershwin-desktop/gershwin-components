/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "NMDOSSMIDIPorts.h"
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>

@interface Sink : NSObject <NMDMIDIPortsDelegate>
{
@public
  NSMutableArray *received;
  int port;
  int changes;
}
@end

@implementation Sink
- (void) ports: (id<NMDMIDIPorts>)ports
  didReceiveMessages: (NSArray *)messages
              onPort: (int)p
{
  port = p;
  [received addObjectsFromArray: messages];
}
- (void) portsDidChangeLocalPorts: (id<NMDMIDIPorts>)ports
{
  changes++;
}
@end

static void spin(void)
{
  [[NSRunLoop currentRunLoop]
    runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [[NSProcessInfo processInfo] globallyUniqueString]];
  NSString *device = [dir stringByAppendingPathComponent: @"umidi0.0"];
  const uint8_t noteOn[] = { 0x90, 60, 100 };
  uint8_t buf[16];
  Sink *sink = [Sink new];
  NMDOSSMIDIPorts *ports;
  NSDictionary *local;
  NSError *error = nil;
  int writer, reader, port;

  [fm createDirectoryAtPath: dir withIntermediateDirectories: YES
                 attributes: nil error: NULL];
  mkfifo([device fileSystemRepresentation], 0600);
  [[NSData data] writeToFile: [dir stringByAppendingPathComponent: @"null"]
                  atomically: NO];

  sink->received = [NSMutableArray new];
  ports = [[NMDOSSMIDIPorts alloc] initWithDeviceDirectory: dir];
  [ports setDelegate: sink];

  PASS([[ports localPorts] count] == 1, "only MIDI devices are local ports");
  local = [[ports localPorts] firstObject];
  PASS_EQUAL([local objectForKey: NMDLocalPortIdentifier], @"umidi0.0",
    "a port is identified by its device name");
  PASS([[local objectForKey: NMDLocalPortCanSend] boolValue]
    && [[local objectForKey: NMDLocalPortCanReceive] boolValue],
    "a readable and writable device sends and receives");

  port = [ports createPortNamed: @"Session" error: &error];
  PASS(port >= 0, "a session port is created");

  PASS([ports connectPort: port toLocalPort: @"umidi0.0" input: YES
                    error: &error], "the device is connected as input");
  writer = open([device fileSystemRepresentation], O_WRONLY | O_NONBLOCK);
  write(writer, noteOn, 3);
  spin();
  PASS([sink->received count] == 1 && sink->port == port
    && [[sink->received firstObject]
      isEqual: [NSData dataWithBytes: noteOn length: 3]],
    "what the device sends arrives at the session port");

  [ports disconnectPort: port fromLocalPort: @"umidi0.0" input: YES];
  reader = open([device fileSystemRepresentation], O_RDONLY | O_NONBLOCK);
  PASS([ports connectPort: port toLocalPort: @"umidi0.0" input: NO
                    error: &error], "the device is connected as output");
  [ports sendMessages: [NSArray arrayWithObject:
    [NSData dataWithBytes: noteOn length: 3]] fromPort: port];
  PASS(read(reader, buf, sizeof buf) == 3 && memcmp(buf, noteOn, 3) == 0,
    "what the session port sends arrives at the device");

  PASS([ports connectPort: port toLocalPort: @"umidi9.0" input: YES
                    error: &error] == NO && error != nil,
    "a device that is not there cannot be connected");

  [ports rescan];
  PASS(sink->changes == 0, "nothing is reported while nothing changes");
  unlink([device fileSystemRepresentation]);
  [ports rescan];
  PASS(sink->changes == 1 && [[ports localPorts] count] == 0,
    "removing a device is reported once");

  [ports close];
  close(writer);
  close(reader);
  [fm removeItemAtPath: dir error: NULL];
  [ports release];
  [sink release];
  [pool release];
  return 0;
}
