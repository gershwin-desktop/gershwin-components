/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/NSApplication.h>
#import <AppKit/NSWindow.h>
#import <AppKit/NSView.h>
#import <AppKit/NSTableView.h>
#import <AppKit/NSScrollView.h>
#import <AppKit/NSTextView.h>
#import <AppKit/NSSearchField.h>
#import <Foundation/NSNetServices.h>

@interface NetworkBrowser : NSResponder
    <NSNetServiceBrowserDelegate, NSNetServiceDelegate,
     NSTableViewDataSource, NSTableViewDelegate>
{
  NSWindow *window;
  NSTableView *typesTable;
  NSTableView *servicesTable;
  NSTextView *detailsText;
  NSTextField *typesHint;
  NSTextField *servicesHint;
  NSTextField *detailsHint;
  NSNetServiceBrowser *typeBrowser;
  NSNetServiceBrowser *serviceBrowser;
  NSMutableArray *types;
  NSMutableArray *services;
  NSSearchField *filterField;
  NSString *filterText;
  NSMutableSet *failedResolves;
  BOOL applyingFilter;
  NSMutableSet *askedModels;
  NSMutableDictionary *hostModels;
}

- (void)applicationDidFinishLaunching:(NSNotification *)aNotification;
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)theApp;
- (void)openSelectedServiceInBrowser:(id)sender;
- (NSURL *)selectedServiceURL;
- (void)filterChanged:(id)sender;
- (void)resolveAgain:(id)sender;
- (void)copyHostAndPort:(id)sender;
- (void)copyAddress:(id)sender;
- (void)copyConnection:(id)sender;

@end
