/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "bsd-wlan.h"

#include <string.h>

int bw_dbm(int rssi, int max)
{
    int dbm = rssi;
    if (max > 0) {
        /* The Intel drivers count from -100 dBm and their largest value
           stands for -33 dBm, so one step is 1 dBm; others with a maximum
           of their own are scaled to the same range. */
        dbm = -100 + rssi * 67 / max;
    } else if (rssi > 0) {
        dbm = -100 + rssi;
    }
    if (dbm > -20) {
        dbm = -20;
    }
    return dbm < -100 ? -100 : dbm;
}

/* The key management suites of one element, from its version field on. */
struct suites {
    int psk, sae, enterprise;
};

static void read_suites(const uint8_t *p, size_t length, const uint8_t *oui, struct suites *found)
{
    size_t count, i;

    /* version, group cipher */
    if (length < 2 + 4 + 2) {
        return;
    }
    p += 6, length -= 6;
    /* pairwise ciphers */
    count = p[0] | (size_t)p[1] << 8;
    p += 2, length -= 2;
    if (count > length / 4 || length - count * 4 < 2) {
        return;
    }
    p += count * 4, length -= count * 4;
    count = p[0] | (size_t)p[1] << 8;
    p += 2, length -= 2;
    for (i = 0; i < count && length >= 4; i++, p += 4, length -= 4) {
        if (memcmp(p, oui, 3) != 0) {
            continue;
        }
        switch (p[3]) {
        case 2:             /* PSK */
        case 4:             /* PSK, fast transition */
        case 6:             /* PSK with SHA-256 */
            found->psk = 1;
            break;
        case 8:             /* SAE */
        case 9:             /* SAE, fast transition */
        case 24:            /* SAE with a longer hash */
        case 25:
            found->sae = 1;
            break;
        default:
            found->enterprise = 1;
            break;
        }
    }
}

enum bw_security bw_security_from_elements(int privacy, const uint8_t *elements, size_t length)
{
    static const uint8_t wpa_oui[] = { 0x00, 0x50, 0xf2 };
    static const uint8_t rsn_oui[] = { 0x00, 0x0f, 0xac };
    int has_wpa = 0, has_rsn = 0;
    struct suites wpa = { 0, 0, 0 }, rsn = { 0, 0, 0 };

    while (length >= 2 && (size_t)elements[1] + 2 <= length) {
        const uint8_t *body = elements + 2;
        size_t body_length = elements[1];
        if (elements[0] == 48) {
            has_rsn = 1;
            read_suites(body, body_length, rsn_oui, &rsn);
        } else if (elements[0] == 221 && body_length >= 4
                   && memcmp(body, wpa_oui, 3) == 0 && body[3] == 1) {
            has_wpa = 1;
            read_suites(body + 4, body_length - 4, wpa_oui, &wpa);
        }
        elements += body_length + 2;
        length -= body_length + 2;
    }
    if (has_rsn) {
        if (rsn.psk) {
            return BW_WPA2;
        }
        if (rsn.sae) {
            return BW_WPA3;
        }
        return rsn.enterprise ? BW_ENTERPRISE : BW_WPA2;
    }
    if (has_wpa) {
        return wpa.enterprise && !wpa.psk ? BW_ENTERPRISE : BW_WPA1;
    }
    return privacy ? BW_WEP : BW_OPEN;
}

#if defined(__OpenBSD__) || defined(__NetBSD__)

#include <sys/param.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <net/if.h>
#include <net/if_media.h>
#include <netinet/in.h>
#include <netinet/if_ether.h>
#include <net80211/ieee80211.h>
#include <net80211/ieee80211_ioctl.h>
#if defined(__OpenBSD__)
#include <net80211/ieee80211_crypto.h>
#endif
#include <errno.h>
#include <ifaddrs.h>
#include <stdlib.h>
#include <unistd.h>

static int get_media(int sock, const char *name, struct ifmediareq *media)
{
    memset(media, 0, sizeof(*media));
    strlcpy(media->ifm_name, name, sizeof(media->ifm_name));
    return ioctl(sock, SIOCGIFMEDIA, media) == 0 || errno == E2BIG;
}

static int is_wlan(int sock, const char *name)
{
    struct ifmediareq media;
    return get_media(sock, name, &media) && IFM_TYPE(media.ifm_current) == IFM_IEEE80211;
}

int bw_is_wlan(const char *name)
{
    int sock = socket(AF_INET, SOCK_DGRAM, 0);
    int answer;
    if (sock < 0) {
        return 0;
    }
    answer = is_wlan(sock, name);
    close(sock);
    return answer;
}

int bw_first_device(char *name, size_t size)
{
    struct if_nameindex *list = if_nameindex();
    struct if_nameindex *entry;
    int sock = socket(AF_INET, SOCK_DGRAM, 0);
    int found = 0;

    for (entry = list; list != NULL && sock >= 0 && entry->if_name != NULL; entry++) {
        if (is_wlan(sock, entry->if_name)) {
            strlcpy(name, entry->if_name, size);
            found = 1;
            break;
        }
    }
    if (list != NULL) {
        if_freenameindex(list);
    }
    if (sock >= 0) {
        close(sock);
    }
    return found;
}

int bw_get_status(const char *name, struct bw_status *status)
{
    struct ifreq ifr;
    struct ifmediareq media;
    struct ieee80211_nwid nwid;
    struct ieee80211_bssid bssid;
    int sock = socket(AF_INET, SOCK_DGRAM, 0);

    memset(status, 0, sizeof(*status));
    if (sock < 0) {
        return 0;
    }
    memset(&ifr, 0, sizeof(ifr));
    strlcpy(ifr.ifr_name, name, sizeof(ifr.ifr_name));
    if (ioctl(sock, SIOCGIFFLAGS, &ifr) != 0) {
        close(sock);
        return 0;
    }
    status->up = (ifr.ifr_flags & IFF_UP) != 0;
    /* OpenBSD counts a network as joined once its key was accepted, NetBSD
       from the association on. */
    if (status->up && get_media(sock, name, &media)
        && (media.ifm_status & IFM_AVALID) && (media.ifm_status & IFM_ACTIVE)) {
        memset(&nwid, 0, sizeof(nwid));
        ifr.ifr_data = (void *)&nwid;
        if (ioctl(sock, SIOCG80211NWID, &ifr) == 0 && nwid.i_len > 0
            && nwid.i_len <= BW_SSID_MAX) {
            status->joined = 1;
            status->ssid_len = nwid.i_len;
            memcpy(status->ssid, nwid.i_nwid, nwid.i_len);
        }
        memset(&bssid, 0, sizeof(bssid));
        strlcpy(bssid.i_name, name, sizeof(bssid.i_name));
        if (ioctl(sock, SIOCG80211BSSID, &bssid) == 0) {
            memcpy(status->bssid, bssid.i_bssid, sizeof(status->bssid));
        }
    }
    close(sock);
    return 1;
}

int bw_has_ipv4(const char *name)
{
    struct ifaddrs *list = NULL, *entry;
    int found = 0;

    if (getifaddrs(&list) != 0) {
        return 0;
    }
    for (entry = list; entry != NULL; entry = entry->ifa_next) {
        if (entry->ifa_addr != NULL && entry->ifa_addr->sa_family == AF_INET
            && strcmp(entry->ifa_name, name) == 0) {
            in_addr_t address =
                ntohl(((struct sockaddr_in *)(void *)entry->ifa_addr)->sin_addr.s_addr);
            /* 169.254.0.0/16 is what a computer gives itself. */
            if (address != 0 && (address >> 16) != 0xa9fe) {
                found = 1;
            }
        }
    }
    freeifaddrs(list);
    return found;
}

/* A hidden network has no name, or one of only NUL bytes. */
static int set_name(struct bw_network *network, const uint8_t *ssid, size_t length)
{
    size_t i;
    if (length == 0 || length > BW_SSID_MAX) {
        return 0;
    }
    for (i = 0; i < length && ssid[i] == 0; i++) {
    }
    if (i == length) {
        return 0;
    }
    memset(network, 0, sizeof(*network));
    memcpy(network->ssid, ssid, length);
    network->ssid_len = length;
    return 1;
}

#if defined(__OpenBSD__)

static enum bw_security node_security(const struct ieee80211_nodereq *node)
{
    const u_int psk = IEEE80211_WPA_AKM_PSK | IEEE80211_WPA_AKM_SHA256_PSK;
    if (!(node->nr_capinfo & IEEE80211_CAPINFO_PRIVACY)) {
        return BW_OPEN;
    }
    if (node->nr_rsnprotos == 0) {
        return BW_WEP;
    }
    if (node->nr_rsnakms & psk) {
        return node->nr_rsnprotos & IEEE80211_WPA_PROTO_WPA2 ? BW_WPA2 : BW_WPA1;
    }
    return node->nr_rsnakms & IEEE80211_WPA_AKM_SAE ? BW_WPA3 : BW_ENTERPRISE;
}

int bw_get_networks(const char *name, struct bw_network *networks, int max)
{
    const int room = 512;       /* what ifconfig allows for */
    struct ieee80211_nodereq *nodes = calloc(room, sizeof(*nodes));
    struct ieee80211_nodereq_all all;
    int sock = socket(AF_INET, SOCK_DGRAM, 0);
    int count = -1, i;

    memset(&all, 0, sizeof(all));
    all.na_node = nodes;
    all.na_size = room * sizeof(*nodes);
    strlcpy(all.na_ifname, name, sizeof(all.na_ifname));
    if (nodes != NULL && sock >= 0 && ioctl(sock, SIOCG80211ALLNODES, &all) == 0) {
        count = 0;
        for (i = 0; i < all.na_nodes && count < max; i++) {
            struct bw_network *network = &networks[count];
            if (!(nodes[i].nr_flags & IEEE80211_NODEREQ_AP)
                || !set_name(network, nodes[i].nr_nwid, nodes[i].nr_nwid_len)) {
                continue;
            }
            memcpy(network->bssid, nodes[i].nr_bssid, sizeof(network->bssid));
            network->channel = nodes[i].nr_channel;
            network->dbm = bw_dbm(nodes[i].nr_rssi, nodes[i].nr_max_rssi);
            network->security = node_security(&nodes[i]);
            count++;
        }
    }
    if (sock >= 0) {
        close(sock);
    }
    free(nodes);
    return count;
}

/* Reading the list as root starts a scan in the background. */
int bw_request_scan(const char *name)
{
    struct bw_network network;
    return bw_get_networks(name, &network, 1) >= 0;
}

#else /* NetBSD */

int bw_get_networks(const char *name, struct bw_network *networks, int max)
{
    const size_t size = 64 * 1024 - 1;      /* i_len has 16 bits */
    uint8_t *buffer = calloc(1, size);
    struct ieee80211req request;
    int sock = socket(AF_INET, SOCK_DGRAM, 0);
    int count = -1;

    memset(&request, 0, sizeof(request));
    strlcpy(request.i_name, name, sizeof(request.i_name));
    request.i_type = IEEE80211_IOC_SCAN_RESULTS;
    request.i_len = (u_int16_t)size;
    request.i_data = buffer;
    if (buffer != NULL && sock >= 0 && ioctl(sock, SIOCG80211, &request) == 0) {
        size_t left = (u_int16_t)request.i_len;
        const uint8_t *p = buffer;
        count = 0;
        while (left >= sizeof(struct ieee80211req_scan_result) && count < max) {
            struct ieee80211req_scan_result result;
            const uint8_t *data = p + sizeof(result);
            struct bw_network *network = &networks[count];

            memcpy(&result, p, sizeof(result));
            if (result.isr_len < sizeof(result) || result.isr_len > left
                || sizeof(result) + result.isr_ssid_len + result.isr_ie_len > result.isr_len) {
                break;
            }
            if (set_name(network, data, result.isr_ssid_len)) {
                memcpy(network->bssid, result.isr_bssid, sizeof(network->bssid));
                network->frequency = result.isr_freq;
                network->channel = result.isr_freq >= 5000 ? (result.isr_freq - 5000) / 5
                    : result.isr_freq == 2484 ? 14
                    : result.isr_freq >= 2412 ? (result.isr_freq - 2407) / 5 : 0;
                network->dbm = bw_dbm(result.isr_rssi, 0);
                network->security = bw_security_from_elements(
                    (result.isr_capinfo & IEEE80211_CAPINFO_PRIVACY) != 0,
                    data + result.isr_ssid_len, result.isr_ie_len);
                count++;
            }
            p += result.isr_len;
            left -= result.isr_len;
        }
    }
    if (sock >= 0) {
        close(sock);
    }
    free(buffer);
    return count;
}

int bw_request_scan(const char *name)
{
    struct ieee80211req request;
    int sock = socket(AF_INET, SOCK_DGRAM, 0);
    int done;

    if (sock < 0) {
        return 0;
    }
    memset(&request, 0, sizeof(request));
    strlcpy(request.i_name, name, sizeof(request.i_name));
    request.i_type = IEEE80211_IOC_SCAN_REQ;
    done = ioctl(sock, SIOCS80211, &request) == 0;
    close(sock);
    return done;
}

#endif

#else

int bw_is_wlan(const char *name)
{
    (void)name;
    return 0;
}

int bw_first_device(char *name, size_t size)
{
    (void)name;
    (void)size;
    return 0;
}

int bw_get_status(const char *name, struct bw_status *status)
{
    (void)name;
    memset(status, 0, sizeof(*status));
    return 0;
}

int bw_get_networks(const char *name, struct bw_network *networks, int max)
{
    (void)name;
    (void)networks;
    (void)max;
    return -1;
}

int bw_request_scan(const char *name)
{
    (void)name;
    return 0;
}

int bw_has_ipv4(const char *name)
{
    (void)name;
    return 0;
}

#endif
