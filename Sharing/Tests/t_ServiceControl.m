/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Turning the Sharing pane's services on and off with each init system:
 * the commands given, the links and files changed for the next boot, and
 * whether a service runs. Everything happens below a scratch root, and a
 * stand-in runner records the commands instead of running them. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include <string.h>
#include <unistd.h>
#include "service-control.h"

typedef struct {
    char log[32][256];
    int count;
    /* Commands answered with 0; every other one fails with 1. */
    const char *succeed[16];
    const char *output;
} Recorder;

static int Record(char *const argv[], char *out, size_t outlen, void *ctx)
{
    Recorder *recorder = ctx;
    char line[256] = "";
    for (int i = 0; argv[i] != NULL; i++) {
        if (i > 0) {
            strncat(line, " ", sizeof(line) - strlen(line) - 1);
        }
        strncat(line, argv[i], sizeof(line) - strlen(line) - 1);
    }
    if (recorder->count < 32) {
        strcpy(recorder->log[recorder->count++], line);
    }
    if (out != NULL && outlen > 0) {
        snprintf(out, outlen, "%s", recorder->output ? recorder->output : "");
    }
    for (int i = 0; i < 16 && recorder->succeed[i] != NULL; i++) {
        if (strcmp(recorder->succeed[i], line) == 0) {
            return 0;
        }
    }
    return 1;
}

static NSString *Log(Recorder *recorder)
{
    NSMutableArray *lines = [NSMutableArray array];
    for (int i = 0; i < recorder->count; i++) {
        [lines addObject:[NSString stringWithUTF8String:recorder->log[i]]];
    }
    return [lines componentsJoinedByString:@"\n"];
}

static NSString *Root(void)
{
    static int number = 0;
    NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"t_ServiceControl-%d-%d", getpid(), number++]];
    [[NSFileManager defaultManager] createDirectoryAtPath:root withIntermediateDirectories:YES
                                               attributes:nil error:NULL];
    return root;
}

static void Make(NSString *root, NSString *path, NSString *contents)
{
    NSString *full = [root stringByAppendingPathComponent:path];
    [[NSFileManager defaultManager] createDirectoryAtPath:[full stringByDeletingLastPathComponent]
                              withIntermediateDirectories:YES attributes:nil error:NULL];
    [contents writeToFile:full atomically:NO encoding:NSUTF8StringEncoding error:NULL];
}

static void Dir(NSString *root, NSString *path)
{
    [[NSFileManager defaultManager] createDirectoryAtPath:[root stringByAppendingPathComponent:path]
                              withIntermediateDirectories:YES attributes:nil error:NULL];
}

static BOOL IsLink(NSString *root, NSString *path)
{
    NSDictionary *attributes = [[NSFileManager defaultManager]
        fileAttributesAtPath:[root stringByAppendingPathComponent:path] traverseLink:NO];
    return [[attributes fileType] isEqualToString:NSFileTypeSymbolicLink];
}

static const char *const sshNames[] = { "ssh", "sshd", NULL };
static const char *const sshPidfiles[] = { "/run/sshd.pid", NULL };
static const ServiceInfo ssh = {
    .names = sshNames,
    .process = "sshd",
    .pidfiles = sshPidfiles,
    .systemd_socket = "ssh.socket",
    .launchd_job = "/System/Library/LaunchDaemons/com.openssh.sshd.plist",
    .launchd_pidfile = "/var/run/sshd.pid",
};

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSFileManager *files = [NSFileManager defaultManager];

    START_SET("which init system started the computer")
        NSString *root = Root();
        const char *r = [root fileSystemRepresentation];
        PASS(service_linux_init(r) == SERVICE_INIT_SYSV, "without a mark, sysvinit");
        Dir(root, @"run/openrc");
        PASS(service_linux_init(r) == SERVICE_INIT_OPENRC, "OpenRC");
        Dir(root, @"run/runit");
        PASS(service_linux_init(r) == SERVICE_INIT_RUNIT, "runit");
        Make(root, @"run/dinitctl", @"");
        PASS(service_linux_init(r) == SERVICE_INIT_DINIT, "dinit");
        Dir(root, @"run/s6-rc");
        PASS(service_linux_init(r) == SERVICE_INIT_S6, "s6");
        Dir(root, @"run/systemd/system");
        PASS(service_linux_init(r) == SERVICE_INIT_SYSTEMD, "systemd before all others");
        [files removeItemAtPath:root error:NULL];
    END_SET("which init system started the computer")

    START_SET("systemd")
        NSString *root = Root();
        const char *r = [root fileSystemRepresentation];
        PASS(service_name(SERVICE_INIT_SYSTEMD, r, &ssh) == NULL, "nothing installed, no name");
        Recorder none = { .count = 0 };
        PASS(service_set(SERVICE_INIT_SYSTEMD, r, &ssh, 0, Record, &none) == 0 && none.count == 0,
             "stopping a service that is not installed does nothing");
        PASS(service_set(SERVICE_INIT_SYSTEMD, r, &ssh, 1, Record, &none) == -1,
             "starting it cannot work");

        Make(root, @"usr/lib/systemd/system/sshd.service", @"");
        PASS(strcmp(service_name(SERVICE_INIT_SYSTEMD, r, &ssh), "sshd") == 0, "Arch calls it sshd");
        Recorder arch = { .succeed = { "systemctl enable --now sshd.service" } };
        PASS(service_set(SERVICE_INIT_SYSTEMD, r, &ssh, 1, Record, &arch) == 0, "started");
        PASS_EQUAL(Log(&arch), @"systemctl enable --now sshd.service", "now and at every boot");

        Make(root, @"lib/systemd/system/ssh.service", @"");
        Make(root, @"lib/systemd/system/ssh.socket", @"");
        PASS(strcmp(service_name(SERVICE_INIT_SYSTEMD, r, &ssh), "ssh") == 0,
             "Debian's ssh, whose sshd is an alias systemctl enable refuses");
        Recorder ubuntu = { .succeed = { "systemctl disable --now ssh.service", "systemctl disable --now ssh.socket" } };
        PASS(service_set(SERVICE_INIT_SYSTEMD, r, &ssh, 0, Record, &ubuntu) == 0, "stopped");
        PASS_EQUAL(Log(&ubuntu), @"systemctl disable --now ssh.service\nsystemctl disable --now ssh.socket",
                   "the socket too, which would start it with the next connection");
        Recorder socket = { .succeed = { "systemctl is-active --quiet ssh.socket" } };
        PASS(service_running(SERVICE_INIT_SYSTEMD, r, &ssh, Record, &socket) == 1,
             "a listening socket counts as running");
        Recorder refused = { .count = 0 };
        PASS(service_set(SERVICE_INIT_SYSTEMD, r, &ssh, 1, Record, &refused) == -1,
             "a refusal is reported");
        [files removeItemAtPath:root error:NULL];
    END_SET("systemd")

    START_SET("the pid file")
        NSString *root = Root();
        const char *r = [root fileSystemRepresentation];
        Make(root, @"run/sshd.pid", @"4242\n");
        Make(root, @"proc/4242/comm", @"sshd\n");
        Recorder quiet = { .count = 0 };
        PASS(service_running(SERVICE_INIT_RUNIT, r, &ssh, Record, &quiet) == 1 && quiet.count == 0,
             "a live sshd named in its pid file runs, asked of no init system");
        Make(root, @"proc/4242/comm", @"bash\n");
        PASS(service_running(SERVICE_INIT_RUNIT, r, &ssh, Record, &quiet) == 0,
             "a pid that went to another program does not count");
        [files removeItemAtPath:root error:NULL];
    END_SET("the pid file")

    START_SET("sysvinit")
        NSString *root = Root();
        const char *r = [root fileSystemRepresentation];
        Make(root, @"etc/init.d/ssh", @"");
        NSString *script = [root stringByAppendingPathComponent:@"etc/init.d/ssh"];
        NSString *stop = [script stringByAppendingString:@" stop"];
        Recorder devuan = { .succeed = { [stop UTF8String] } };
        PASS(service_set(SERVICE_INIT_SYSV, r, &ssh, 0, Record, &devuan) == 0, "stopped");
        PASS_EQUAL(Log(&devuan), ([NSString stringWithFormat:@"%@\nupdate-rc.d ssh disable", stop]),
                   "with its script, and not at boot either");
        NSString *status = [script stringByAppendingString:@" status"];
        Recorder running = { .succeed = { [status UTF8String] } };
        PASS(service_running(SERVICE_INIT_SYSV, r, &ssh, Record, &running) == 1, "its script says it runs");
        [files removeItemAtPath:root error:NULL];
    END_SET("sysvinit")

    START_SET("OpenRC")
        NSString *root = Root();
        const char *r = [root fileSystemRepresentation];
        Make(root, @"etc/init.d/sshd", @"");
        Recorder start = { .succeed = { "rc-update add sshd default", "rc-service sshd start" } };
        PASS(service_set(SERVICE_INIT_OPENRC, r, &ssh, 1, Record, &start) == 0, "started");
        PASS_EQUAL(Log(&start), @"rc-update add sshd default\nrc-service sshd start", "in the default runlevel");
        Recorder stop = { .succeed = { "rc-service sshd stop" } };
        PASS(service_set(SERVICE_INIT_OPENRC, r, &ssh, 0, Record, &stop) == 0,
             "stopped, also when it was not in the runlevel");
        PASS_EQUAL(Log(&stop), @"rc-update del sshd default\nrc-service sshd stop", "taken out of it");
        Recorder status = { .succeed = { "rc-service sshd status" } };
        PASS(service_running(SERVICE_INIT_OPENRC, r, &ssh, Record, &status) == 1, "rc-service says it runs");
        [files removeItemAtPath:root error:NULL];
    END_SET("OpenRC")

    START_SET("runit on Void")
        NSString *root = Root();
        const char *r = [root fileSystemRepresentation];
        Make(root, @"etc/sv/sshd/run", @"");
        Dir(root, @"etc/runit/runsvdir/default");
        Dir(root, @"var");
        [files createSymbolicLinkAtPath:[root stringByAppendingPathComponent:@"var/service"]
                            pathContent:[root stringByAppendingPathComponent:@"etc/runit/runsvdir/default"]];
        Recorder start = { .count = 0 };
        PASS(service_set(SERVICE_INIT_RUNIT, r, &ssh, 1, Record, &start) == 0, "started");
        PASS(IsLink(root, @"etc/runit/runsvdir/default/sshd"), "linked for every boot, which Void runs now");
        PASS([Log(&start) hasPrefix:@"sv up "] && [Log(&start) hasSuffix:@"var/service/sshd"], "and brought up");
        Make(root, @"var/service/sshd/supervise/stat", @"run\n");
        PASS(service_running(SERVICE_INIT_RUNIT, r, &ssh, Record, &start) == 1, "runsv says it runs");
        Recorder stop = { .count = 0 };
        PASS(service_set(SERVICE_INIT_RUNIT, r, &ssh, 0, Record, &stop) == 0, "stopped");
        PASS(![files fileExistsAtPath:[root stringByAppendingPathComponent:@"etc/runit/runsvdir/default/sshd"]],
             "and gone from the boot");
        PASS([Log(&stop) hasPrefix:@"sv down "], "taken down first");
        [files removeItemAtPath:root error:NULL];
    END_SET("runit on Void")

    START_SET("runit on Artix")
        NSString *root = Root();
        const char *r = [root fileSystemRepresentation];
        Make(root, @"etc/runit/sv/sshd/run", @"");
        Dir(root, @"etc/runit/runsvdir/default");
        Dir(root, @"run/runit/service");
        Recorder start = { .count = 0 };
        PASS(service_set(SERVICE_INIT_RUNIT, r, &ssh, 1, Record, &start) == 0, "started");
        PASS(IsLink(root, @"etc/runit/runsvdir/default/sshd") && IsLink(root, @"run/runit/service/sshd"),
             "linked for every boot and for now");
        Recorder stop = { .count = 0 };
        service_set(SERVICE_INIT_RUNIT, r, &ssh, 0, Record, &stop);
        PASS(!IsLink(root, @"etc/runit/runsvdir/default/sshd") && !IsLink(root, @"run/runit/service/sshd"),
             "both links gone when stopped");
        [files removeItemAtPath:root error:NULL];
    END_SET("runit on Artix")

    START_SET("s6")
        NSString *root = Root();
        const char *r = [root fileSystemRepresentation];
        Make(root, @"etc/s6/sv/sshd/type", @"bundle\n");
        Dir(root, @"etc/s6/adminsv/default/contents.d");
        Recorder start = { .succeed = { "s6-db-reload", "s6-rc -u change sshd" } };
        PASS(service_set(SERVICE_INIT_S6, r, &ssh, 1, Record, &start) == 0, "started");
        PASS([files fileExistsAtPath:[root stringByAppendingPathComponent:@"etc/s6/adminsv/default/contents.d/sshd"]],
             "in the default bundle, which starts at boot");
        PASS_EQUAL(Log(&start), @"s6-db-reload\ns6-rc -u change sshd", "compiled and brought up");
        Recorder stop = { .succeed = { "s6-db-reload", "s6-rc -d change sshd" } };
        PASS(service_set(SERVICE_INIT_S6, r, &ssh, 0, Record, &stop) == 0, "stopped");
        PASS(![files fileExistsAtPath:[root stringByAppendingPathComponent:@"etc/s6/adminsv/default/contents.d/sshd"]],
             "and out of the bundle");
        Recorder list = { .succeed = { "s6-rc -a list" }, .output = "udevd\nsshd\n" };
        PASS(service_running(SERVICE_INIT_S6, r, &ssh, Record, &list) == 1, "s6-rc lists it as up");
        Recorder other = { .succeed = { "s6-rc -a list" }, .output = "sshd-log\n" };
        PASS(service_running(SERVICE_INIT_S6, r, &ssh, Record, &other) == 0, "only its own name counts");
        [files removeItemAtPath:root error:NULL];
    END_SET("s6")

    START_SET("dinit")
        NSString *root = Root();
        const char *r = [root fileSystemRepresentation];
        Make(root, @"etc/dinit.d/sshd", @"");
        Recorder start = { .succeed = { "dinitctl enable sshd" } };
        PASS(service_set(SERVICE_INIT_DINIT, r, &ssh, 1, Record, &start) == 0, "enable starts it too");
        Recorder stop = { .succeed = { "dinitctl disable sshd" } };
        PASS(service_set(SERVICE_INIT_DINIT, r, &ssh, 0, Record, &stop) == 0, "stopped");
        PASS_EQUAL(Log(&stop), @"dinitctl stop sshd\ndinitctl disable sshd", "and disabled");
        [files removeItemAtPath:root error:NULL];
    END_SET("dinit")

    START_SET("FreeBSD, OpenBSD and NextBSD")
        NSString *root = Root();
        const char *r = [root fileSystemRepresentation];
        Make(root, @"etc/rc.d/sshd", @"");
        Recorder freebsd = { .succeed = { "sysrc sshd_enable=NO" } };
        PASS(service_set(SERVICE_INIT_BSDRC, r, &ssh, 0, Record, &freebsd) == 0, "FreeBSD: stopped");
        PASS_EQUAL(Log(&freebsd), @"service sshd stop\nsysrc sshd_enable=NO", "and off in rc.conf");
        Recorder status = { .succeed = { "service sshd onestatus" } };
        PASS(service_running(SERVICE_INIT_BSDRC, r, &ssh, Record, &status) == 1,
             "onestatus, which also sees a daemon started by hand");
        Recorder openbsd = { .succeed = { "rcctl enable sshd" } };
        PASS(service_set(SERVICE_INIT_RCCTL, r, &ssh, 1, Record, &openbsd) == 0, "OpenBSD: started");
        PASS_EQUAL(Log(&openbsd), @"rcctl enable sshd\nrcctl start sshd", "enabled, then started");

        Make(root, @"System/Library/LaunchDaemons/com.openssh.sshd.plist", @"");
        Recorder nextbsd = { .succeed = { "launchctl unload -w /System/Library/LaunchDaemons/com.openssh.sshd.plist" } };
        PASS(service_set(SERVICE_INIT_LAUNCHD, r, &ssh, 0, Record, &nextbsd) == 0, "NextBSD: unloaded for good");
        Recorder gone = { .count = 0 };
        PASS(service_running(SERVICE_INIT_LAUNCHD, r, &ssh, Record, &gone) == 0 && gone.count == 0,
             "without its pid file it does not run");
        [files removeItemAtPath:root error:NULL];
    END_SET("FreeBSD, OpenBSD and NextBSD")

    START_SET("NetBSD")
        NSString *root = Root();
        const char *r = [root fileSystemRepresentation];
        Recorder none = { .count = 0 };
        PASS(service_set(SERVICE_INIT_NETBSDRC, r, &ssh, 1, Record, &none) == -1,
             "without its rc.d script it cannot start");
        Make(root, @"etc/rc.d/sshd", @"");
        Make(root, @"etc/rc.conf", @"hostname=gershwin\nsshd=NO\nsshd_flags=\"\"\n");
        NSString *conf = [root stringByAppendingPathComponent:@"etc/rc.conf"];
        Recorder start = { .count = 0 };
        PASS(service_set(SERVICE_INIT_NETBSDRC, r, &ssh, 1, Record, &start) == 0,
             "started, also when service says it already runs");
        PASS_EQUAL(Log(&start), @"service sshd start", "with service");
        PASS_EQUAL([NSString stringWithContentsOfFile:conf encoding:NSUTF8StringEncoding error:NULL],
                   @"hostname=gershwin\nsshd=YES\nsshd_flags=\"\"\n",
                   "its rc.conf setting replaced where it was, the others kept");
        Recorder stop = { .count = 0 };
        PASS(service_set(SERVICE_INIT_NETBSDRC, r, &ssh, 0, Record, &stop) == 0, "stopped");
        PASS_EQUAL(Log(&stop), @"service sshd stop", "with service");
        PASS_EQUAL([NSString stringWithContentsOfFile:conf encoding:NSUTF8StringEncoding error:NULL],
                   @"hostname=gershwin\nsshd=NO\nsshd_flags=\"\"\n", "and off at boot");
        [files removeItemAtPath:conf error:NULL];
        Recorder fresh = { .count = 0 };
        PASS(service_set(SERVICE_INIT_NETBSDRC, r, &ssh, 1, Record, &fresh) == 0
             && [[NSString stringWithContentsOfFile:conf encoding:NSUTF8StringEncoding error:NULL]
                    isEqualToString:@"sshd=YES\n"],
             "a missing rc.conf is made with the setting");
        Recorder status = { .succeed = { "service sshd onestatus" } };
        PASS(service_running(SERVICE_INIT_NETBSDRC, r, &ssh, Record, &status) == 1,
             "onestatus, which also sees a daemon started by hand");
        [files removeItemAtPath:root error:NULL];
    END_SET("NetBSD")

    START_SET("running a program")
        char out[64] = "";
        char *const echo[] = { "sh", "-c", "echo running; exit 3", NULL };
        PASS(service_exec(echo, out, sizeof(out), NULL) == 3, "its exit status");
        PASS(strcmp(out, "running\n") == 0, "and what it printed");
        char *const missing[] = { "t-servicecontrol-no-such-program", NULL };
        PASS(service_exec(missing, NULL, 0, NULL) == -1, "a program that is not there did not run");
    END_SET("running a program")

    [pool release];
    return 0;
}
