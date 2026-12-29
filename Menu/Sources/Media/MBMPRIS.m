/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBMPRIS.h"
#import "MBDBus.h"
#import "GSMediaPlayer2.h"

static NSString *const MBMPRISPrefix = @"org.mpris.MediaPlayer2.";
static NSString *const MBMPRISPath = @"/org/mpris/MediaPlayer2";
static NSString *const MBMPRISRoot = @"org.mpris.MediaPlayer2";
static NSString *const MBMPRISPlayerInterface = @"org.mpris.MediaPlayer2.Player";
static NSString *const MBMPRISProperties = @"org.freedesktop.DBus.Properties";
static NSString *const MBMPRISBus = @"org.freedesktop.DBus";

static id MBOfClass(id value, Class class)
{
    return [value isKindOfClass:class] ? value : nil;
}

BOOL MBMPRISIsPlayerName(NSString *name)
{
    return [MBOfClass(name, [NSString class]) hasPrefix:MBMPRISPrefix]
           && [name length] > [MBMPRISPrefix length];
}

NSDictionary *MBMPRISPlayer(NSString *busName, NSDictionary *root, NSDictionary *player)
{
    NSString *identity = MBOfClass(root[@"Identity"], [NSString class]);
    if ([identity length] == 0) {
        identity = [busName substringFromIndex:[MBMPRISPrefix length]];
    }
    NSString *status = MBOfClass(player[@"PlaybackStatus"], [NSString class]);
    if (![@[ GSMediaPlayer2Playing, GSMediaPlayer2Paused ] containsObject:status]) {
        status = GSMediaPlayer2Stopped;
    }
    NSDictionary *track = MBOfClass(player[@"Metadata"], [NSDictionary class]);
    id artists = track[@"xesam:artist"];
    NSString *artist = MBOfClass(artists, [NSString class]);
    if ([artists isKindOfClass:[NSArray class]]) {
        NSPredicate *strings = [NSPredicate predicateWithBlock:^BOOL(id name, NSDictionary *bindings) {
            return [name isKindOfClass:[NSString class]];
        }];
        artist = [[artists filteredArrayUsingPredicate:strings] componentsJoinedByString:@", "];
    }
    return @{ @"identifier": busName, @"identity": identity, @"playbackStatus": status,
              @"title": MBOfClass(track[@"xesam:title"], [NSString class]) ?: @"",
              @"artist": artist ?: @"", @"native": @NO };
}

NSArray *MBMPRISCommands(void)
{
    return @[ @"Play", @"Pause", @"PlayPause", @"Stop", @"Next", @"Previous" ];
}

@implementation MBMPRIS
{
    MBDBus *_bus;
    /* Bus name -> {owner, root, player}: the unique name signals come
       from, and the properties of both interfaces as last read or
       changed. */
    NSMutableDictionary *_state;
    /* Bus name -> the token of the read in flight; a reply of an older
       read is dropped. */
    NSMutableDictionary *_reads;
    BOOL _listing;
    BOOL _listAgain;
}

- (instancetype)initWithBus:(MBDBus *)bus
{
    self = [super init];
    if (self) {
        _bus = bus;
        _state = [NSMutableDictionary dictionary];
        _reads = [NSMutableDictionary dictionary];
        _players = @[];
    }
    return self;
}

- (void)start
{
    __weak MBMPRIS *weakSelf = self;
    /* Not arg0prefix, which the bus refuses for a plain arg0 (Q348): every
       change of a name comes, and the others are turned down here. */
    [_bus addMatch:@{ @"sender": MBMPRISBus, @"interface": MBMPRISBus,
                      @"member": @"NameOwnerChanged" }
           handler:^(MBDBusMessage *signal) {
               [weakSelf nameOwnerChanged:signal.arguments];
           }];
    [_bus addMatch:@{ @"interface": MBMPRISProperties, @"member": @"PropertiesChanged",
                      @"arg0": MBMPRISPlayerInterface }
           handler:^(MBDBusMessage *signal) {
               [weakSelf propertiesChanged:signal];
           }];
    /* A lost bus shows no players rather than ones that are gone (Q350). */
    [_bus addMatch:@{ @"path": @"/org/freedesktop/DBus/Local",
                      @"interface": @"org.freedesktop.DBus.Local", @"member": @"Disconnected" }
           handler:^(MBDBusMessage *signal) {
               [weakSelf forgetAll];
           }];
    [self refresh];
}

- (void)refresh
{
    if (_listing) {
        _listAgain = YES;
        return;
    }
    _listing = YES;
    __weak MBMPRIS *weakSelf = self;
    [_bus call:MBMPRISBus path:@"/org/freedesktop/DBus" interface:MBMPRISBus method:@"ListNames"
     signature:nil arguments:nil reply:^(MBDBusMessage *reply, NSString *error) {
         [weakSelf listed:MBOfClass([reply.arguments firstObject], [NSArray class])];
     }];
}

- (void)listed:(NSArray *)names
{
    _listing = NO;
    /* No answer keeps what is known. */
    if (names != nil) {
        NSArray *players = [names filteredArrayUsingPredicate:
            [NSPredicate predicateWithBlock:^BOOL(id name, NSDictionary *bindings) {
                return MBMPRISIsPlayerName(name);
            }]];
        for (NSString *name in [_state allKeys]) {
            if (![players containsObject:name]) {
                [self forget:name];
            }
        }
        for (NSString *name in players) {
            [self read:name];
        }
        [self publish];
    }
    if (_listAgain) {
        _listAgain = NO;
        [self refresh];
    }
}

/* Both interfaces; the replies' sender is the owner signals come from.
   A program that answers neither is no player to steer. */
- (void)read:(NSString *)name
{
    id token = [[NSObject alloc] init];
    _reads[name] = token;
    __weak MBMPRIS *weakSelf = self;
    MBDBus *bus = _bus;
    [bus call:name path:MBMPRISPath interface:MBMPRISProperties method:@"GetAll"
        signature:@"s" arguments:@[ MBMPRISRoot ]
         reply:^(MBDBusMessage *rootReply, NSString *rootError) {
        [bus call:name path:MBMPRISPath interface:MBMPRISProperties method:@"GetAll"
            signature:@"s" arguments:@[ MBMPRISPlayerInterface ]
             reply:^(MBDBusMessage *playerReply, NSString *playerError) {
            [weakSelf read:name token:token owner:playerReply.sender ?: rootReply.sender
                      root:MBOfClass([rootReply.arguments firstObject], [NSDictionary class])
                    player:MBOfClass([playerReply.arguments firstObject], [NSDictionary class])];
        }];
    }];
}

- (void)read:(NSString *)name token:(id)token owner:(NSString *)owner root:(NSDictionary *)root
      player:(NSDictionary *)player
{
    if (_reads[name] != token) {
        return;
    }
    [_reads removeObjectForKey:name];
    if (owner == nil || (root == nil && player == nil)) {
        [_state removeObjectForKey:name];
    } else {
        _state[name] = [@{ @"owner": owner, @"root": root ?: @{}, @"player": player ?: @{} }
                           mutableCopy];
    }
    [self publish];
}

- (void)forget:(NSString *)name
{
    [_state removeObjectForKey:name];
    [_reads removeObjectForKey:name];
}

- (void)forgetAll
{
    [_state removeAllObjects];
    [_reads removeAllObjects];
    [self publish];
}

- (void)publish
{
    NSMutableArray *players = [NSMutableArray array];
    for (NSString *name in [[_state allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        [players addObject:MBMPRISPlayer(name, _state[name][@"root"], _state[name][@"player"])];
    }
    if ([players isEqual:_players]) {
        return;
    }
    _players = [players copy];
    if (self.changed != nil) {
        self.changed();
    }
}

#pragma mark Signals

- (void)nameOwnerChanged:(NSArray *)arguments
{
    NSString *name = [arguments firstObject];
    if (!MBMPRISIsPlayerName(name) || [arguments count] < 3) {
        return;
    }
    if ([MBOfClass(arguments[2], [NSString class]) length] == 0) {
        [self forget:name];
        [self publish];
    } else {
        [self read:name];
    }
}

/* Signals carry the sender's unique name; one no read has seen (a player
   that just started) makes the bus be read again (Q352). */
- (void)propertiesChanged:(MBDBusMessage *)signal
{
    NSString *name = nil;
    for (NSString *each in _state) {
        if ([_state[each][@"owner"] isEqual:signal.sender]) {
            name = each;
        }
    }
    NSArray *arguments = signal.arguments;
    if (name == nil || [arguments count] < 3) {
        [self refresh];
        return;
    }
    /* A player may name a changed property without its value. */
    NSArray *invalidated = MBOfClass(arguments[2], [NSArray class]);
    if ([invalidated containsObject:@"PlaybackStatus"] || [invalidated containsObject:@"Metadata"]) {
        [self read:name];
        return;
    }
    NSMutableDictionary *player = [_state[name][@"player"] mutableCopy];
    [player addEntriesFromDictionary:MBOfClass(arguments[1], [NSDictionary class]) ?: @{}];
    _state[name][@"player"] = player;
    [self publish];
}

#pragma mark Commands

- (BOOL)send:(NSString *)method to:(NSString *)busName
{
    if (![MBMPRISCommands() containsObject:method] || !MBMPRISIsPlayerName(busName)
        || _state[busName] == nil) {
        return NO;
    }
    /* No reply asked: a player answers nothing to these, and one that just
       quit drops the message. */
    [_bus call:busName path:MBMPRISPath interface:MBMPRISPlayerInterface method:method
     signature:nil arguments:nil reply:nil];
    return YES;
}

@end
