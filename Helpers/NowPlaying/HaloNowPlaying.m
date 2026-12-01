// Halo's Now Playing reader.
//
// Since macOS 15.4 only Apple's own programs may read what the system is playing
// (MediaRemote). Halo starts /usr/bin/perl, an Apple program, which loads this
// library and calls halo_now_playing(). From then on:
//   stdout: one JSON object per line each time the playing app, track or state changes;
//   stdin:  one command per line (play, pause, toggle, next, previous, seek <s>,
//           shuffle <mode>, repeat <mode>). When stdin closes (Halo quit) the reader exits.
// Before macOS 15.4 the same calls work too, so Halo uses this path on every version.

#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonDigest.h>
#import <dlfcn.h>
#import <unistd.h>

typedef void (*MRGetInfoFn)(dispatch_queue_t, void (^)(CFDictionaryRef));
typedef void (*MRGetBoolFn)(dispatch_queue_t, void (^)(Boolean));
typedef void (*MRGetPIDFn)(dispatch_queue_t, void (^)(int));
typedef void (*MRGetClientFn)(dispatch_queue_t, void (^)(id));
typedef CFStringRef (*MRClientStringFn)(id);
typedef void (*MRRegisterFn)(dispatch_queue_t);
typedef Boolean (*MRSendCommandFn)(int, CFDictionaryRef);
typedef void (*MRSetDoubleFn)(double);
typedef void (*MRSetIntFn)(int);

static MRGetInfoFn getInfo;
static MRGetBoolFn getIsPlaying;
static MRGetPIDFn getPID;
static MRGetClientFn getClient;
static MRClientStringFn clientBundleID, clientParentBundleID;
static MRSendCommandFn sendCommand;
static MRSetDoubleFn setElapsed;
static MRSetIntFn setShuffle, setRepeat;

static dispatch_queue_t queue;
static NSString *lastArtworkID = @"";
static NSData *lastLine;
static BOOL emitScheduled = NO;
static dispatch_source_t stdinSource, safetyTimer;

static void writeLine(NSDictionary *object) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:object options:NSJSONWritingSortedKeys error:nil];
    if (!data) return;
    // Nothing new since the last line: stay quiet.
    if (!object[@"artwork"] && [data isEqualToData:lastLine]) return;
    lastLine = object[@"artwork"] ? nil : data;
    fwrite(data.bytes, 1, data.length, stdout);
    fputc('\n', stdout);
    fflush(stdout);
}

static NSString *digest(NSData *data) {
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, hash);
    NSMutableString *s = [NSMutableString string];
    for (int i = 0; i < 8; i++) [s appendFormat:@"%02x", hash[i]];
    return s;
}

static id number(NSDictionary *info, NSString *key) {
    id value = info[key];
    return [value isKindOfClass:NSNumber.class] ? value : nil;
}

static id string(NSDictionary *info, NSString *key) {
    id value = info[key];
    return [value isKindOfClass:NSString.class] ? value : nil;
}

/// Reads everything, then writes one line.
static void emit(void) {
    emitScheduled = NO;
    __block NSDictionary *info = nil;
    __block BOOL playing = NO;
    __block int pid = 0;
    __block NSString *bundle = nil, *parent = nil;
    dispatch_group_t group = dispatch_group_create();

    dispatch_group_enter(group);
    getInfo(queue, ^(CFDictionaryRef dict) {
        info = dict ? [(__bridge NSDictionary *)dict copy] : nil;
        dispatch_group_leave(group);
    });
    if (getIsPlaying) {
        dispatch_group_enter(group);
        getIsPlaying(queue, ^(Boolean value) {
            playing = value;
            dispatch_group_leave(group);
        });
    }
    if (getPID) {
        dispatch_group_enter(group);
        getPID(queue, ^(int value) {
            pid = value;
            dispatch_group_leave(group);
        });
    }
    if (getClient) {
        dispatch_group_enter(group);
        getClient(queue, ^(id client) {
            if (client && clientBundleID) bundle = [(__bridge NSString *)clientBundleID(client) copy];
            if (client && clientParentBundleID) parent = [(__bridge NSString *)clientParentBundleID(client) copy];
            dispatch_group_leave(group);
        });
    }

    dispatch_group_notify(group, queue, ^{
        NSString *title = string(info, @"kMRMediaRemoteNowPlayingInfoTitle");
        if (!info || title.length == 0) {
            lastArtworkID = @"";
            writeLine(@{@"empty": @YES, @"pid": @(pid)});
            return;
        }
        NSMutableDictionary *out = [NSMutableDictionary dictionary];
        out[@"title"] = title;
        out[@"pid"] = @(pid);
        out[@"playing"] = @(playing);
        if (bundle) out[@"bundle"] = bundle;
        if (parent) out[@"parent"] = parent;
        NSString *artist = string(info, @"kMRMediaRemoteNowPlayingInfoArtist");
        NSString *album = string(info, @"kMRMediaRemoteNowPlayingInfoAlbum");
        if (artist) out[@"artist"] = artist;
        if (album) out[@"album"] = album;
        for (NSString *key in @[@"Duration", @"ElapsedTime", @"PlaybackRate", @"ShuffleMode", @"RepeatMode"]) {
            NSNumber *n = number(info, [@"kMRMediaRemoteNowPlayingInfo" stringByAppendingString:key]);
            if (n) out[key.lowercaseString] = n;
        }
        id stamp = info[@"kMRMediaRemoteNowPlayingInfoTimestamp"];
        out[@"timestamp"] = @([stamp isKindOfClass:NSDate.class] ? [stamp timeIntervalSince1970] : NSDate.date.timeIntervalSince1970);

        id artwork = info[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
        if ([artwork isKindOfClass:NSData.class] && [artwork length] > 0) {
            NSString *artworkID = digest(artwork);
            out[@"artworkID"] = artworkID;
            // The image itself only when it changed: covers can be a few hundred KB.
            if (![artworkID isEqualToString:lastArtworkID]) {
                out[@"artwork"] = [artwork base64EncodedStringWithOptions:0];
                lastArtworkID = artworkID;
            }
        } else {
            lastArtworkID = @"";
        }
        writeLine(out);
    });
}

/// Notifications come in bursts; read once they settle.
static void scheduleEmit(void) {
    if (emitScheduled) return;
    emitScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), queue, ^{ emit(); });
}

static void handle(NSString *line) {
    NSArray<NSString *> *parts = [line componentsSeparatedByString:@" "];
    NSString *command = parts.firstObject;
    double argument = parts.count > 1 ? parts[1].doubleValue : 0;
    // MRMediaRemoteCommand values.
    NSDictionary<NSString *, NSNumber *> *simple = @{
        @"play": @0, @"pause": @1, @"toggle": @2, @"stop": @3, @"next": @4, @"previous": @5,
    };
    if (simple[command]) {
        if (sendCommand) sendCommand(simple[command].intValue, NULL);
    } else if ([command isEqualToString:@"seek"]) {
        if (setElapsed) setElapsed(argument);
    } else if ([command isEqualToString:@"shuffle"]) {
        if (setShuffle) setShuffle((int)argument);
    } else if ([command isEqualToString:@"repeat"]) {
        if (setRepeat) setRepeat((int)argument);
    } else if ([command isEqualToString:@"refresh"]) {
        lastArtworkID = @"";
    }
    scheduleEmit();
    // Some players answer a moment later without a notification.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), queue, ^{ scheduleEmit(); });
}

static void listenToStdin(void) {
    static NSMutableData *buffer;
    buffer = [NSMutableData data];
    dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, STDIN_FILENO, 0, queue);
    dispatch_source_set_event_handler(source, ^{
        char chunk[1024];
        ssize_t n = read(STDIN_FILENO, chunk, sizeof chunk);
        if (n <= 0) exit(0); // Halo quit.
        [buffer appendBytes:chunk length:(NSUInteger)n];
        while (YES) {
            NSRange newline = [buffer rangeOfData:[NSData dataWithBytes:"\n" length:1] options:0 range:NSMakeRange(0, buffer.length)];
            if (newline.location == NSNotFound) break;
            NSData *lineData = [buffer subdataWithRange:NSMakeRange(0, newline.location)];
            [buffer replaceBytesInRange:NSMakeRange(0, newline.location + 1) withBytes:NULL length:0];
            NSString *line = [[NSString alloc] initWithData:lineData encoding:NSUTF8StringEncoding];
            if (line.length) handle([line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]);
        }
    });
    dispatch_resume(source);
    stdinSource = source;
}

/// Called from perl (as an XSUB, whose two arguments are ignored). Never returns.
__attribute__((visibility("default")))
void halo_now_playing(__unused void *unused1, __unused void *unused2) {
    @autoreleasepool {
        void *mr = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
        if (!mr) {
            writeLine(@{@"error": @"MediaRemote not found"});
            exit(2);
        }
        getInfo = (MRGetInfoFn)dlsym(mr, "MRMediaRemoteGetNowPlayingInfo");
        getIsPlaying = (MRGetBoolFn)dlsym(mr, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
        getPID = (MRGetPIDFn)dlsym(mr, "MRMediaRemoteGetNowPlayingApplicationPID");
        getClient = (MRGetClientFn)dlsym(mr, "MRMediaRemoteGetNowPlayingClient");
        clientBundleID = (MRClientStringFn)dlsym(mr, "MRNowPlayingClientGetBundleIdentifier");
        clientParentBundleID = (MRClientStringFn)dlsym(mr, "MRNowPlayingClientGetParentAppBundleIdentifier");
        sendCommand = (MRSendCommandFn)dlsym(mr, "MRMediaRemoteSendCommand");
        setElapsed = (MRSetDoubleFn)dlsym(mr, "MRMediaRemoteSetElapsedTime");
        setShuffle = (MRSetIntFn)dlsym(mr, "MRMediaRemoteSetShuffleMode");
        setRepeat = (MRSetIntFn)dlsym(mr, "MRMediaRemoteSetRepeatMode");
        MRRegisterFn registerForNotifications = (MRRegisterFn)dlsym(mr, "MRMediaRemoteRegisterForNowPlayingNotifications");
        if (!getInfo || !registerForNotifications) {
            writeLine(@{@"error": @"MediaRemote functions missing"});
            exit(2);
        }

        queue = dispatch_queue_create("app.halo.nowplaying", DISPATCH_QUEUE_SERIAL);
        registerForNotifications(queue);
        NSArray *names = @[
            @"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
            @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
            @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
            @"kMRMediaRemoteNowPlayingApplicationClientStateDidChange",
            @"kMRMediaRemoteNowPlayingPlaybackQueueChangedNotification",
        ];
        for (NSString *literal in names) {
            // The exported constant when there is one, else its usual value.
            CFStringRef *constant = (CFStringRef *)dlsym(mr, literal.UTF8String);
            NSString *name = constant && *constant ? (__bridge NSString *)*constant : literal;
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil
                                                        usingBlock:^(__unused NSNotification *note) {
                dispatch_async(queue, ^{ scheduleEmit(); });
            }];
        }
        // A slow safety net: players that never post (some web players) still update.
        safetyTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
        dispatch_source_set_timer(safetyTimer, dispatch_time(DISPATCH_TIME_NOW, 0), 5 * NSEC_PER_SEC, NSEC_PER_SEC);
        dispatch_source_set_event_handler(safetyTimer, ^{ scheduleEmit(); });
        dispatch_resume(safetyTimer);

        listenToStdin();
        writeLine(@{@"ready": @YES});
        dispatch_async(queue, ^{ scheduleEmit(); });
    }
    CFRunLoopRun();
    exit(0);
}
