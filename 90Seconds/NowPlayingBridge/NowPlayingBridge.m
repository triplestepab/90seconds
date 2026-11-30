#import <Foundation/Foundation.h>
#import <dlfcn.h>

typedef void (*GetNowPlayingInfo)(dispatch_queue_t, void (^)(NSDictionary *));
typedef void (*RegisterNotifications)(dispatch_queue_t);
typedef void (*GetPlayingState)(dispatch_queue_t, void (^)(bool));
typedef void (*GetPlayerPID)(dispatch_queue_t, void (^)(int));

static GetNowPlayingInfo getInfo;
static GetPlayingState getPlaying;
static GetPlayerPID getPID;
static NSData *lastPayload;

static BOOL refreshing;
static BOOL refreshPending;
static BOOL checkingPlayback;
static BOOL hasSnapshot;
static NSDictionary *cachedInfo;
static int cachedPID;
static bool cachedPlaying;
static NSUInteger playbackRevision;

static void publishTrack(NSDictionary *info, bool playing, int pid) {
    @autoreleasepool {
        id title = info[@"kMRMediaRemoteNowPlayingInfoTitle"];
        id artist = info[@"kMRMediaRemoteNowPlayingInfoArtist"];
        id identifier = info[@"kMRMediaRemoteNowPlayingInfoContentItemIdentifier"] ?: info[@"kMRMediaRemoteNowPlayingInfoUniqueIdentifier"];
        NSDictionary *track = @{
            @"title": [title isKindOfClass:NSString.class] ? title : @"",
            @"artist": [artist isKindOfClass:NSString.class] ? artist : @"",
            @"identifier": [identifier isKindOfClass:NSString.class] || [identifier isKindOfClass:NSNumber.class] ? [identifier description] : @"",
            @"playing": @(playing),
            @"playerPID": @(pid)
        };
        NSData *payload = [NSJSONSerialization dataWithJSONObject:track options:NSJSONWritingSortedKeys error:nil];
        if (payload && ![payload isEqualToData:lastPayload]) {
            lastPayload = payload;
            fwrite(payload.bytes, 1, payload.length, stdout);
            fputc('\n', stdout);
            fflush(stdout);
        }
    }
}

static void refreshTrack(void) {
    if (refreshing) {
        refreshPending = YES;
        return;
    }
    refreshing = YES;
    getInfo(dispatch_get_main_queue(), ^(NSDictionary *info) {
        getPID(dispatch_get_main_queue(), ^(int pid) {
            NSUInteger revision = playbackRevision;
            getPlaying(dispatch_get_main_queue(), ^(bool playing) {
                cachedInfo = info;
                cachedPID = pid;
                if (!hasSnapshot || revision == playbackRevision) {
                    if (cachedPlaying != playing) { playbackRevision++; }
                    cachedPlaying = playing;
                }
                hasSnapshot = YES;
                publishTrack(cachedInfo, cachedPlaying, cachedPID);
                refreshing = NO;
                if (refreshPending) {
                    refreshPending = NO;
                    refreshTrack();
                }
            });
        });
    });
}

static void refreshPlaybackState(void) {
    if (checkingPlayback) { return; }
    checkingPlayback = YES;
    getPlaying(dispatch_get_main_queue(), ^(bool playing) {
        checkingPlayback = NO;
        if (hasSnapshot && playing != cachedPlaying) {
            cachedPlaying = playing;
            playbackRevision++;
            // Publish state immediately instead of waiting for track metadata.
            publishTrack(cachedInfo, cachedPlaying, cachedPID);
            refreshTrack();
        }
    });
}

__attribute__((visibility("default")))
void ninety_now_playing_stream(void) {
    @autoreleasepool {
        void *framework = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        getInfo = framework ? dlsym(framework, "MRMediaRemoteGetNowPlayingInfo") : NULL;
        getPlaying = framework ? dlsym(framework, "MRMediaRemoteGetNowPlayingApplicationIsPlaying") : NULL;
        getPID = framework ? dlsym(framework, "MRMediaRemoteGetNowPlayingApplicationPID") : NULL;
        RegisterNotifications registerNotifications = framework ? dlsym(framework, "MRMediaRemoteRegisterForNowPlayingNotifications") : NULL;
        if (!getInfo || !getPlaying || !getPID || !registerNotifications) {
            fprintf(stderr, "System Now Playing metadata is unavailable.\n");
            exit(78);
        }
        registerNotifications(dispatch_get_main_queue());
        NSMutableArray *observers = [NSMutableArray array];
        for (NSString *name in @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                                 @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
                                 @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification"]) {
            [observers addObject:[NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                if ([note.name isEqualToString:@"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification"]) {
                    refreshPlaybackState();
                } else {
                    refreshTrack();
                }
            }]];
        }
        [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *timer) { refreshTrack(); }];
        [NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) { refreshPlaybackState(); }];
        refreshTrack();
        [NSRunLoop.mainRunLoop run];
        (void)observers;
    }
}
