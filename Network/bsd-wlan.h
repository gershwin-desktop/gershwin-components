/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The wireless card as the OpenBSD and NetBSD kernels show it, read with
 * their net80211 ioctls.  Plain C, shared by NativeBSDBackend and by
 * network-helper (which runs as root without GNUstep).
 *
 * Both kernels give any user the card's state and the networks it has heard;
 * only changes and asking for a new scan need root.  The ioctls are used
 * instead of the text ifconfig prints because NetBSD's ifconfig cuts network
 * names that are not plain ASCII down to a few bytes.
 *
 * On other systems the functions that ask the kernel find nothing. */

#ifndef BSD_WLAN_H
#define BSD_WLAN_H

#include <stddef.h>
#include <stdint.h>

#define BW_NAME_SIZE 32
#define BW_SSID_MAX 32

enum bw_security {
    BW_OPEN = 0,
    BW_WEP,
    BW_WPA1,
    BW_WPA2,        /* also networks that offer WPA2 and WPA3 */
    BW_WPA3,        /* WPA3 only */
    BW_ENTERPRISE   /* 802.1X only: a user name, no shared password */
};

struct bw_network {
    uint8_t ssid[BW_SSID_MAX + 1];  /* not text: any bytes, plus a NUL */
    size_t ssid_len;
    uint8_t bssid[6];
    int channel;                    /* 0 when not known */
    int frequency;                  /* MHz, 0 when not known */
    int dbm;
    enum bw_security security;
};

struct bw_status {
    int up;                         /* the interface is on */
    int joined;                     /* and has joined a network */
    uint8_t ssid[BW_SSID_MAX + 1];  /* of the joined network */
    size_t ssid_len;
    uint8_t bssid[6];
};

/* Whether the kernel says that an interface is a wireless card. */
int bw_is_wlan(const char *name);

/* The name of the first wireless card; 0 when there is none. */
int bw_first_device(char *name, size_t size);

/* 0 when the interface cannot be asked. */
int bw_get_status(const char *name, struct bw_status *status);

/* The networks the card has heard, at most max; their number, or -1 when
 * the card cannot say (it is off).  Networks that hide their name are left
 * out.  One entry per access point. */
int bw_get_networks(const char *name, struct bw_network *networks, int max);

/* Asks the card to look for networks now (root).  On NetBSD this ends the
 * connection in use, on OpenBSD it does not. */
int bw_request_scan(const char *name);

/* Whether the interface has an IPv4 address other than a link-local one. */
int bw_has_ipv4(const char *name);

/* Without the kernel, for the tests as well: */

/* A received signal strength in dBm.  max is the largest value the driver
 * reports (OpenBSD), 0 when rssi already is dBm or, for a positive rssi,
 * counts up from -100 dBm (NetBSD). */
int bw_dbm(int rssi, int max);

/* The security of a network from its privacy bit and its WPA and RSN
 * information elements (NetBSD). */
enum bw_security bw_security_from_elements(int privacy, const uint8_t *elements, size_t length);

#endif
