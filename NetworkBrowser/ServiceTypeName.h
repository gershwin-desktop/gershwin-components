/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Names for DNS-SD service types as the type meta browse
 * ("_services._dns-sd._udp") reports them: the name is the first label
 * ("_kdeconnect"), the protocol label is carried in the service type
 * ("_udp." or "_tcp."). Foundation only so it can be unit tested. */
@interface ServiceTypeName : NSObject

/* "tcp" or "udp" for a label such as "_udp.", "_tcp" or "_udp.local.";
 * nil for anything else, because DNS-SD knows no other protocol. */
+ (NSString *)protocolForLabel:(NSString *)label;

/* "_ssh._tcp" from the name "_ssh" and the label "_tcp."; nil if the name
 * is empty or the protocol is neither TCP nor UDP. */
+ (NSString *)fullTypeForName:(NSString *)name protocolLabel:(NSString *)label;

/* "_ssh (TCP)": what the type list shows, so TCP and UDP variants of one
 * name can be told apart. nil when fullTypeForName:protocolLabel: is nil. */
+ (NSString *)titleForName:(NSString *)name protocolLabel:(NSString *)label;

/* NO for UDP services and nil: a web browser speaks TCP only, so the open
 * action makes no sense there. YES for every TCP type. */
+ (BOOL)typeCanOpenInBrowser:(NSString *)fullType;

/* YES for "_device-info._tcp", the record a host publishes its model in.
 * Hosts publish it under the name of the computer, and it is not listed by
 * type enumeration or browsing: it has to be asked for by name. */
+ (BOOL)isDeviceInfoType:(NSString *)fullType;

/* "Users Mac mini._device-info._tcp.local." for the instance "Users Mac mini":
 * the name of a host's model record, with dots and backslashes of the instance
 * escaped as DNS names need. nil for an empty name. */
+ (NSString *)deviceInfoRecordNameForInstance:(NSString *)instance;

/* "Remote Login" for "_ssh._tcp"; nil for a type without a plain name. */
+ (NSString *)friendlyNameForFullType:(NSString *)fullType;

/* What the type list shows: "Remote Login (_ssh, TCP)", or "_x (TCP)" when
 * the type has no plain name. nil like titleForName:protocolLabel:. */
+ (NSString *)displayTitleForName:(NSString *)name protocolLabel:(NSString *)label;

/* One identity for a service: name, type and domain, ignoring case and
 * trailing dots, so one service is never listed twice and two services of
 * one name in different types or domains are never taken for one. */
+ (NSString *)keyForName:(NSString *)name type:(NSString *)type domain:(NSString *)domain;

/* The filter field: YES for an empty filter, otherwise when every word of
 * the filter occurs in the text, ignoring case. */
+ (BOOL)text:(NSString *)text matchesFilter:(NSString *)filter;

@end
