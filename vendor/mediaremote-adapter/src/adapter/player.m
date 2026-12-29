// Added by FreeGlyph.

#import "adapter/player.h"

#import "MediaRemoteAdapter.h"
#import "adapter/get.h"
#import "adapter/globals.h"
#import "adapter/keys.h"
#import "private/MediaRemote.h"
#import "utility/helpers.h"

#define TIMEOUT dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)

static NSString *appIdentifier(NSDictionary *data) {
    return data[kMRAParentApplicationBundleIdentifier] ?: data[kMRABundleIdentifier];
}

static NSDictionary *playingOrFirst(NSArray *players) {
    for (NSDictionary *data in players) {
        if ([data[kMRAPlaying] boolValue]) return data;
    }
    return players.firstObject;
}

// The application macOS sends media commands to: usually the last one that started playing.
static NSString *activeApp(void) {
    __block NSString *identifier = nil;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    g_mediaRemote.getNowPlayingClient(g_serialdispatchQueue, ^(id client) {
      if ([client respondsToSelector:@selector(parentApplicationBundleIdentifier)]) identifier = [client parentApplicationBundleIdentifier];
      if (!identifier && [client respondsToSelector:@selector(bundleIdentifier)]) identifier = [client bundleIdentifier];
      dispatch_semaphore_signal(done);
    });
    return dispatch_semaphore_wait(done, TIMEOUT) == 0 ? identifier : nil;
}

BOOL isActiveApp(NSString *identifier) { return [activeApp() isEqual:identifier]; }

static NSDictionary *find(NSArray *players, NSString *identifier) {
    return playingOrFirst([players filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *data, id _) { return [appIdentifier(data) isEqual:identifier]; }]]);
}

static void print(NSString *type, BOOL diff, id payload) {
    NSString *line = serializeJsonDictionarySafe(@{@"type" : type, @"diff" : @(diff), @"payload" : payload}, NO);
    if (line) printOut(line);
}

static BOOL sameValue(id a, id b) { return a == b || [a isEqual:b]; }

void streamPlayers(NSString *pinned) {
    dispatch_queue_t queue = dispatch_queue_create("players", DISPATCH_QUEUE_SERIAL); // reading blocks while the global queue answers
    __block NSDictionary *last = nil;
    __block NSArray *lastList = nil;
    __block BOOL pending = NO, first = YES;
    void (^update)(void) = ^{
      pending = NO;
      NSArray *players = internal_get_for_bundle(nil);
      NSString *active = activeApp();
      NSMutableArray *list = [NSMutableArray array];
      for (NSDictionary *data in players) {
          NSMutableDictionary *entry = [[data dictionaryWithValuesForKeys:@[ kMRATitle, kMRAArtist, kMRAPlaying ]] mutableCopy];
          entry[@"app"] = appIdentifier(data);
          entry[@"active"] = @([appIdentifier(data) isEqual:active]);
          [list addObject:entry];
      }
      if (![list isEqual:lastList]) print(@"players", NO, @{@"players" : list});
      lastList = list;

      NSMutableDictionary *data = [(find(players, pinned) ?: find(players, active) ?: playingOrFirst(players)) mutableCopy];
      [data removeObjectForKey:kMRASupportedCommands]; // unused, and long
      BOOL same = last && data && sameValue(last[kMRATitle], data[kMRATitle]) && sameValue(last[kMRAArtist], data[kMRAArtist]) && sameValue(appIdentifier(last), appIdentifier(data));
      if (same && !data[kMRAArtworkData]) data[kMRAArtworkData] = last[kMRAArtworkData]; // it often unloads for a moment
      if (!first && sameValue(last, data)) return;
      NSMutableDictionary *payload = [data mutableCopy] ?: [NSMutableDictionary dictionary];
      if (same) { // send only what changed
          for (NSString *key in last) {
              if (!data[key]) payload[key] = [NSNull null];
              else if ([last[key] isEqual:data[key]]) [payload removeObjectForKey:key];
          }
      }
      print(@"data", same, payload);
      last = data;
      first = NO;
    };
    void (^refresh)(void) = ^{
      dispatch_async(queue, ^{
        if (pending) return;
        pending = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 80 * NSEC_PER_MSEC), queue, ^{ @autoreleasepool { update(); } });
      });
    };
    [[NSNotificationCenter defaultCenter] addObserverForName:nil object:nil queue:nil usingBlock:^(NSNotification *notification) {
      for (NSString *prefix in @[ @"_MRMediaRemotePlayer", @"_MRMediaRemoteActivePlayer", @"_MRMediaRemoteNowPlayingPlayerDid", @"_MRMediaRemoteNowPlayingApplicationDid" ]) {
          if ([notification.name hasPrefix:prefix]) return refresh();
      }
    }];
    g_mediaRemote.registerForNowPlayingNotifications(g_serialdispatchQueue);
    refresh();
    CFRunLoopRun();
}
