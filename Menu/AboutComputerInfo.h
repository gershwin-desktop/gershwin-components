/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* What About This Computer shows, read from the system: the model and its
 * maker, the processor, the memory, the operating system, the kernel and
 * the display server.  The functions taking text only read it, so the
 * tests give them files of other machines. */

/* /etc/os-release as key/value pairs, quotes taken off. */
NSDictionary *AboutParseOSRelease(NSString *content);

/* "Debian GNU/Linux 13" from os-release (NAME and VERSION_ID, else
 * PRETTY_NAME and VERSION); sysname when the file says nothing. */
NSString *AboutOSDescription(NSDictionary *osRelease, NSString *sysname);

/* The "model name" line of /proc/cpuinfo (x86), or nil. */
NSString *AboutCPUInfoModelName(NSString *cpuinfo);

/* The "Serial" line of /proc/cpuinfo (Raspberry Pi), or nil. */
NSString *AboutCPUInfoSerial(NSString *cpuinfo);

/* The serial number as the firmware gives it, placeholders such as
 * "To Be Filled By O.E.M." included, or nil when there is none. */
NSString *AboutUsableSerial(NSString *serial);

/* The command that prints the serial number when only root may read it
 * (cat of the firmware file on Linux, kenv on FreeBSD), to run through
 * sudo -A; nil when the user can read it already or nothing has one. */
NSArray *AboutSerialNumberRootCommand(void);

/* sudo, wherever the system keeps it, or nil. */
NSString *AboutSudoPath(void);

/* A system-on-chip name ("Broadcom BCM2712") from a device tree's
 * compatible list ("raspberrypi,5-model-b\0brcm,bcm2712"), or nil. */
NSString *AboutProcessorFromCompatible(NSString *compatible);

/* "X.Org 12101004" or "XLibre 250000" from the X server's vendor string
 * and release; other vendors are named as they call themselves. */
NSString *AboutDisplayServerName(NSString *vendor, int release);

/* The hypervisor's name ("KVM") from its CPUID signature
 * ("KVMKVMKVM"), or nil for one this does not know. */
NSString *AboutHypervisorName(NSString *signature);

/* "16384 MB", or nil for an unknown size. */
NSString *AboutMemoryDescription(unsigned long long bytes);

/* A disk size as people read it: "512 GB", "9.8 GB", "2.0 TB" (powers
 * of 1000, as disks are sold); nil for an unknown size. */
NSString *AboutDiskSizeDescription(unsigned long long bytes);

/* "41 GB available of 64 GB" in the user's language, or nil. */
NSString *AboutDiskDescription(unsigned long long total, unsigned long long available);

/* Everything above for the running machine, under the keys below. */
NSDictionary *AboutComputerCurrentInfo(void);

extern NSString *const AboutManufacturerKey;
extern NSString *const AboutModelKey;         /* model name, large */
extern NSString *const AboutModelNumberKey;   /* the Model row */
extern NSString *const AboutProcessorKey;
extern NSString *const AboutMemoryKey;
extern NSString *const AboutOSKey;
extern NSString *const AboutKernelKey;
extern NSString *const AboutStartupDiskKey;
extern NSString *const AboutSerialNumberKey;  /* absent when unknown */
extern NSString *const AboutDisplayServerKey;
