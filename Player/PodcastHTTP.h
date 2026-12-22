/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PodcastHTTP_h
#define PodcastHTTP_h

#import <Foundation/Foundation.h>

/// Asks for what the request names and waits for the answer; call it off
/// the main thread. Redirects are followed, also those to a relative
/// address, and "304 Not Modified" comes back as an answer with an empty
/// body, not as an error. RESPONSE is the last answer, whose URL is
/// where the data came from after redirects. Addresses other than http
/// and https (file:) are read directly.
NSData *PodcastHTTPGet(NSURLRequest *request, NSURLResponse **response, NSError **error);

/// The request a connection's delegate is handed for a redirect, with
/// a relative address resolved against the one that answered: the base
/// library passes on a Location such as "/feed.xml" bare, and the
/// connection then never ends. REQUEST itself when it needs nothing.
NSURLRequest *PodcastRedirectRequest(NSURLRequest *request, NSURLResponse *redirectResponse);

/// Errors of the podcast classes themselves, whose descriptions are
/// written for people.
extern NSString *const PodcastErrorDomain;

/// What went wrong with a connection, said for a person: never an error
/// domain or code.
NSString *PodcastNetworkErrorText(NSError *error);

#endif /* PodcastHTTP_h */
