/*
 * Copyright (c) 2026 Joseph Maloney
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * lw-displaywait: sleep until there is a display for X to open, the XNU
 * way (nextbsd/nextbsd#1112). NextBSD only.
 *
 * On NextBSD the GPU driver is a kext that kextd loads some time after
 * launchd has started LoginWindow (VideoCore6KMS on a Pi 500+ comes about
 * 10 s later), and Xorg must not start before the driver has registered
 * its DRM device. When it has, the kernel publishes an IOFramebuffer entry
 * named cardN in the IORegistry with org.nextbsd.DevNode = "/dev/dri/cardN"
 * (nextbsd/nextbsd#1066). The boot framebuffer (IOBootFramebuffer) and
 * the per-CRTC entries of drm.ko's bridge are IOFramebuffers too, but
 * have no DevNode, so they are skipped: there is no card for X to open.
 *
 * So, as NextBSD's WindowServer does (apps-windowserver fbwait.c), this
 * asks IOKit for a kIOFirstMatchNotification on IOFramebuffer. Arming it
 * hands over the entries that exist already, so a LoginWindow that launchd
 * restarted doesn't wait. The callback runs on a dispatch queue and wakes
 * the main thread through an EVFILT_USER event on a kqueue, which also
 * takes SIGTERM and SIGINT, so launchd stopping LoginWindow ends the wait.
 * No polling and no timeout.
 *
 * Only the display is waited for. Input devices that appear after X
 * starts reach it by hotplug: libinput gets them from NextBSD's IOKit
 * libudev (nextbsd-displayserver-support#2). A display that is connected
 * later is X's RandR hotplug.
 *
 * This is a separate C program, not part of LoginWindow, because NextBSD's
 * libIOKit brings the system's CoreFoundation and libdispatch, which must
 * not share a process with GNUstep's (the same reason as Workspace's
 * gw-diskarb).
 *
 * Prints the card's path, /dev/dri/cardN, on standard output and exits 0
 * once it exists. Exits 1 if SIGTERM or SIGINT came first, and 2 if the
 * IORegistry can't be watched (a kernel without /dev/ioregistry).
 */

#include <IOKit/IOKitLib.h>
#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>

#include <sys/types.h>
#include <sys/event.h>

#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define	FB_CLASS	"IOFramebuffer"
#define	FB_DEVNODE_KEY	"org.nextbsd.DevNode"
#define	FB_READY_EV	0xfb0a1u	/* EVFILT_USER ident */

static const char *progname = "lw-displaywait";

/* Written only on the notification queue; read there by fb_found(). */
static struct {
	int	kq;
	bool	found;
	char	devnode[64];	/* "/dev/dri/cardN" */
} fw = { .kq = -1 };

/* The entry's org.nextbsd.DevNode, "/dev/dri/cardN"; false if it has none. */
static bool
fb_devnode(io_service_t svc, char *out, size_t len)
{
	CFStringRef key;
	CFTypeRef v;
	bool ok = false;

	key = CFStringCreateWithCString(NULL, FB_DEVNODE_KEY,
	    kCFStringEncodingUTF8);
	if (key == NULL)
		return false;
	v = IORegistryEntryCreateCFProperty(svc, key, NULL, 0);
	CFRelease(key);
	if (v == NULL)
		return false;
	if (CFGetTypeID(v) == CFStringGetTypeID())
		ok = CFStringGetCString(v, out, (CFIndex)len,
		    kCFStringEncodingUTF8) && out[0] != '\0';
	CFRelease(v);
	return ok;
}

/* kIOFirstMatchNotification callback, on the notification queue. */
static void
fb_matched(void *refcon, io_iterator_t it)
{
	struct kevent kev;
	io_object_t svc;
	char devnode[sizeof(fw.devnode)];

	(void)refcon;
	while ((svc = IOIteratorNext(it)) != IO_OBJECT_NULL) {
		if (!fw.found && fb_devnode(svc, devnode, sizeof(devnode))) {
			strlcpy(fw.devnode, devnode, sizeof(fw.devnode));
			fw.found = true;
			EV_SET(&kev, FB_READY_EV, EVFILT_USER, 0, NOTE_TRIGGER,
			    0, NULL);
			(void)kevent(fw.kq, &kev, 1, NULL, 0, NULL);
		}
		IOObjectRelease(svc);
	}
}

struct fb_arm {
	io_iterator_t	it;
	bool		found;
};

/* On the queue: hand over the IOFramebuffers that exist, and arm. */
static void
fb_arm(void *ctx)
{
	struct fb_arm *a = ctx;

	fb_matched(NULL, a->it);
}

/* On the queue: has a card turned up? */
static void
fb_found(void *ctx)
{
	struct fb_arm *a = ctx;

	a->found = fw.found;
}

/* On the queue, after the last callback: drop the iterator. */
static void
fb_disarm(void *ctx)
{
	struct fb_arm *a = ctx;

	IOObjectRelease(a->it);
	a->it = IO_OBJECT_NULL;
}

int
main(void)
{
	struct fb_arm a = { IO_OBJECT_NULL, false };
	IONotificationPortRef port;
	dispatch_queue_t q;
	struct timespec t0, t1;
	struct kevent kev, kevs[3];
	kern_return_t kr;
	bool said = false;
	long ms;
	int fd, n, status = 0;

	fd = open("/dev/ioregistry", O_RDONLY | O_CLOEXEC);
	if (fd < 0) {
		fprintf(stderr, "%s: no /dev/ioregistry: can't wait for a "
		    "display: %s\n", progname, strerror(errno));
		return 2;
	}
	close(fd);

	/* The kqueue reports the signals; they mustn't also end us. */
	signal(SIGTERM, SIG_IGN);
	signal(SIGINT, SIG_IGN);
	fw.kq = kqueue();
	if (fw.kq < 0) {
		fprintf(stderr, "%s: kqueue: %s\n", progname, strerror(errno));
		return 2;
	}
	EV_SET(&kevs[0], FB_READY_EV, EVFILT_USER, EV_ADD | EV_CLEAR, 0, 0,
	    NULL);
	EV_SET(&kevs[1], SIGTERM, EVFILT_SIGNAL, EV_ADD, 0, 0, NULL);
	EV_SET(&kevs[2], SIGINT, EVFILT_SIGNAL, EV_ADD, 0, 0, NULL);
	if (kevent(fw.kq, kevs, 3, NULL, 0, NULL) < 0) {
		fprintf(stderr, "%s: kevent: %s\n", progname, strerror(errno));
		return 2;
	}

	q = dispatch_queue_create("io.github.gershwin-desktop.displaywait",
	    NULL);
	port = IONotificationPortCreate(kIOMainPortDefault);
	if (q == NULL || port == NULL) {
		fprintf(stderr, "%s: can't create an IOKit notification "
		    "port\n", progname);
		return 2;
	}
	IONotificationPortSetDispatchQueue(port, q);

	clock_gettime(CLOCK_MONOTONIC, &t0);
	/* Consumes the matching dictionary. The arming iterator is drained
	 * on q, like every later callback, so fw has a single writer. */
	kr = IOServiceAddMatchingNotification(port, kIOFirstMatchNotification,
	    IOServiceMatching(FB_CLASS), fb_matched, NULL, &a.it);
	if (kr != KERN_SUCCESS) {
		fprintf(stderr, "%s: IOFramebuffer matching notification "
		    "failed: 0x%x\n", progname, (unsigned)kr);
		return 2;
	}
	dispatch_sync_f(q, &a, fb_arm);

	for (;;) {
		dispatch_sync_f(q, &a, fb_found);
		if (a.found)
			break;
		if (!said) {
			fprintf(stderr, "%s: waiting for a display "
			    "(IOFramebuffer with a DRM device)\n", progname);
			said = true;
		}
		n = kevent(fw.kq, NULL, 0, &kev, 1, NULL);
		if (n < 0 && errno != EINTR) {
			fprintf(stderr, "%s: kevent: %s\n", progname,
			    strerror(errno));
			status = 2;
			break;
		}
		if (n > 0 && kev.filter == EVFILT_SIGNAL) {
			fprintf(stderr, "%s: signal %d while waiting for a "
			    "display\n", progname, (int)kev.ident);
			status = 1;
			break;
		}
	}

	dispatch_sync_f(q, &a, fb_disarm);
	IONotificationPortDestroy(port);
	dispatch_release(q);
	close(fw.kq);
	if (status != 0)
		return status;

	clock_gettime(CLOCK_MONOTONIC, &t1);
	ms = (t1.tv_sec - t0.tv_sec) * 1000 +
	    (t1.tv_nsec - t0.tv_nsec) / 1000000;
	fprintf(stderr, "%s: %s ready after %ld ms\n", progname,
	    fw.devnode, ms);
	printf("%s\n", fw.devnode);
	return 0;
}
