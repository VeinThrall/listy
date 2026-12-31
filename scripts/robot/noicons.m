// For GitHub's Macs only, and only in the test copy of Listy: the icon service there is stuck, so every question with an icon
// on it (Sign out? Delete everything?) takes five to fifteen minutes to open. This answers with an empty picture instead.
// (Nothing of this is in Listy: try.sh's parts load it into their own copy.)
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

__attribute__((constructor)) static void start(void) {
    unsigned int n = 0;
    Method *all = class_copyMethodList([NSWorkspace class], &n);
    IMP blank = imp_implementationWithBlock(^NSImage *(id me) { return [[NSImage alloc] initWithSize:NSMakeSize(32, 32)]; });
    for (unsigned int i = 0; i < n; i++) {
        NSString *name = NSStringFromSelector(method_getName(all[i]));
        if (([name hasPrefix:@"iconFor"] || [name hasPrefix:@"_iconFor"]) && method_getTypeEncoding(all[i])[0] == '@') {
            method_setImplementation(all[i], blank);
            NSLog(@"no icons: %@", name);
        }
    }
    free(all);
}
