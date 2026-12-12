/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* MailAutoconfig: the servers of an address whose domain Mail does not know, found the way mail
 * clients commonly find them: the domain's own configuration file, the public database of mail
 * providers, the domain's service records (RFC 6186), and who receives its mail (MX). Only the
 * domain is ever sent, never the address. */
#import <Foundation/Foundation.h>

@class MailAccount;

@interface MailAutoconfig : NSObject
/* Asks the network; blocks for up to some seconds, so never on the main thread. The account with
 * the servers found, or nil when nothing was found; *source says where they came from. */
+ (MailAccount *) discoverAccountForEmail: (NSString *)email source: (NSString **)source;

/* the parts, without the network */
+ (MailAccount *) accountForEmail: (NSString *)email fromConfig: (NSData *)xml;
+ (MailAccount *) accountForEmail: (NSString *)email mailExchangers: (NSArray *)mx provider: (NSString **)provider;
+ (NSString *) baseDomainOfHost: (NSString *)host;
/* the domain of an address, in lower case; nil when there is none */
+ (NSString *) domainOfEmail: (NSString *)email;
/* the server Mail guesses for a domain it knows nothing about (imap.<domain>) */
+ (BOOL) isGuessedAccount: (MailAccount *)account;
@end
