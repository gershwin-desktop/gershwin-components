/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The part of libusb that iwmbtfw uses, on NetBSD's ugen(4); see
 * ../netbsd-intel-bluetooth.c. There is only ever one device: the one
 * that file took over. */

#ifndef GERSHWIN_LIBUSB_H
#define GERSHWIN_LIBUSB_H

#include <sys/types.h>
#include <stdint.h>

#define nitems(x) (sizeof(x) / sizeof((x)[0]))

typedef struct libusb_context libusb_context;
typedef struct libusb_device libusb_device;
typedef struct libusb_device_handle libusb_device_handle;

struct libusb_device_descriptor {
	uint16_t idVendor;
	uint16_t idProduct;
};

#define LIBUSB_REQUEST_TYPE_CLASS	0x20
#define LIBUSB_RECIPIENT_DEVICE		0x00
#define LIBUSB_ERROR_IO			(-1)
#define LIBUSB_ERROR_TIMEOUT		(-7)

int libusb_init(libusb_context **);
void libusb_exit(libusb_context *);
ssize_t libusb_get_device_list(libusb_context *, libusb_device ***);
void libusb_free_device_list(libusb_device **, int);
uint8_t libusb_get_bus_number(libusb_device *);
uint8_t libusb_get_device_address(libusb_device *);
int libusb_get_device_descriptor(libusb_device *, struct libusb_device_descriptor *);
libusb_device *libusb_ref_device(libusb_device *);
void libusb_unref_device(libusb_device *);
int libusb_open(libusb_device *, libusb_device_handle **);
void libusb_close(libusb_device_handle *);
int libusb_kernel_driver_active(libusb_device_handle *, int);
int libusb_reset_device(libusb_device_handle *);
int libusb_control_transfer(libusb_device_handle *, uint8_t, uint8_t,
    uint16_t, uint16_t, uint8_t *, uint16_t, unsigned);
int libusb_bulk_transfer(libusb_device_handle *, uint8_t, uint8_t *, int,
    int *, unsigned);
int libusb_interrupt_transfer(libusb_device_handle *, uint8_t, void *, int,
    int *, unsigned);
const char *libusb_strerror(int);

#endif
