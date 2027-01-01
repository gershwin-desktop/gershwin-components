/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentRpcSession.h"
#import "TorrentItem.h"

static NSString *const kRpcErrorDomain = @"io.github.gershwin-desktop.Torrent.Rpc";

/* Settings whose names the protocol spells differently. */
static NSString *WireKey(NSString *key)
{
  if ([key isEqualToString: @"ratio-limit"])
    {
      return @"seedRatioLimit";
    }
  if ([key isEqualToString: @"ratio-limit-enabled"])
    {
      return @"seedRatioLimited";
    }
  return key;
}

static unsigned long long Unsigned(id value)
{
  long long number = [value longLongValue];
  return number > 0 ? (unsigned long long)number : 0;
}

static NSString *Text(id value)
{
  return [value isKindOfClass: [NSString class]] ? value : @"";
}

static NSString *const kBlocklistDateKey = @"blocklist-update-date";
/* Lists of this kind are rebuilt about weekly. */
static const NSTimeInterval kBlocklistAge = 7 * 24 * 60 * 60;

@implementation TorrentRpcSession
{
  id<TorrentTransport> _transport;
  NSDictionary *_settings; /* cached session-get reply */
  NSError *_lastError;
}

+ (NSDictionary *)clientDefaults
{
  return @{
    @"show-options-window": @YES,
    @"show-notification-area-icon": @NO,
    @"start-minimized": @NO,
    @"torrent-added-notification-enabled": @YES,
    @"torrent-complete-notification-enabled": @YES,
    @"torrent-complete-sound-enabled": @YES,
    @"read-clipboard": @NO,
    @"watch-dir-enabled": @NO,
    @"blocklist-updates-enabled": @YES
  };
}

- (instancetype)initWithTransport: (id<TorrentTransport>)transport
{
  self = [super init];
  if (self != nil)
    {
      _transport = transport;
      NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
      [defaults registerDefaults: [TorrentRpcSession clientDefaults]];
    }
  return self;
}

- (NSString *)remoteName
{
  return [_transport remoteName];
}

- (NSError *)lastError
{
  @synchronized (self)
    {
      return _lastError;
    }
}

- (void)setLastError: (NSError *)error
{
  @synchronized (self)
    {
      _lastError = error;
    }
}

/* The "arguments" of a successful reply, or nil with the error set. */
- (NSDictionary *)call: (NSString *)method arguments: (NSDictionary *)arguments error: (NSError **)error
{
  NSMutableDictionary *request = [NSMutableDictionary dictionaryWithObject: method forKey: @"method"];
  if (arguments != nil)
    {
      request[@"arguments"] = arguments;
    }
  NSError *failure = nil;
  NSDictionary *reply = [_transport responseToRequest: request error: &failure];

  if (reply != nil && ![Text(reply[@"result"]) isEqualToString: @"success"])
    {
      failure = [NSError errorWithDomain: kRpcErrorDomain
                                    code: 1
                                userInfo: @{NSLocalizedDescriptionKey: Text(reply[@"result"])}];
      reply = nil;
    }
  [self setLastError: failure];
  if (reply == nil)
    {
      if (error != NULL)
        {
          *error = failure;
        }
      return nil;
    }
  return reply[@"arguments"] ?: @{};
}

- (NSDictionary *)call: (NSString *)method arguments: (NSDictionary *)arguments
{
  return [self call: method arguments: arguments error: NULL];
}

- (void)call: (NSString *)method forTorrents: (NSArray<NSNumber *> *)ids more: (NSDictionary *)more
{
  /* No "ids" at all means every torrent to the protocol. */
  if (ids.count == 0)
    {
      return;
    }
  NSMutableDictionary *arguments = [NSMutableDictionary dictionaryWithDictionary: more ?: @{}];
  arguments[@"ids"] = ids;
  [self call: method arguments: arguments];
}

- (NSArray<NSDictionary *> *)torrents: (NSArray<NSNumber *> *)ids fields: (NSArray<NSString *> *)fields
{
  NSMutableDictionary *arguments = [NSMutableDictionary dictionaryWithObject: fields forKey: @"fields"];
  if (ids != nil)
    {
      arguments[@"ids"] = ids;
    }
  return [self call: @"torrent-get" arguments: arguments][@"torrents"] ?: @[];
}

#pragma mark - Torrents

static NSArray<NSString *> *ListFields(void)
{
  return @[
    @"id", @"name", @"hashString", @"downloadDir", @"error", @"errorString", @"trackerStats",
    @"status", @"isFinished", @"isStalled", @"metadataPercentComplete", @"totalSize",
    @"sizeWhenDone", @"leftUntilDone", @"haveValid", @"haveUnchecked", @"uploadedEver",
    @"percentDone", @"percentComplete", @"recheckProgress", @"uploadRatio", @"seedRatioMode",
    @"seedRatioLimit", @"rateDownload", @"rateUpload", @"peersConnected", @"peersSendingToUs",
    @"peersGettingFromUs", @"webseedsSendingToUs", @"eta", @"queuePosition", @"addedDate",
    @"manualAnnounceTime", @"file-count"
  ];
}

/* A tracker's short name; daemons before 4.0 do not send one. */
static NSString *TrackerName(NSDictionary *tracker)
{
  NSString *name = Text(tracker[@"sitename"]);
  if (name.length > 0)
    {
      return name;
    }
  return [NSURL URLWithString: Text(tracker[@"announce"])].host ?: @"";
}

- (TorrentItem *)itemFromFields: (NSDictionary *)fields globalRatioLimit: (double)globalLimit
{
  TorrentItem *item = [[TorrentItem alloc] init];
  item.torrentID = [fields[@"id"] integerValue];
  item.name = Text(fields[@"name"]);
  item.hashString = Text(fields[@"hashString"]);
  item.downloadDirectory = Text(fields[@"downloadDir"]);
  item.errorText = [fields[@"error"] integerValue] != 0 ? Text(fields[@"errorString"]) : @"";

  NSMutableArray<NSString *> *trackers = [NSMutableArray array];
  for (NSDictionary *tracker in fields[@"trackerStats"])
    {
      NSString *name = TrackerName(tracker);
      if (name.length > 0 && ![trackers containsObject: name])
        {
          [trackers addObject: name];
        }
    }
  item.trackerNames = trackers;

  item.activity = (TorrentActivity)[fields[@"status"] integerValue];
  item.finished = [fields[@"isFinished"] boolValue];
  item.stalled = [fields[@"isStalled"] boolValue];
  item.metadataPercentDone = [fields[@"metadataPercentComplete"] doubleValue];
  item.hasMetadata = item.metadataPercentDone >= 1.0;
  item.isFolder = [fields[@"file-count"] integerValue] > 1;
  item.canAnnounceNow = ([item isDownloading] || [item isSeeding])
    && [fields[@"manualAnnounceTime"] doubleValue] <= [[NSDate date] timeIntervalSince1970];

  item.totalSize = Unsigned(fields[@"totalSize"]);
  item.sizeWhenDone = Unsigned(fields[@"sizeWhenDone"]);
  item.leftUntilDone = Unsigned(fields[@"leftUntilDone"]);
  item.haveValid = Unsigned(fields[@"haveValid"]);
  item.haveUnchecked = Unsigned(fields[@"haveUnchecked"]);
  item.uploadedEver = Unsigned(fields[@"uploadedEver"]);

  item.percentDone = [fields[@"percentDone"] doubleValue];
  item.percentComplete = [fields[@"percentComplete"] doubleValue];
  item.recheckProgress = [fields[@"recheckProgress"] doubleValue];
  item.ratio = [fields[@"uploadRatio"] doubleValue];

  switch ((TorrentLimitMode)[fields[@"seedRatioMode"] integerValue])
    {
    case TorrentLimitSingle:
      item.seedRatioLimit = [fields[@"seedRatioLimit"] doubleValue];
      break;
    case TorrentLimitUnlimited:
      item.seedRatioLimit = -1;
      break;
    case TorrentLimitGlobal:
      item.seedRatioLimit = globalLimit;
      break;
    }

  /* The protocol counts bytes per second. */
  item.downloadRate = [fields[@"rateDownload"] doubleValue] / 1000.0;
  item.uploadRate = [fields[@"rateUpload"] doubleValue] / 1000.0;
  item.peersConnected = [fields[@"peersConnected"] integerValue];
  item.peersSendingToUs = [fields[@"peersSendingToUs"] integerValue];
  item.peersGettingFromUs = [fields[@"peersGettingFromUs"] integerValue];
  item.webseedsSendingToUs = [fields[@"webseedsSendingToUs"] integerValue];
  item.eta = [fields[@"eta"] doubleValue];
  item.queuePosition = [fields[@"queuePosition"] integerValue];
  item.addedDate = [fields[@"addedDate"] doubleValue];
  return item;
}

- (NSArray<TorrentItem *> *)snapshot
{
  double globalLimit = [self boolSettingForKey: @"ratio-limit-enabled"]
    ? [self doubleSettingForKey: @"ratio-limit"] : -1;
  NSMutableArray<TorrentItem *> *items = [NSMutableArray array];

  for (NSDictionary *fields in [self torrents: nil fields: ListFields()])
    {
      [items addObject: [self itemFromFields: fields globalRatioLimit: globalLimit]];
    }
  return items;
}

static TorrentTracker *TrackerFromFields(NSDictionary *fields)
{
  TorrentTracker *tracker = [[TorrentTracker alloc] init];
  tracker.announce = Text(fields[@"announce"]);
  tracker.host = Text(fields[@"host"]);
  tracker.tier = [fields[@"tier"] integerValue];
  tracker.backup = [fields[@"isBackup"] boolValue];
  tracker.hasAnnounced = [fields[@"hasAnnounced"] boolValue];
  tracker.announceQueued = [fields[@"announceState"] integerValue] == 2;
  tracker.announcing = [fields[@"announceState"] integerValue] == 3;
  tracker.announceSucceeded = [fields[@"lastAnnounceSucceeded"] boolValue];
  tracker.announceTimedOut = [fields[@"lastAnnounceTimedOut"] boolValue];
  tracker.announceResult = Text(fields[@"lastAnnounceResult"]);
  tracker.peerCount = [fields[@"lastAnnouncePeerCount"] integerValue];
  tracker.lastAnnounceTime = [fields[@"lastAnnounceTime"] doubleValue];
  tracker.nextAnnounceTime = [fields[@"nextAnnounceTime"] doubleValue];
  tracker.hasScraped = [fields[@"hasScraped"] boolValue];
  tracker.scrapeSucceeded = [fields[@"lastScrapeSucceeded"] boolValue];
  tracker.scrapeResult = Text(fields[@"lastScrapeResult"]);
  tracker.lastScrapeTime = [fields[@"lastScrapeTime"] doubleValue];
  tracker.seederCount = [fields[@"seederCount"] integerValue];
  tracker.leecherCount = [fields[@"leecherCount"] integerValue];
  tracker.downloadCount = [fields[@"downloadCount"] integerValue];
  return tracker;
}

- (TorrentDetails *)detailsOfTorrent: (NSInteger)torrentID
{
  NSArray *extra = @[
    @"comment", @"creator", @"source", @"magnetLink", @"isPrivate", @"dateCreated", @"pieceSize",
    @"pieceCount", @"desiredAvailable", @"downloadedEver", @"corruptEver", @"startDate",
    @"activityDate", @"honorsSessionLimits", @"downloadLimited", @"downloadLimit", @"uploadLimited",
    @"uploadLimit", @"bandwidthPriority", @"seedRatioLimit", @"seedRatioMode", @"seedIdleMode",
    @"seedIdleLimit", @"peer-limit", @"labels", @"trackerList", @"files", @"fileStats", @"peers"
  ];
  NSDictionary *fields = [self torrents: @[@(torrentID)]
                                 fields: [ListFields() arrayByAddingObjectsFromArray: extra]].firstObject;
  if (fields == nil)
    {
      return nil;
    }

  TorrentDetails *details = [[TorrentDetails alloc] init];
  double globalLimit = [self boolSettingForKey: @"ratio-limit-enabled"]
    ? [self doubleSettingForKey: @"ratio-limit"] : -1;
  details.item = [self itemFromFields: fields globalRatioLimit: globalLimit];
  details.comment = Text(fields[@"comment"]);
  details.creator = Text(fields[@"creator"]);
  details.source = Text(fields[@"source"]);
  details.magnetLink = Text(fields[@"magnetLink"]);
  details.isPrivate = [fields[@"isPrivate"] boolValue];
  details.dateCreated = [fields[@"dateCreated"] doubleValue];
  details.pieceSize = Unsigned(fields[@"pieceSize"]);
  details.pieceCount = Unsigned(fields[@"pieceCount"]);
  details.desiredAvailable = Unsigned(fields[@"desiredAvailable"]);
  details.downloadedEver = Unsigned(fields[@"downloadedEver"]);
  details.corruptEver = Unsigned(fields[@"corruptEver"]);
  details.startDate = [fields[@"startDate"] doubleValue];
  details.activityDate = [fields[@"activityDate"] doubleValue];

  details.honorsSessionLimits = [fields[@"honorsSessionLimits"] boolValue];
  details.downloadLimited = [fields[@"downloadLimited"] boolValue];
  details.downloadLimit = [fields[@"downloadLimit"] integerValue];
  details.uploadLimited = [fields[@"uploadLimited"] boolValue];
  details.uploadLimit = [fields[@"uploadLimit"] integerValue];
  details.bandwidthPriority = (TorrentPriority)[fields[@"bandwidthPriority"] integerValue];
  details.ratioMode = (TorrentLimitMode)[fields[@"seedRatioMode"] integerValue];
  details.ratioLimit = [fields[@"seedRatioLimit"] doubleValue];
  details.idleMode = (TorrentLimitMode)[fields[@"seedIdleMode"] integerValue];
  details.idleLimit = [fields[@"seedIdleLimit"] integerValue];
  details.peerLimit = [fields[@"peer-limit"] integerValue];
  details.labels = fields[@"labels"] ?: @[];
  details.trackerList = Text(fields[@"trackerList"]);

  NSMutableArray<TorrentFile *> *files = [NSMutableArray array];
  NSArray *stats = fields[@"fileStats"];
  NSUInteger index = 0;
  for (NSDictionary *entry in fields[@"files"])
    {
      TorrentFile *file = [[TorrentFile alloc] init];
      file.index = (NSInteger)index;
      file.name = Text(entry[@"name"]);
      file.length = Unsigned(entry[@"length"]);
      file.have = Unsigned(entry[@"bytesCompleted"]);
      NSDictionary *state = index < stats.count ? stats[index] : nil;
      file.wanted = state == nil || [state[@"wanted"] boolValue];
      file.priority = (TorrentPriority)[state[@"priority"] integerValue];
      [files addObject: file];
      index++;
    }
  details.files = files;

  NSMutableArray<TorrentPeer *> *peers = [NSMutableArray array];
  for (NSDictionary *entry in fields[@"peers"])
    {
      TorrentPeer *peer = [[TorrentPeer alloc] init];
      peer.address = Text(entry[@"address"]);
      peer.client = Text(entry[@"clientName"]);
      peer.flags = Text(entry[@"flagStr"]);
      peer.encrypted = [entry[@"isEncrypted"] boolValue];
      peer.progress = [entry[@"progress"] doubleValue];
      peer.downloadRate = [entry[@"rateToClient"] doubleValue] / 1000.0;
      peer.uploadRate = [entry[@"rateToPeer"] doubleValue] / 1000.0;
      [peers addObject: peer];
    }
  details.peers = peers;

  NSMutableArray<TorrentTracker *> *trackers = [NSMutableArray array];
  for (NSDictionary *entry in fields[@"trackerStats"])
    {
      [trackers addObject: TrackerFromFields(entry)];
    }
  details.trackers = trackers;
  return details;
}

#pragma mark - Actions

- (void)startTorrents: (NSArray<NSNumber *> *)ids
{
  [self call: @"torrent-start" forTorrents: ids more: nil];
}

- (void)startTorrentsNow: (NSArray<NSNumber *> *)ids
{
  [self call: @"torrent-start-now" forTorrents: ids more: nil];
}

- (void)stopTorrents: (NSArray<NSNumber *> *)ids
{
  [self call: @"torrent-stop" forTorrents: ids more: nil];
}

- (void)verifyTorrents: (NSArray<NSNumber *> *)ids
{
  [self call: @"torrent-verify" forTorrents: ids more: nil];
}

- (void)reannounceTorrents: (NSArray<NSNumber *> *)ids
{
  [self call: @"torrent-reannounce" forTorrents: ids more: nil];
}

- (void)removeTorrents: (NSArray<NSNumber *> *)ids deleteData: (BOOL)deleteData
{
  [self call: @"torrent-remove" forTorrents: ids more: @{@"delete-local-data": @(deleteData)}];
}

- (void)moveTorrents: (NSArray<NSNumber *> *)ids inQueue: (TorrentQueueMove)move
{
  NSString *method = nil;
  switch (move)
    {
    case TorrentQueueMoveTop:
      method = @"queue-move-top";
      break;
    case TorrentQueueMoveUp:
      method = @"queue-move-up";
      break;
    case TorrentQueueMoveDown:
      method = @"queue-move-down";
      break;
    case TorrentQueueMoveBottom:
      method = @"queue-move-bottom";
      break;
    }
  [self call: method forTorrents: ids more: nil];
}

- (void)setLocation: (NSString *)directory ofTorrents: (NSArray<NSNumber *> *)ids moveData: (BOOL)move
{
  [self call: @"torrent-set-location" forTorrents: ids more: @{@"location": directory, @"move": @(move)}];
}

static NSArray<NSNumber *> *Indexes(NSIndexSet *set)
{
  NSMutableArray<NSNumber *> *numbers = [NSMutableArray array];
  [set enumerateIndexesUsingBlock: ^(NSUInteger index, BOOL *stop) {
    (void)stop;
    [numbers addObject: @(index)];
  }];
  return numbers;
}

- (BOOL)addTorrent: (TorrentAddRequest *)request error: (NSError **)error
{
  NSMutableDictionary *arguments = [NSMutableDictionary dictionary];

  if (request.link != nil)
    {
      arguments[@"filename"] = request.link;
    }
  else
    {
      NSData *data = request.metainfo;
      if (data == nil)
        {
          data = [NSData dataWithContentsOfFile: request.path options: 0 error: error];
          if (data == nil)
            {
              return NO;
            }
        }
      arguments[@"metainfo"] = [data base64EncodedStringWithOptions: 0];
    }
  if (request.downloadDirectory.length > 0)
    {
      arguments[@"download-dir"] = request.downloadDirectory;
    }
  arguments[@"paused"] = @(request.paused);
  arguments[@"bandwidthPriority"] = @(request.priority);
  if (request.unwantedFiles.count > 0)
    {
      arguments[@"files-unwanted"] = Indexes(request.unwantedFiles);
    }
  if (request.highPriorityFiles.count > 0)
    {
      arguments[@"priority-high"] = Indexes(request.highPriorityFiles);
    }
  if (request.lowPriorityFiles.count > 0)
    {
      arguments[@"priority-low"] = Indexes(request.lowPriorityFiles);
    }

  NSDictionary *reply = [self call: @"torrent-add" arguments: arguments error: error];
  if (reply == nil)
    {
      return NO;
    }
  if (reply[@"torrent-duplicate"] != nil)
    {
      if (error != NULL)
        {
          *error = [NSError errorWithDomain: kRpcErrorDomain
                                       code: 2
                                   userInfo: @{NSLocalizedDescriptionKey: @"This torrent is already in the list."}];
        }
      return NO;
    }
  return YES;
}

- (long long)freeSpaceInDirectory: (NSString *)directory
{
  NSDictionary *reply = [self call: @"free-space" arguments: @{@"path": directory}];
  return reply[@"size-bytes"] != nil ? [reply[@"size-bytes"] longLongValue] : -1;
}

- (void)setTorrentOption: (NSString *)key value: (id)value forTorrents: (NSArray<NSNumber *> *)ids
{
  [self call: @"torrent-set" forTorrents: ids more: @{key: value}];
}

- (void)setFiles: (NSIndexSet *)files wanted: (BOOL)wanted ofTorrent: (NSInteger)torrentID
{
  [self setTorrentOption: wanted ? @"files-wanted" : @"files-unwanted"
                   value: Indexes(files)
             forTorrents: @[@(torrentID)]];
}

- (void)setFiles: (NSIndexSet *)files priority: (TorrentPriority)priority ofTorrent: (NSInteger)torrentID
{
  NSString *key = priority == TorrentPriorityHigh ? @"priority-high"
    : (priority == TorrentPriorityLow ? @"priority-low" : @"priority-normal");
  [self setTorrentOption: key value: Indexes(files) forTorrents: @[@(torrentID)]];
}

- (void)renamePath: (NSString *)path ofTorrent: (NSInteger)torrentID to: (NSString *)name
{
  [self call: @"torrent-rename-path"
   arguments: @{@"ids": @[@(torrentID)], @"path": path, @"name": name}];
}

#pragma mark - Settings

static BOOL IsClientKey(NSString *key)
{
  return [key isEqualToString: @"watch-dir"] || [TorrentRpcSession clientDefaults][key] != nil;
}

- (NSDictionary *)sessionSettings
{
  @synchronized (self)
    {
      if (_settings == nil)
        {
          NSMutableDictionary *settings = [NSMutableDictionary dictionary];
          NSDictionary *reply = [self call: @"session-get" arguments: nil];
          if (reply == nil)
            {
              return nil;
            }
          [settings addEntriesFromDictionary: reply];
          if ([_transport respondsToSelector: @selector(localSettings)])
            {
              [settings addEntriesFromDictionary: [_transport localSettings]];
            }
          _settings = settings;
        }
      return _settings;
    }
}

- (id)settingForKey: (NSString *)key
{
  if (IsClientKey(key))
    {
      return [[NSUserDefaults standardUserDefaults] objectForKey: key];
    }
  return [self sessionSettings][WireKey(key)];
}

- (void)setSetting: (id)value forKey: (NSString *)key
{
  if (IsClientKey(key))
    {
      [[NSUserDefaults standardUserDefaults] setObject: value forKey: key];
      return;
    }
  if ([key hasPrefix: @"rpc-"])
    {
      if ([_transport respondsToSelector: @selector(setLocalSetting:forKey:)])
        {
          [_transport setLocalSetting: value forKey: key];
        }
    }
  else
    {
      [self call: @"session-set" arguments: @{WireKey(key): value}];
    }
  @synchronized (self)
    {
      _settings = nil;
    }
}

- (BOOL)boolSettingForKey: (NSString *)key
{
  return [[self settingForKey: key] boolValue];
}

- (NSInteger)integerSettingForKey: (NSString *)key
{
  return [[self settingForKey: key] integerValue];
}

- (double)doubleSettingForKey: (NSString *)key
{
  return [[self settingForKey: key] doubleValue];
}

- (NSString *)stringSettingForKey: (NSString *)key
{
  if ([key isEqualToString: @"watch-dir"])
    {
      return [[NSUserDefaults standardUserDefaults] stringForKey: key]
        ?: [self stringSettingForKey: @"download-dir"];
    }
  return Text([self settingForKey: key]);
}

- (void)setBoolSetting: (BOOL)value forKey: (NSString *)key
{
  [self setSetting: [NSNumber numberWithBool: value] forKey: key];
}

- (void)setIntegerSetting: (NSInteger)value forKey: (NSString *)key
{
  [self setSetting: @(value) forKey: key];
}

- (void)setDoubleSetting: (double)value forKey: (NSString *)key
{
  [self setSetting: @(value) forKey: key];
}

- (void)setStringSetting: (NSString *)value forKey: (NSString *)key
{
  [self setSetting: value forKey: key];
}

#pragma mark - Statistics and tools

static TorrentStats *StatsFromFields(NSDictionary *fields)
{
  TorrentStats *stats = [[TorrentStats alloc] init];
  stats.uploaded = Unsigned(fields[@"uploadedBytes"]);
  stats.downloaded = Unsigned(fields[@"downloadedBytes"]);
  stats.secondsActive = Unsigned(fields[@"secondsActive"]);
  stats.sessionCount = Unsigned(fields[@"sessionCount"]);
  /* libtransmission's encoding: -1 no ratio, -2 infinite. */
  if (stats.downloaded > 0)
    {
      stats.ratio = (double)stats.uploaded / (double)stats.downloaded;
    }
  else
    {
      stats.ratio = stats.uploaded > 0 ? -2 : -1;
    }
  return stats;
}

- (TorrentStats *)sessionStats
{
  return StatsFromFields([self call: @"session-stats" arguments: nil][@"current-stats"] ?: @{});
}

- (TorrentStats *)cumulativeStats
{
  return StatsFromFields([self call: @"session-stats" arguments: nil][@"cumulative-stats"] ?: @{});
}

/* The port check and the block list download answer after seconds. */
- (void)testPortWithCompletion: (void (^)(BOOL, NSString *))completion
{
  [NSThread detachNewThreadWithBlock: ^{
    NSError *error = nil;
    NSDictionary *reply = [self call: @"port-test" arguments: nil error: &error];
    BOOL open = [reply[@"port-is-open"] boolValue];
    NSString *text = error.localizedDescription;
    [[NSOperationQueue mainQueue] addOperationWithBlock: ^{
      completion(open, text);
    }];
  }];
}

- (BOOL)isBlocklistUpdateDueAt: (NSDate *)date
{
  if (![self boolSettingForKey: @"blocklist-enabled"])
    {
      return NO;
    }
  if ([self integerSettingForKey: @"blocklist-size"] == 0)
    {
      return YES;
    }
  NSDate *last = [[NSUserDefaults standardUserDefaults] objectForKey: kBlocklistDateKey];
  return [self boolSettingForKey: @"blocklist-updates-enabled"]
    && (last == nil || [date timeIntervalSinceDate: last] > kBlocklistAge);
}

- (void)updateBlocklistWithCompletion: (void (^)(NSInteger, NSString *))completion
{
  [NSThread detachNewThreadWithBlock: ^{
    NSError *error = nil;
    NSDictionary *reply = [self call: @"blocklist-update" arguments: nil error: &error];
    NSInteger rules = [reply[@"blocklist-size"] integerValue];
    NSString *text = error.localizedDescription;
    if (reply != nil)
      {
        /* The cached settings still hold the old rule count. */
        @synchronized (self)
          {
            _settings = nil;
          }
        [[NSUserDefaults standardUserDefaults] setObject: [NSDate date] forKey: kBlocklistDateKey];
      }
    [[NSOperationQueue mainQueue] addOperationWithBlock: ^{
      completion(rules, text);
    }];
  }];
}

- (void)shutdown
{
  [_transport shutdown];
}

@end
