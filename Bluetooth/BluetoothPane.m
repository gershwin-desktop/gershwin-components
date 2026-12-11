/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BluetoothPane.h"
#import "BluetoothController.h"
#import "BlueZBackend.h"
#import "NextBSDBluetoothBackend.h"

@implementation BluetoothPane

/* On Linux the pane stays visible without bluetoothctl: OnDemand offers to
   install it, from the Dependencies.plist in this bundle, when the pane is
   selected.  NextBSD has its own stack in the base system.  Elsewhere the
   pane only shows when a stack it can drive is there.

   FreeBSD's own stack is deliberately not driven: hcsecd pairs only with a
   PIN taken from the root-owned hcsecd.conf and has no Secure Simple
   Pairing, so no number can be compared or shown; nothing in the base
   system pairs or uses LE devices, so LE-only mice and keyboards cannot
   work; bthidd needs a root-edited bthidd.conf per device; and there is
   no audio profile a user session can turn on.  A pane that pairs some
   old keyboards through sudo and fails for everything else would do more
   harm than good, so the pane stays hidden there. */
+ (BOOL)isCompatible {
#ifdef __linux__
  return YES;
#else
  return [NextBSDBluetoothBackend isSupportedSystem] || [BlueZBackend isInstalled];
#endif
}

+ (NSString *)compatibilityReason {
  return @"Neither bluetoothctl (BlueZ) nor NextBSD's bluetooth command was found";
}

- (id)initWithBundle:(NSBundle *)bundle
{
    self = [super initWithBundle:bundle];
    if (self) {
        controller = [[BluetoothController alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [pollTimer invalidate];
    [pollTimer release];
    [controller release];
    [super dealloc];
}

- (NSView *)loadMainView
{
    if (_mainView == nil) {
        _mainView = [[controller createMainView] retain];
    }
    return _mainView;
}

- (NSString *)mainNibName
{
    return nil;
}

/* The host may load the view without ever showing it (search indexing), so
   querying bluetoothctl is deferred to here; this also re-reads state that
   changed while the pane was not shown. */
- (void)didSelect
{
    [super didSelect];
    [controller refreshFromSystem];
    [self startPolling];
}

- (void)didUnselect
{
    [self stopPolling];
    [super didUnselect];
}

- (BOOL)autoSaveTextFields
{
    return YES;
}

#pragma mark - Polling

- (void)startPolling
{
    if (pollTimer) return;
    pollTimer = [[NSTimer scheduledTimerWithTimeInterval:2.0
                                                  target:self
                                                selector:@selector(pollTick:)
                                                userInfo:nil
                                                 repeats:YES] retain];
}

- (void)stopPolling
{
    if (!pollTimer) return;
    [pollTimer invalidate];
    [pollTimer release];
    pollTimer = nil;
}

- (void)pollTick:(NSTimer *)timer
{
    (void)timer;
    [controller pollDevices];
}

@end
