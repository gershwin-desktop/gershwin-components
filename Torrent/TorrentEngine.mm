/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentEngine.h"

#include <cstring>
#include <libtransmission/quark.h>
#include <libtransmission/rpcimpl.h>
#include <libtransmission/transmission.h>
#include <libtransmission/variant.h>

#include <string_view>

/* Declared here rather than included from utils.h, whose "_" macro collides
 * with the GNUstep string macros. */
void tr_lib_init();

static NSString *const kEngineErrorDomain = @"io.github.gershwin-desktop.Torrent.Engine";

/* Some requests (adding by URL, testing the port) answer from the session
 * thread later; a session that never answers must not freeze the program. */
static const NSTimeInterval kResponseTimeout = 90;

/* libtransmission's own default is an address that serves no list, and it
 * saves it with the settings, so it counts as "nothing chosen yet". */
static char const* const kPlaceholderBlocklist = "http://www.example.com/blocklist";
static char const* const kDefaultBlocklist =
  "https://github.com/colindean/transmission-blocklist/releases/latest/download/blocklist.gz";

@implementation TorrentEngine
{
  tr_session *_session;
  NSString *_configDirectory;
}

- (instancetype)initWithConfigDirectory: (NSString *)configDirectory
                      downloadDirectory: (NSString *)downloadDirectory
{
  self = [super init];
  if (self == nil)
    {
      return nil;
    }

  /* Registers the converters that turn settings into variants; without this
   * the settings dictionary holds empty values and no preference can be read. */
  tr_lib_init();
  /* Saved settings win over these, which only a first start needs. */
  tr_variant appDefaults;
  tr_variantInitDict(&appDefaults, 1);
  tr_variantDictAddStr(&appDefaults, tr_quark_new("download_dir"),
                       std::string_view{ downloadDirectory.fileSystemRepresentation });
  tr_variant settings = tr_sessionLoadSettings(configDirectory.fileSystemRepresentation, &appDefaults);
  _session = tr_sessionInit(configDirectory.fileSystemRepresentation, true, settings);
  if (_session == nullptr)
    {
      return nil;
    }
  _configDirectory = [configDirectory copy];
  if (std::strcmp(tr_blocklistGetURL(_session), kPlaceholderBlocklist) == 0)
    {
      tr_blocklistSetURL(_session, kDefaultBlocklist);
      tr_blocklistSetEnabled(_session, true);
    }
  tr_ctor *ctor = tr_ctorNew(_session);
  tr_sessionLoadTorrents(_session, ctor);
  tr_ctorFree(ctor);
  return self;
}

- (NSString *)remoteName
{
  return nil;
}

- (NSDictionary *)responseToRequest: (NSDictionary *)request error: (NSError **)error
{
  if (_session == nullptr)
    {
      return nil;
    }
  NSData *json = [NSJSONSerialization dataWithJSONObject: request options: 0 error: error];
  if (json == nil)
    {
      return nil;
    }

  NSConditionLock *answered = [[NSConditionLock alloc] initWithCondition: 0];
  NSMutableData *answer = [NSMutableData data];

  tr_rpc_request_exec(_session,
                      std::string_view{ static_cast<char const *>(json.bytes), json.length },
                      [answered, answer](tr_session *, tr_variant &&response)
                      {
                        auto serde = tr_variant_serde::json();
                        serde.compact();
                        std::string const text = serde.to_string(response);
                        [answered lock];
                        [answer appendBytes: text.data() length: text.size()];
                        [answered unlockWithCondition: 1];
                      });

  if (![answered lockWhenCondition: 1 beforeDate: [NSDate dateWithTimeIntervalSinceNow: kResponseTimeout]])
    {
      if (error != NULL)
        {
          *error = [NSError errorWithDomain: kEngineErrorDomain
                                       code: 1
                                   userInfo: @{NSLocalizedDescriptionKey: @"The torrent session did not answer."}];
        }
      return nil;
    }
  [answered unlock];
  return [NSJSONSerialization JSONObjectWithData: answer options: 0 error: error];
}

- (NSDictionary *)localSettings
{
  if (_session == nullptr)
    {
      return @{};
    }
  return @{
    @"rpc-enabled": @(tr_sessionIsRPCEnabled(_session)),
    @"rpc-port": @(tr_sessionGetRPCPort(_session)),
    @"rpc-authentication-required": @(tr_sessionIsRPCPasswordEnabled(_session)),
    @"rpc-username": @(tr_sessionGetRPCUsername(_session)),
    /* libtransmission only keeps the salted hash. */
    @"rpc-password": @(tr_sessionGetRPCPassword(_session)),
    @"rpc-whitelist-enabled": @(tr_sessionGetRPCWhitelistEnabled(_session)),
    @"rpc-whitelist": @(tr_sessionGetRPCWhitelist(_session))
  };
}

- (void)setLocalSetting: (id)value forKey: (NSString *)key
{
  if (_session == nullptr)
    {
      return;
    }
  if ([key isEqualToString: @"rpc-enabled"])
    {
      tr_sessionSetRPCEnabled(_session, [value boolValue]);
    }
  else if ([key isEqualToString: @"rpc-port"])
    {
      tr_sessionSetRPCPort(_session, (uint16_t)[value integerValue]);
    }
  else if ([key isEqualToString: @"rpc-authentication-required"])
    {
      tr_sessionSetRPCPasswordEnabled(_session, [value boolValue]);
    }
  else if ([key isEqualToString: @"rpc-username"])
    {
      tr_sessionSetRPCUsername(_session, [value UTF8String]);
    }
  else if ([key isEqualToString: @"rpc-password"])
    {
      tr_sessionSetRPCPassword(_session, [value UTF8String]);
    }
  else if ([key isEqualToString: @"rpc-whitelist-enabled"])
    {
      tr_sessionSetRPCWhitelistEnabled(_session, [value boolValue]);
    }
  else if ([key isEqualToString: @"rpc-whitelist"])
    {
      tr_sessionSetRPCWhitelist(_session, [value UTF8String]);
    }
  else
    {
      [NSException raise: NSInvalidArgumentException format: @"Torrent: unknown setting %@", key];
    }
}

- (void)shutdown
{
  if (_session == nullptr)
    {
      return;
    }
  tr_variant client;
  tr_variantInitDict(&client, 0);
  tr_sessionSaveSettings(_session, _configDirectory.fileSystemRepresentation, client);
  tr_sessionClose(_session, 15);
  _session = nullptr;
}

@end
