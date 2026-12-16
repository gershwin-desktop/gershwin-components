/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The one thread on which Menu talks to GNUstep programs over Distributed
   Objects away from the main thread.

   GNUstep keeps a connection per thread (+[NSConnection defaultConnection],
   which connectionWithRegisteredName: uses) in the thread's dictionary.
   When the thread ends, that connection is torn down, and if the program at
   the other end died meanwhile the teardown touches a port handle that is
   already gone: Menu crashed that way (SIGSEGV in -[GSMessageHandle
   invalidate] under exitedThread) after a program crashed.  The threads of
   the dispatch library come and go as they please, so the lookups ran on
   them now and then hit it.  This thread never ends. */

#import <Foundation/Foundation.h>

/* Runs block on the worker thread, after the blocks given before it, each
   in an autorelease pool of its own.  Returns at once. */
void MenuDOWorkerPerform(void (^block)(void));

/* The worker thread, started on first use. */
NSThread *MenuDOWorkerThread(void);
