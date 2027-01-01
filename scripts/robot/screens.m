// Screens for the pretend hand, on GitHub's Macs only. Each lasts until this is stopped, like a screen that's unplugged.
//   screens small [WIDTH]       the Mac's own screen, no wider than that
//   screens second WIDTH HEIGHT another one, on the right
//   screens second W H W2 H2 [main]   the same, and each SIGUSR1 changes its size to the other one. main: it has the menu bar,
//                               and the Mac's own screen is on its right
//   screens list
//   screens size WIDTH HEIGHT   the Mac's own screen gets that size, or the nearest it can have, and keeps it. This one ends.
// (macOS has no public way to make a screen: these four classes are what screen apps use. Nothing of this is in Listy.)
#import <AppKit/AppKit.h>

@interface CGVirtualDisplayDescriptor : NSObject
@property(retain) dispatch_queue_t queue;
@property(retain) NSString *name;
@property unsigned int maxPixelsWide, maxPixelsHigh, vendorID, productID, serialNum;
@property CGSize sizeInMillimeters;
@end
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned int)w height:(unsigned int)h refreshRate:(double)r;
@end
@interface CGVirtualDisplaySettings : NSObject
@property(retain) NSArray *modes;
@property unsigned int hiDPI;
@end
@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)d;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)s;
@property(readonly) unsigned int displayID;
@end

static void list(void) {
    CGDirectDisplayID ids[8];
    uint32_t n = 0;
    CGGetActiveDisplayList(8, ids, &n);
    for (uint32_t i = 0; i < n; i++) {
        CGRect b = CGDisplayBounds(ids[i]);
        printf("%.0f %.0f %.0f %.0f%s\n", b.origin.x, b.origin.y, b.size.width, b.size.height, CGDisplayIsMain(ids[i]) ? " main" : "");
    }
    fflush(stdout);
}

static CGVirtualDisplay *made;
static unsigned int sizes[4];
static int turn = 0, isMain = 0;

// The size it has now, and where it is.
static BOOL fit(void) {
    CGVirtualDisplaySettings *s = [NSClassFromString(@"CGVirtualDisplaySettings") new];
    s.modes = @[[[NSClassFromString(@"CGVirtualDisplayMode") alloc] initWithWidth:sizes[turn * 2] height:sizes[turn * 2 + 1] refreshRate:60]];
    return [made applySettings:s];
}
static void place(void) {
    CGDirectDisplayID ids[8], own = 0;
    uint32_t n = 0;
    CGGetActiveDisplayList(8, ids, &n);
    for (uint32_t i = 0; i < n; i++) if (ids[i] != made.displayID) own = ids[i];
    CGDisplayConfigRef c;
    CGBeginDisplayConfiguration(&c);
    if (isMain) {
        CGConfigureDisplayOrigin(c, made.displayID, 0, 0);
        CGConfigureDisplayOrigin(c, own, (int32_t)sizes[turn * 2], 0);
    } else {
        CGConfigureDisplayOrigin(c, made.displayID, (int32_t)CGDisplayBounds(own).size.width, 0);
    }
    CGCompleteDisplayConfiguration(c, kCGConfigureForAppOnly);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *what = argc > 1 ? @(argv[1]) : @"list";
        id keep = nil;
        if ([what isEqual:@"small"]) {
            size_t most = argc > 2 ? atoi(argv[2]) : 1300;
            NSArray *modes = CFBridgingRelease(CGDisplayCopyAllDisplayModes(CGMainDisplayID(), NULL));
            CGDisplayModeRef best = NULL;
            for (id m in modes) {
                CGDisplayModeRef mode = (__bridge CGDisplayModeRef)m;
                size_t w = CGDisplayModeGetWidth(mode);
                if (w <= most && w >= 1000 && (!best || w > CGDisplayModeGetWidth(best))) best = mode;
            }
            if (!best || CGDisplaySetDisplayMode(CGMainDisplayID(), best, NULL) != kCGErrorSuccess) { printf("no smaller size\n"); return 1; }
        } else if ([what isEqual:@"size"]) {
            long w = argc > 2 ? atol(argv[2]) : 1920, h = argc > 3 ? atol(argv[3]) : 1080, off = LONG_MAX;
            NSArray *modes = CFBridgingRelease(CGDisplayCopyAllDisplayModes(CGMainDisplayID(), NULL));
            CGDisplayModeRef best = NULL;
            for (id m in modes) {
                CGDisplayModeRef mode = (__bridge CGDisplayModeRef)m;
                long mw = CGDisplayModeGetWidth(mode), mh = CGDisplayModeGetHeight(mode), away = labs(mw - w) + labs(mh - h);
                printf("can be %ldx%ld\n", mw, mh);
                if (away < off) { off = away; best = mode; }
            }
            CGDisplayConfigRef c;
            if (!best || CGBeginDisplayConfiguration(&c) != kCGErrorSuccess) { printf("no other size\n"); return 1; }
            CGConfigureDisplayWithDisplayMode(c, CGMainDisplayID(), best, NULL);
            CGError e = CGCompleteDisplayConfiguration(c, kCGConfigurePermanently);
            [NSThread sleepForTimeInterval:2];
            list();
            return e == kCGErrorSuccess ? 0 : 1;
        } else if ([what isEqual:@"second"]) {
            sizes[0] = argc > 2 ? atoi(argv[2]) : 1600; sizes[1] = argc > 3 ? atoi(argv[3]) : 900;
            sizes[2] = argc > 5 ? atoi(argv[4]) : sizes[0]; sizes[3] = argc > 5 ? atoi(argv[5]) : sizes[1];
            isMain = [@(argv[argc - 1]) isEqual:@"main"];
            Class D = NSClassFromString(@"CGVirtualDisplayDescriptor"), V = NSClassFromString(@"CGVirtualDisplay");
            if (!D || !V || !NSClassFromString(@"CGVirtualDisplayMode") || !NSClassFromString(@"CGVirtualDisplaySettings")) { printf("can't make a screen here\n"); return 1; }
            CGVirtualDisplayDescriptor *d = [D new];
            d.queue = dispatch_get_main_queue();
            d.name = @"Second";
            d.maxPixelsWide = MAX(sizes[0], sizes[2]); d.maxPixelsHigh = MAX(sizes[1], sizes[3]);
            d.sizeInMillimeters = CGSizeMake(500, 280);
            d.vendorID = 0x1234; d.productID = 0x5678; d.serialNum = 7;
            made = [[V alloc] initWithDescriptor:d];
            if (!made || !fit()) { printf("the screen didn't come\n"); return 1; }
            keep = made;
            [NSThread sleepForTimeInterval:1];
            place();
            signal(SIGUSR1, SIG_IGN);
            static dispatch_source_t asked;
            asked = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGUSR1, 0, dispatch_get_main_queue());
            dispatch_source_set_event_handler(asked, ^{
                turn = 1 - turn;
                printf("another size: %s\n", fit() ? "yes" : "no");
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ place(); list(); });
            });
            dispatch_resume(asked);
        } else {
            list();
            return 0;
        }
        [NSThread sleepForTimeInterval:1];
        list();
        [[NSRunLoop mainRunLoop] addPort:[NSPort port] forMode:NSDefaultRunLoopMode];
        while (keep || what) [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate distantFuture]];
    }
}
