/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
/* Workspace keeps the desktop and Dock settings in the domain of its own
 * bundle identifier. */
#import <Foundation/Foundation.h>

static NSString *const WorkspaceDomain = @"org.gnustep.Workspace";

/* Synchronized first because Workspace may have written since the last look. */
static inline NSDictionary *WorkspaceDomainRead(void)
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

  [defaults synchronize];
  return [defaults persistentDomainForName: WorkspaceDomain];
}

/* Only the given keys are replaced, so nothing else kept there is lost. */
static inline void WorkspaceDomainMerge(NSDictionary *changes)
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSMutableDictionary *domain;

  domain = [NSMutableDictionary dictionaryWithDictionary: WorkspaceDomainRead()];
  [domain addEntriesFromDictionary: changes];
  [defaults setPersistentDomain: domain forName: WorkspaceDomain];
  [defaults synchronize];
}
