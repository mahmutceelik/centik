// Çentik medya köprüsü: macOS "Şimdi Çalıyor" (MediaRemote) bilgisini JSON satırları olarak yazar.
// macOS 15.4+ bu API'yi Apple dışı uygulamalara kapattığı için /usr/bin/perl içinden yüklenir.
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>

typedef void (*GetInfoFn)(dispatch_queue_t, void (^)(NSDictionary *));
typedef void (*GetIsPlayingFn)(dispatch_queue_t, void (^)(BOOL));
typedef void (*GetClientFn)(dispatch_queue_t, void (^)(id));
typedef NSString *(*ClientBundleFn)(id);
typedef void (*RegisterFn)(dispatch_queue_t);
typedef Boolean (*SendCmdFn)(int, NSDictionary *);

static void *mr;
static NSData *lastArtwork;

static void *MR(void) {
    if (!mr) mr = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    return mr;
}

static void emit(void) {
    GetInfoFn getInfo = (GetInfoFn)dlsym(MR(), "MRMediaRemoteGetNowPlayingInfo");
    GetIsPlayingFn getPlaying = (GetIsPlayingFn)dlsym(MR(), "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    GetClientFn getClient = (GetClientFn)dlsym(MR(), "MRMediaRemoteGetNowPlayingClient");
    ClientBundleFn bundleOf = (ClientBundleFn)dlsym(MR(), "MRNowPlayingClientGetBundleIdentifier");
    ClientBundleFn parentOf = (ClientBundleFn)dlsym(MR(), "MRNowPlayingClientGetParentAppBundleIdentifier");
    if (!getInfo) return;

    getInfo(dispatch_get_main_queue(), ^(NSDictionary *info) {
        NSMutableDictionary *out = [NSMutableDictionary new];
        id v;
        if ((v = info[@"kMRMediaRemoteNowPlayingInfoTitle"])) out[@"title"] = v;
        if ((v = info[@"kMRMediaRemoteNowPlayingInfoArtist"])) out[@"artist"] = v;
        if ((v = info[@"kMRMediaRemoteNowPlayingInfoAlbum"])) out[@"album"] = v;
        if ((v = info[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"])) out[@"rate"] = v;
        NSData *art = info[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
        if (art.length && ![art isEqualToData:lastArtwork]) {
            lastArtwork = art;
            out[@"artwork"] = [art base64EncodedStringWithOptions:0];
        } else if (!art.length) {
            lastArtwork = nil;
            out[@"noArtwork"] = @YES;
        }

        void (^finish)(void) = ^{
            NSData *json = [NSJSONSerialization dataWithJSONObject:out options:0 error:nil];
            if (json) { fwrite(json.bytes, 1, json.length, stdout); fputc('\n', stdout); fflush(stdout); }
        };

        if (getPlaying) {
            getPlaying(dispatch_get_main_queue(), ^(BOOL playing) {
                out[@"playing"] = @(playing);
                if (getClient && bundleOf) {
                    getClient(dispatch_get_main_queue(), ^(id client) {
                        NSString *b = client ? (parentOf ? parentOf(client) : nil) : nil;
                        if (!b && client) b = bundleOf(client);
                        if (b) out[@"bundle"] = b;
                        finish();
                    });
                } else finish();
            });
        } else finish();
    });
}

// perl XSUB olarak çağrılır; argümanlar yok sayılır.
void centik_stream(void *a, void *b) {
    RegisterFn reg = (RegisterFn)dlsym(MR(), "MRMediaRemoteRegisterForNowPlayingNotifications");
    if (reg) reg(dispatch_get_main_queue());
    for (NSString *name in @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                             @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
                             @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification"]) {
        [[NSNotificationCenter defaultCenter] addObserverForName:name object:nil queue:nil
                                                      usingBlock:^(NSNotification *n) { emit(); }];
    }
    emit();
    // Bildirim kaçarsa diye 3 sn'de bir yenile
    dispatch_source_t t = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(t, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), 3 * NSEC_PER_SEC, NSEC_PER_SEC / 2);
    dispatch_source_set_event_handler(t, ^{ emit(); });
    dispatch_resume(t);
    CFRunLoopRun();
}

// CENTIK_CMD: 0 oynat, 1 duraklat, 2 oynat/duraklat, 4 sonraki, 5 önceki
void centik_send(void *a, void *b) {
    const char *c = getenv("CENTIK_CMD");
    SendCmdFn send = (SendCmdFn)dlsym(MR(), "MRMediaRemoteSendCommand");
    if (c && send) send(atoi(c), nil);
    // MediaRemote komutu XPC ile eşzamansız iletir; süreç hemen çıkarsa komut kaybolur.
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.6, false);
}
