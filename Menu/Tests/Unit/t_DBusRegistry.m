/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The DBusMenu registrations (MBDBusRegistry): keyed so that a reused
   window id, a late unregister of another program or an answer for an
   earlier registration cannot touch the new one; programs that leave the
   bus; registrations from X properties; the bound on windows. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MBDBusRegistry.h"

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("registering")
        MBDBusRegistry *registry = [[MBDBusRegistry new] autorelease];
        MBDBusRegistration *replaced = (id)@"unset";
        MBDBusRegistration *first = [registry registerWindow:7 service:@":1.5" path:@"/menu/1"
                                                       owner:@":1.5" replaced:&replaced];
        PASS(first != nil && replaced == nil && [registry registrationForWindow:7] == first,
             "a window registers");
        PASS([registry registerWindow:0 service:@":1.5" path:@"/m" owner:@":1.5"
                             replaced:NULL] == nil, "window 0 is no window (Q150)");
        PASS([registry registerWindow:8 service:@"" path:@"/m" owner:nil replaced:NULL] == nil
             && [registry registerWindow:8 service:@":1.5" path:nil owner:nil replaced:NULL] == nil,
             "no service or path, no registration");
        MBDBusRegistration *again = [registry registerWindow:7 service:@":1.5" path:@"/menu/1"
                                                       owner:@":1.5" replaced:&replaced];
        PASS(again != first && replaced == first && again.generation > first.generation,
             "registering again is a new registration (Q153)");
        PASS([registry isCurrent:again] && ![registry isCurrent:first],
             "an answer for the earlier one is recognised as stale");
    END_SET("registering")

    START_SET("a reused window id (Q006, Q151)")
        MBDBusRegistry *registry = [[MBDBusRegistry new] autorelease];
        [registry registerWindow:7 service:@":1.5" path:@"/m" owner:@":1.5" replaced:NULL];
        MBDBusRegistration *relaunched = [registry registerWindow:7 service:@":1.9" path:@"/m"
                                                            owner:@":1.9" replaced:NULL];
        PASS([registry unregisterWindow:7 sender:@":1.5"] == nil
             && [registry registrationForWindow:7] == relaunched,
             "the old program's late unregister leaves the new registration");
        PASS([registry forgetOwner:@":1.5"].count == 0 && [registry registrationForWindow:7] != nil,
             "the old program leaving the bus leaves it too");
        PASS([registry unregisterWindow:7 sender:@":1.9"] == relaunched
             && [registry registrationForWindow:7] == nil, "its own program unregisters it");
        PASS([registry unregisterWindow:7 sender:@":1.9"] == nil, "twice is nothing");
    END_SET("a reused window id (Q006, Q151)")

    START_SET("programs that leave (Q161)")
        MBDBusRegistry *registry = [[MBDBusRegistry new] autorelease];
        [registry registerWindow:1 service:@":1.5" path:@"/a" owner:@":1.5" replaced:NULL];
        [registry registerWindow:2 service:@":1.5" path:@"/b" owner:@":1.5" replaced:NULL];
        [registry registerWindow:3 service:@":1.6" path:@"/a" owner:@":1.6" replaced:NULL];
        NSArray *gone = [registry forgetOwner:@":1.5"];
        PASS([gone count] == 2 && [registry registrationForWindow:1] == nil
             && [registry registrationForWindow:3] != nil, "all of its windows go, no other");
        MBDBusRegistration *gone3 = [registry forgetWindow:3];
        PASS(gone3.window == 3 && [registry registrationForWindow:3] == nil,
             "a destroyed window goes");
        [registry registerWindow:4 service:@":1.7" path:@"/a" owner:@":1.7" replaced:NULL];
        PASS([[registry forgetAll] count] == 1 && [registry registrationForWindow:4] == nil,
             "a lost bus takes everything");
    END_SET("programs that leave (Q161)")

    START_SET("signals")
        MBDBusRegistry *registry = [[MBDBusRegistry new] autorelease];
        [registry registerWindow:1 service:@":1.5" path:@"/a" owner:@":1.5" replaced:NULL];
        [registry registerWindow:2 service:@":1.5" path:@"/b" owner:@":1.5" replaced:NULL];
        [registry registerWindow:3 service:@":1.6" path:@"/a" owner:@":1.6" replaced:NULL];
        NSArray *found = [registry registrationsOfSender:@":1.5" path:@"/a"];
        PASS([found count] == 1 && [found[0] window] == 1, "by sender and path");
    END_SET("signals")

    START_SET("registrations from X properties (Q152, Q155)")
        MBDBusRegistry *registry = [[MBDBusRegistry new] autorelease];
        MBDBusRegistration *props = [registry registerWindow:5 service:@"org.example.App"
                                                        path:@"/menu" owner:nil replaced:NULL];
        PASS([[registry registrationsWaitingForName:@"org.example.App"] containsObject:props],
             "a registration under a bus name waits for that name");
        PASS([registry registrationsOfSender:@":1.8" path:@"/menu"].count == 0,
             "before the program answered, its signals are not matched by a guess");
        props.owner = @":1.8";
        PASS([registry registrationsOfSender:@":1.8" path:@"/menu"].count == 1,
             "once it answered, by its unique name");
        props.layout = @[];
        PASS([registry registrationsWaitingForName:@"org.example.App"].count == 0,
             "a registration that has its menus waits no more");
        PASS([registry unregisterWindow:5 sender:@"org.example.App"] == nil
             && [registry unregisterWindow:5 sender:@":1.8"] == props,
             "unregistered by its program's unique name");
    END_SET("registrations from X properties (Q152, Q155)")

    START_SET("the bound (Q161)")
        MBDBusRegistry *registry = [[[MBDBusRegistry alloc] initWithCapacity:3] autorelease];
        for (unsigned long window = 1; window <= 5; window++) {
            [registry registerWindow:window service:@":1.5" path:@"/m" owner:@":1.5"
                            replaced:NULL];
        }
        PASS([registry registrationForWindow:1] == nil && [registry registrationForWindow:2] == nil
             && [registry registrationForWindow:5] != nil, "the oldest windows go first");
        [registry registerWindow:3 service:@":1.5" path:@"/m" owner:@":1.5" replaced:NULL];
        PASS([registry registrationForWindow:4] != nil,
             "registering a known window again drops nothing");
    END_SET("the bound (Q161)")

    [pool release];
    return 0;
}
