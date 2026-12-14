/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* publishd announces the services the Sharing pane turned on from boot on,
 * so a computer is found on the network before anyone opens the pane
 * (issue #87).  The first sets check its decisions; the last runs the
 * daemon itself against a stand-in sharing-helper and publisher, when the
 * Sharing build made obj/publishd. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "publishd-core.h"
#include <signal.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

static NSString *Read(NSString *path)
{
    return [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
}

static void Write(NSString *path, NSString *text, BOOL executable)
{
    [text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    if (executable) {
        chmod([path fileSystemRepresentation], 0755);
    }
}

/* Waits up to five seconds for a condition the daemon brings about. */
static BOOL WaitFor(BOOL (^condition)(void))
{
    for (int i = 0; i < 50; i++) {
        if (condition()) {
            return YES;
        }
        usleep(100000);
    }
    return condition();
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    /* Outside the sets, which are scopes of their own: the publisher set
     * uses the table too. */
    size_t count = 0;
    const struct pd_service *services = pd_services(&count);

    START_SET("the services")
    PASS(count == 8, "the eight services the pane can turn on");
    PASS(strcmp(services[0].name, "ssh") == 0 && strcmp(services[0].type, "_ssh._tcp") == 0
         && services[0].port == 22, "SSH is _ssh._tcp on port 22");
    BOOL distinct = YES;
    for (size_t i = 0; i < count; i++) {
        for (size_t j = i + 1; j < count; j++) {
            if (strcmp(services[i].type, services[j].type) == 0) {
                distinct = NO;
            }
        }
    }
    PASS(distinct, "no type is announced twice");
    END_SET("the services")

    START_SET("sharing-helper's answer")
    PASS(pd_status_is_running("running\n"), "running");
    PASS(pd_status_is_running("  running"), "running after blanks");
    PASS(!pd_status_is_running("stopped\n"), "stopped");
    PASS(!pd_status_is_running(""), "no answer: the helper is missing");
    PASS(!pd_status_is_running(NULL), "nothing read");
    PASS(!pd_status_is_running("running-elsewhere\n"), "only the word itself");
    END_SET("sharing-helper's answer")

    START_SET("the announced name")
    char name[64];
    pd_short_hostname("studio.example.org", name, sizeof(name));
    PASS(strcmp(name, "studio") == 0, "the domain is left out");
    pd_short_hostname("studio", name, sizeof(name));
    PASS(strcmp(name, "studio") == 0, "a name without a domain stays");
    pd_short_hostname("", name, sizeof(name));
    PASS(strcmp(name, "localhost") == 0, "no name is localhost");
    pd_short_hostname(NULL, name, sizeof(name));
    PASS(strcmp(name, "localhost") == 0, "an unknown name is localhost");
    char small[4];
    pd_short_hostname("workstation", small, sizeof(small));
    PASS(strcmp(small, "wor") == 0, "a long name is cut to fit");
    END_SET("the announced name")

    START_SET("the publisher")
    const char *argv[8];
    char port[16];
    PASS(pd_publisher_argv(PD_BACKEND_AVAHI, "studio", &services[0], port, argv) == 4
         && strcmp(argv[0], "avahi-publish-service") == 0 && strcmp(argv[1], "studio") == 0
         && strcmp(argv[2], "_ssh._tcp") == 0 && strcmp(argv[3], "22") == 0 && argv[4] == NULL,
         "avahi-publish-service NAME TYPE PORT");
    PASS(pd_publisher_argv(PD_BACKEND_DNSSD, "studio", &services[2], port, argv) == 6
         && strcmp(argv[0], "dns-sd") == 0 && strcmp(argv[1], "-R") == 0
         && strcmp(argv[3], "_rfb._tcp") == 0 && strcmp(argv[4], "local.") == 0
         && strcmp(argv[5], "5900") == 0 && argv[6] == NULL,
         "dns-sd -R NAME TYPE local. PORT");
    PASS(pd_publisher_argv(PD_BACKEND_NONE, "studio", &services[0], port, argv) == 0
         && argv[0] == NULL, "no mDNS software, no publisher");
    END_SET("the publisher")

    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"t_Publishd-%d", getpid()]];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir
                              withIntermediateDirectories:YES attributes:nil error:NULL];

    START_SET("the pid file the pane looks at")
    NSString *pidPath = [dir stringByAppendingPathComponent:@"alive.pid"];
    PASS(!pd_pidfile_alive([pidPath fileSystemRepresentation]), "no file, no publishd");
    Write(pidPath, [NSString stringWithFormat:@"%d\n", getpid()], NO);
    PASS(pd_pidfile_alive([pidPath fileSystemRepresentation]), "a running process");
    pid_t gone = fork();
    if (gone == 0) {
        _exit(0);
    }
    waitpid(gone, NULL, 0);
    Write(pidPath, [NSString stringWithFormat:@"%d\n", gone], NO);
    PASS(!pd_pidfile_alive([pidPath fileSystemRepresentation]), "a process that ended");
    Write(pidPath, @"publishd\n", NO);
    PASS(!pd_pidfile_alive([pidPath fileSystemRepresentation]), "a damaged file");
    Write(pidPath, @"1\n", NO);
    PASS(!pd_pidfile_alive([pidPath fileSystemRepresentation]), "init is never publishd");
    END_SET("the pid file the pane looks at")

    START_SET("publishd itself")
    NSString *daemonPath = [[[NSFileManager defaultManager] currentDirectoryPath]
        stringByAppendingPathComponent:@"../obj/publishd"];
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:daemonPath]) {
        /* Not built: gmake in Sharing first.  CI builds it. */
        PASS(YES, "publishd is not built here; the run is left out");
    } else {
        /* A sharing-helper that reports what a file says, and a publisher
         * that writes down how it was started and stays until stopped. */
        NSString *state = [dir stringByAppendingPathComponent:@"ssh-state"];
        NSString *helper = [dir stringByAppendingPathComponent:@"sharing-helper"];
        NSString *bin = [dir stringByAppendingPathComponent:@"bin"];
        NSString *started = [dir stringByAppendingPathComponent:@"published"];
        NSString *publisherPid = [dir stringByAppendingPathComponent:@"publisher.pid"];
        NSString *daemonPid = [dir stringByAppendingPathComponent:@"publishd.pid"];
        [[NSFileManager defaultManager] createDirectoryAtPath:bin
                                  withIntermediateDirectories:YES attributes:nil error:NULL];
        Write(state, @"running\n", NO);
        Write(helper, [NSString stringWithFormat:
            @"#!/bin/sh\ncase \"$1\" in ssh-status) cat '%@';; *) echo stopped;; esac\n", state], YES);
        Write([bin stringByAppendingPathComponent:@"avahi-publish-service"],
              [NSString stringWithFormat:
                  @"#!/bin/sh\necho \"$*\" >> '%@'\necho $$ > '%@'\nexec sleep 300\n",
                  started, publisherPid], YES);

        pid_t daemon = fork();
        if (daemon == 0) {
            NSString *path = [NSString stringWithFormat:@"%@:/usr/bin:/bin", bin];
            setenv("PATH", [path fileSystemRepresentation], 1);
            execl([daemonPath fileSystemRepresentation], "publishd", "-f", "-i", "1",
                  "-h", [helper fileSystemRepresentation],
                  "-p", [daemonPid fileSystemRepresentation], (char *)NULL);
            _exit(127);
        }

        PASS(WaitFor(^{ return (BOOL)pd_pidfile_alive([daemonPid fileSystemRepresentation]); }),
             "publishd writes its pid file, which the pane looks for");
        PASS(WaitFor(^{ return (BOOL)([Read(started) length] > 0); }),
             "a running service is announced without the Sharing pane");
        NSString *line = [[Read(started) componentsSeparatedByString:@"\n"] firstObject];
        PASS([line hasSuffix:@" _ssh._tcp 22"], "as _ssh._tcp on port 22 (%s)", [line UTF8String]);
        PASS([[Read(started) componentsSeparatedByString:@"\n"] count] == 2,
             "once, not again on every round");

        int publisher = [Read(publisherPid) intValue];
        Write(state, @"stopped\n", NO);
        PASS(publisher > 0 && WaitFor(^{ return (BOOL)(kill(publisher, 0) != 0); }),
             "turning the service off ends its announcement");

        Write(started, @"", NO);
        Write(state, @"running\n", NO);
        PASS(WaitFor(^{ return (BOOL)([Read(started) length] > 0); }),
             "turning it on again announces it again");
        publisher = [Read(publisherPid) intValue];

        kill(daemon, SIGTERM);
        int status = 0;
        waitpid(daemon, &status, 0);
        PASS(WIFEXITED(status) && WEXITSTATUS(status) == 0, "SIGTERM stops publishd");
        PASS(kill(publisher, 0) != 0, "and every announcement with it");
        PASS(![[NSFileManager defaultManager] fileExistsAtPath:daemonPid],
             "the pid file goes, so the pane announces on its own again");
    }
    END_SET("publishd itself")

    [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
    [pool release];
    return 0;
}
