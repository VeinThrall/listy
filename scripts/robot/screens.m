// Screens for the pretend hand, on GitHub's Macs only. Each lasts until this is stopped, like a screen that's unplugged.
//   screens small [WIDTH]       the Mac's own screen, no wider than that
//   screens second WIDTH HEIGHT another one, on the right
//   screens list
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
        } else if ([what isEqual:@"second"]) {
            unsigned int w = argc > 2 ? atoi(argv[2]) : 1600, h = argc > 3 ? atoi(argv[3]) : 900;
            Class D = NSClassFromString(@"CGVirtualDisplayDescriptor"), M = NSClassFromString(@"CGVirtualDisplayMode");
            Class S = NSClassFromString(@"CGVirtualDisplaySettings"), V = NSClassFromString(@"CGVirtualDisplay");
            if (!D || !M || !S || !V) { printf("can't make a screen here\n"); return 1; }
            CGVirtualDisplayDescriptor *d = [D new];
            d.queue = dispatch_get_main_queue();
            d.name = @"Second";
            d.maxPixelsWide = w; d.maxPixelsHigh = h;
            d.sizeInMillimeters = CGSizeMake(500, 280);
            d.vendorID = 0x1234; d.productID = 0x5678; d.serialNum = 7;
            CGVirtualDisplay *v = [[V alloc] initWithDescriptor:d];
            CGVirtualDisplaySettings *s = [S new];
            s.modes = @[[[M alloc] initWithWidth:w height:h refreshRate:60]];
            if (!v || ![v applySettings:s]) { printf("the screen didn't come\n"); return 1; }
            keep = v;
            [NSThread sleepForTimeInterval:1];
            // To the right of the Mac's own.
            CGDisplayConfigRef c;
            CGBeginDisplayConfiguration(&c);
            CGConfigureDisplayOrigin(c, v.displayID, (int32_t)CGDisplayBounds(CGMainDisplayID()).size.width, 0);
            CGCompleteDisplayConfiguration(c, kCGConfigureForAppOnly);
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
