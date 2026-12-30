/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* netbsd-intel-bluetooth: gives Intel's Bluetooth controllers the firmware
 * they start without, which NetBSD's ubt(4) does not do. Until they have it,
 * they answer none of the usual commands.
 *
 * The loading itself is FreeBSD's iwmbtfw(8), whose sources are unchanged in
 * iwmbtfw/. This file gives it the controller through ugen(4), with the
 * small part of libusb it uses.
 *
 * ubt(4) claims these controllers, and a driver keeps its device. ugen(4)
 * has a switch to take precedence, ugen_override, but no sysctl for it, so
 * this sets it in the kernel's memory for the moment it takes to attach the
 * one controller again, and clears it at once.
 *
 * Does nothing where there is no such controller. Run by netbsd-bluetooth
 * before it turns the controller on; when that fails, run it in a terminal
 * to see why. Built on NetBSD only. */

#include <sys/param.h>
#include <sys/drvctlio.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/ksyms.h>

#include <dev/usb/usb.h>

#include <err.h>
#include <errno.h>
#include <fcntl.h>
#include <prop/proplib.h>
#include <signal.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "iwmbtfw/libusb.h"

#define FIRMWARE_DIR	"/usr/share/firmware/intel"
#define LOCK_FILE	"/var/run/netbsd-intel-bluetooth.lock"
#define LOG_FILE	"/var/log/netbsd-intel-bluetooth.log"

#define VENDOR_INTEL	0x8087

/* iwmbtfw's main() */
int iwmbtfw_main(int, char *[]);

struct libusb_device {
	int bus;
	uint8_t address;
	struct libusb_device_descriptor id;
	char driver[USB_MAX_DEVNAMELEN];
};

struct libusb_device_handle {
	int control, interrupt, bulk;
};

static struct libusb_device controller;

/* ---- the kernel ---- */

/* Reads what drives the USB device at an address; false when none is there. */
static bool
usb_device_at(int bus, uint8_t address, struct usb_device_info *info)
{
	char path[32];
	bool there;
	int fd;

	snprintf(path, sizeof(path), "/dev/usb%d", bus);
	if ((fd = open(path, O_RDONLY)) == -1)
		return false;
	memset(info, 0, sizeof(*info));
	info->udi_addr = address;
	there = ioctl(fd, USB_DEVICEINFO, info) != -1;
	close(fd);
	return there;
}

/* Finds the first Intel controller that a driver of that name has. */
static bool
find_controller(const char *driver)
{
	struct usb_device_info info;

	for (int bus = 0; bus < 16; bus++)
		for (int address = 1; address < USB_MAX_DEVICES; address++) {
			if (!usb_device_at(bus, address, &info)
			    || info.udi_vendorNo != VENDOR_INTEL
			    || strncmp(info.udi_devnames[0], driver, strlen(driver)) != 0)
				continue;
			controller.bus = bus;
			controller.address = address;
			controller.id.idVendor = info.udi_vendorNo;
			controller.id.idProduct = info.udi_productNo;
			strlcpy(controller.driver, info.udi_devnames[0],
			    sizeof(controller.driver));
			return true;
		}
	return false;
}

/* Waits until a driver of that name has the controller. It keeps its
   product id, but may get another address when it starts its firmware. */
static bool
wait_for_driver(const char *driver, int milliseconds)
{
	uint16_t product = controller.id.idProduct;

	for (; milliseconds > 0; milliseconds -= 20) {
		if (find_controller(driver) && controller.id.idProduct == product)
			return true;
		usleep(20000);
	}
	return false;
}

/* Where ugen_override is in the kernel's memory. */
static off_t
override_address(void)
{
	struct ksyms_gvalue symbol = { .kv_name = "ugen_override" };
	int fd = open("/dev/ksyms", O_RDONLY);

	if (fd == -1)
		err(EXIT_FAILURE, "/dev/ksyms");
	if (ioctl(fd, KIOCGVALUE, &symbol) == -1)
		err(EXIT_FAILURE, "the kernel has no ugen_override");
	close(fd);
	return (off_t)symbol.kv_value;
}

/* Finds the hub a device is attached to. */
static bool
parent_of(int drvctl, const char *device, char *parent, size_t size)
{
	prop_dictionary_t command = prop_dictionary_create();
	prop_dictionary_t args = prop_dictionary_create();
	prop_dictionary_t result = NULL, data;
	const char *name = NULL;

	prop_dictionary_set_string(command, "drvctl-command", "get-properties");
	prop_dictionary_set_string(args, "device-name", device);
	prop_dictionary_set_and_rel(command, "drvctl-arguments", args);
	if (prop_dictionary_sendrecv_ioctl(command, drvctl, DRVCTLCOMMAND, &result) == 0
	    && result != NULL) {
		data = prop_dictionary_get(result, "drvctl-result-data");
		if (data != NULL
		    && prop_dictionary_get_string(data, "device-parent", &name))
			strlcpy(parent, name, size);
		prop_object_release(result);
	}
	prop_object_release(command);
	return name != NULL;
}

/* Takes the controller from its driver and lets the kernel attach it anew. */
static bool
attach_again(const char *driver)
{
	struct devdetachargs detach;
	struct devrescanargs rescan;
	int drvctl = open(DRVCTLDEV, O_RDWR);
	bool done = false;

	memset(&detach, 0, sizeof(detach));
	memset(&rescan, 0, sizeof(rescan));
	strlcpy(detach.devname, driver, sizeof(detach.devname));
	if (drvctl == -1)
		warn("%s", DRVCTLDEV);
	else if (!parent_of(drvctl, driver, rescan.busname, sizeof(rescan.busname)))
		warnx("%s: its hub is unknown", driver);
	else if (ioctl(drvctl, DRVDETACHDEV, &detach) == -1)
		warn("detach %s", driver);
	else if (ioctl(drvctl, DRVRESCANBUS, &rescan) == -1)
		warn("rescan %s", rescan.busname);
	else
		done = true;
	if (drvctl != -1)
		close(drvctl);
	return done;
}

/* Gives the controller to ugen(4). */
static bool
take_over(void)
{
	off_t address = override_address();
	int kmem = open("/dev/kmem", O_RDWR);
	int before, on = 1;
	bool done = false;

	if (kmem == -1)
		err(EXIT_FAILURE, "/dev/kmem");
	/* Do not write where something else than the switch is. */
	if (pread(kmem, &before, sizeof(before), address) != sizeof(before)
	    || before < -1 || before > 1)
		errx(EXIT_FAILURE, "ugen_override is not what it was");
	if (pwrite(kmem, &on, sizeof(on), address) != sizeof(on))
		err(EXIT_FAILURE, "cannot set ugen_override");
	done = attach_again(controller.driver) && wait_for_driver("ugen", 5000);
	if (pwrite(kmem, &before, sizeof(before), address) != sizeof(before))
		warn("cannot reset ugen_override");
	close(kmem);
	return done;
}

/* ---- the part of libusb that iwmbtfw uses ---- */

int
libusb_init(libusb_context **context)
{
	*context = NULL;
	return 0;
}

void
libusb_exit(libusb_context *context)
{
	(void)context;
}

ssize_t
libusb_get_device_list(libusb_context *context, libusb_device ***list)
{
	static libusb_device *devices[] = { &controller, NULL };

	(void)context;
	*list = devices;
	return 1;
}

void
libusb_free_device_list(libusb_device **list, int unref)
{
	(void)list;
	(void)unref;
}

uint8_t
libusb_get_bus_number(libusb_device *device)
{
	return (uint8_t)device->bus;
}

uint8_t
libusb_get_device_address(libusb_device *device)
{
	return device->address;
}

int
libusb_get_device_descriptor(libusb_device *device, struct libusb_device_descriptor *id)
{
	*id = device->id;
	return 0;
}

libusb_device *
libusb_ref_device(libusb_device *device)
{
	return device;
}

void
libusb_unref_device(libusb_device *device)
{
	(void)device;
}

static int
open_endpoint(int endpoint, int mode)
{
	char path[64];
	int fd;

	/* driver is "ugenN" */
	snprintf(path, sizeof(path), "/dev/%s.%02d", controller.driver, endpoint);
	if ((fd = open(path, mode)) == -1)
		warn("%s", path);
	return fd;
}

int
libusb_open(libusb_device *device, libusb_device_handle **handle)
{
	static struct libusb_device_handle opened;
	int on = 1;

	(void)device;
	opened.control = open_endpoint(0, O_RDWR);
	opened.interrupt = open_endpoint(1, O_RDONLY);
	opened.bulk = open_endpoint(2, O_RDWR);
	*handle = &opened;
	if (opened.control == -1 || opened.interrupt == -1 || opened.bulk == -1
	    || ioctl(opened.bulk, USB_SET_SHORT_XFER, &on) == -1) {
		libusb_close(&opened);
		*handle = NULL;
		return LIBUSB_ERROR_IO;
	}
	return 0;
}

void
libusb_close(libusb_device_handle *handle)
{
	if (handle->control != -1)
		close(handle->control);
	if (handle->interrupt != -1)
		close(handle->interrupt);
	if (handle->bulk != -1)
		close(handle->bulk);
}

int
libusb_kernel_driver_active(libusb_device_handle *handle, int interface)
{
	(void)handle;
	(void)interface;
	return 0;
}

/* iwmbtfw asks for this at the end, to have the driver back; main() does it. */
int
libusb_reset_device(libusb_device_handle *handle)
{
	(void)handle;
	return 0;
}

static int
failure(void)
{
	return errno == EWOULDBLOCK || errno == ETIMEDOUT
	    ? LIBUSB_ERROR_TIMEOUT : LIBUSB_ERROR_IO;
}

int
libusb_control_transfer(libusb_device_handle *handle, uint8_t type,
    uint8_t request, uint16_t value, uint16_t index, uint8_t *data,
    uint16_t length, unsigned timeout)
{
	struct usb_ctl_request transfer;

	(void)timeout;		/* ugen(4) has a fixed one of five seconds */
	memset(&transfer, 0, sizeof(transfer));
	transfer.ucr_request.bmRequestType = type;
	transfer.ucr_request.bRequest = request;
	USETW(transfer.ucr_request.wValue, value);
	USETW(transfer.ucr_request.wIndex, index);
	USETW(transfer.ucr_request.wLength, length);
	transfer.ucr_data = data;
	if (ioctl(handle->control, USB_DO_REQUEST, &transfer) == -1)
		return failure();
	return length;
}

int
libusb_bulk_transfer(libusb_device_handle *handle, uint8_t endpoint,
    uint8_t *data, int length, int *transferred, unsigned timeout)
{
	int limit = (int)timeout;
	ssize_t n;

	*transferred = 0;
	if (ioctl(handle->bulk, USB_SET_TIMEOUT, &limit) == -1)
		return failure();
	n = (endpoint & 0x80) != 0 ? read(handle->bulk, data, length)
	    : write(handle->bulk, data, length);
	if (n == -1)
		return failure();
	*transferred = (int)n;
	return 0;
}

static bool
read_exactly(int fd, uint8_t *data, size_t length)
{
	while (length > 0) {
		ssize_t n = read(fd, data, length);

		if (n <= 0)
			return false;
		data += n;
		length -= (size_t)n;
	}
	return true;
}

/* ugen(4) keeps what the interrupt endpoint sends as one stream, so this
   takes one event from it: a code, a length and that many bytes. */
int
libusb_interrupt_transfer(libusb_device_handle *handle, uint8_t endpoint,
    void *data, int size, int *transferred, unsigned timeout)
{
	uint8_t event[2 + 255];
	int limit = (int)timeout, length;

	(void)endpoint;
	*transferred = 0;
	errno = 0;
	if (ioctl(handle->interrupt, USB_SET_TIMEOUT, &limit) == -1
	    || !read_exactly(handle->interrupt, event, 2)
	    || !read_exactly(handle->interrupt, event + 2, event[1]))
		return failure();
	length = MIN(2 + event[1], size);
	memcpy(data, event, (size_t)length);
	*transferred = length;
	return 0;
}

const char *
libusb_strerror(int error)
{
	return error == LIBUSB_ERROR_TIMEOUT ? "timeout" : "input/output error";
}

/* ---- */

int
main(int argc, char *argv[])
{
	char name[32], program[] = "iwmbtfw", device[] = "-d", inform[] = "-I";
	char directory[] = "-f", *path = argc > 1 ? argv[1] : NULL;
	char fallback[] = FIRMWARE_DIR;
	char *args[] = { program, inform, directory, NULL, device, name, NULL };
	sigset_t all;
	int lock, status;

	if (geteuid() != 0)
		errx(EXIT_FAILURE, "must be run as root");
	lock = open(LOCK_FILE, O_RDWR | O_CREAT | O_CLOEXEC, 0600);
	if (lock == -1 || flock(lock, LOCK_EX) == -1)
		err(EXIT_FAILURE, "%s", LOCK_FILE);
	if (!find_controller("ubt"))
		return EXIT_SUCCESS;
	if (!isatty(STDERR_FILENO) && freopen(LOG_FILE, "w", stderr) != NULL)
		setlinebuf(stderr);

	/* An interruption must not leave the controller without ubt(4). */
	sigfillset(&all);
	sigprocmask(SIG_BLOCK, &all, NULL);

	status = EXIT_FAILURE;
	if (take_over()) {
		args[3] = path != NULL ? path : fallback;
		snprintf(name, sizeof(name), "ugen%d.%d", controller.bus,
		    controller.address);
		status = iwmbtfw_main((int)__arraycount(args) - 1, args);
		/* Usually it is still there; if it left the bus, ubt(4) gets
		   it when it comes back. */
		if (find_controller("ugen"))
			attach_again(controller.driver);
	} else {
		warnx("cannot take the controller from %s", controller.driver);
	}
	if (!wait_for_driver("ubt", 5000)) {
		warnx("the controller did not come back");
		status = EXIT_FAILURE;
	}
	return status;
}
