/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * MailContacts: what Mail takes from the desktop's address book. Addresses
 * completed while typing, the card of a sender, a sender added as a card,
 * and the addresses of the people and groups picked in Window > Address
 * Panel. No window here, so the tests run headless.
 */
#import <Foundation/Foundation.h>

@class ABAddressBook, ABPerson;

/* "Name <address>" for each address of the cards whose name starts with the
 * text, the bare address for those whose address does: what typing completes
 * to, the primary address of a card first; at most limit */
NSArray *MailContactCompletions(ABAddressBook *book, NSString *prefix, int limit);

/* the card with this address, whatever its case; nil if none */
ABPerson *MailContactForAddress(ABAddressBook *book, NSString *addr);

/* Message > Add Sender to Address Book: a card for the name and address,
 * unless one has the address already; that card, or nil when there is no
 * address. added says whether the card is new. Saves the address book. */
ABPerson *MailContactAdd(ABAddressBook *book, NSString *name, NSString *addr, BOOL *added);

/* "Name <address>" for people (their primary address) and groups (each
 * member at the address the group mails); people without an address are left
 * out, and nobody comes twice */
NSArray *MailContactAddresses(NSArray *people, NSArray *groups);
