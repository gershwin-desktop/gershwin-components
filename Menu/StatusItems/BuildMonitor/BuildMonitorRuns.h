/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The rules of the build monitor, without windows, processes or network,
 * so they are tested alone (t_BuildMonitorRuns). */

#import <Foundation/Foundation.h>

/* A repository's state from GitHub's answer to
   /repos/<owner>/<name>/actions/runs (body and HTTP status): "failure"
   when the newest run of any workflow failed, else "running" while one
   runs or waits, else "success" when one passed, else "unknown"; "error"
   when the request failed or the answer is no list of runs.
   *rateLimited says whether GitHub refused for its hourly limit. */
NSString *BMRepositoryStatus(NSData *body, NSInteger httpStatus, BOOL *rateLimited);

/* Seconds between checks: as often as GitHub's hourly limit allows for
   that many repositories (60 requests an hour without a token, 5,000
   with one), never more often than once a minute. */
NSTimeInterval BMPollInterval(NSUInteger repositories, BOOL token);

/* The bar's icon for the states of the repositories checked last
   (values as BMRepositoryStatus gives; a repository not checked yet has
   none). */
NSString *BMIconName(NSArray *repositories, NSDictionary *states);

/* The repositories of the settings panel's text: one owner/name a line,
   blanks around them and empty lines left out. */
NSArray *BMRepositoriesFromText(NSString *text);
