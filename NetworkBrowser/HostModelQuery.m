/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "HostModelQuery.h"
#import "ServiceTypeName.h"
#import "TXTRecordFormatter.h"
#import <dns_sd.h>
#import <sys/select.h>

typedef struct
{
  NSData *txt;
  BOOL finished;
} QueryState;

static void QueryAnswer(DNSServiceRef ref, DNSServiceFlags flags, uint32_t interfaceIndex,
                        DNSServiceErrorType error, const char *fullname, uint16_t rrtype,
                        uint16_t rrclass, uint16_t rdlen, const void *rdata, uint32_t ttl,
                        void *context)
{
  QueryState *state = context;

  if (error == kDNSServiceErr_NoError && (flags & kDNSServiceFlagsAdd) && rdlen > 0)
    {
      state->txt = [NSData dataWithBytes: rdata length: rdlen];
      state->finished = YES;
    }
}

@implementation HostModelQuery

+ (NSString *)modelOfHostNamed:(NSString *)name timeout:(NSTimeInterval)timeout
{
  QueryState state = { nil, NO };
  DNSServiceRef ref = NULL;
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];
  NSString *fullName = [ServiceTypeName deviceInfoRecordNameForInstance: name];

  if (fullName == nil)
    {
      return nil;
    }
  /* No flags: the Avahi compatibility layer refuses ForceMulticast, and a .local
     name goes to multicast DNS on its own */
  if (DNSServiceQueryRecord(&ref, 0, kDNSServiceInterfaceIndexAny,
                            [fullName UTF8String], kDNSServiceType_TXT, kDNSServiceClass_IN,
                            QueryAnswer, &state) != kDNSServiceErr_NoError)
    {
      return nil;
    }
  while (!state.finished && [deadline timeIntervalSinceNow] > 0)
    {
      int fd = DNSServiceRefSockFD(ref);
      fd_set readable;
      struct timeval wait = { 0, 200000 };

      FD_ZERO(&readable);
      FD_SET(fd, &readable);
      if (select(fd + 1, &readable, NULL, NULL, &wait) > 0
          && DNSServiceProcessResult(ref) != kDNSServiceErr_NoError)
        {
          break;
        }
    }
  DNSServiceRefDeallocate(ref);
  if (state.txt == nil)
    {
      return nil;
    }
  return [TXTRecordFormatter modelForTXTDictionary:
    [NSNetService dictionaryFromTXTRecordData: state.txt]];
}

@end
