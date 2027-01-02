// For GitHub's Macs only, and only in the test copy of Listy: it asks macOS for the calendars as Listy itself, writes down what
// the answer was, and ends before any window opens. For a macOS whose own list of answers can't be written to.
#import <AppKit/AppKit.h>
#import <EventKit/EventKit.h>
#import <objc/runtime.h>

__attribute__((constructor)) static void start(void) {
    NSString *to = NSProcessInfo.processInfo.environment[@"ASKS_TO"];
    if (!to) return;
    method_setImplementation(class_getInstanceMethod(NSApplication.class, @selector(run)), imp_implementationWithBlock(^(id me) {
        EKEventStore *store = [EKEventStore new];
        [store requestFullAccessToEventsWithCompletion:^(BOOL yes, NSError *why) {
            [[NSString stringWithFormat:@"allowed: %d %@\n", yes, why ?: @""] writeToFile:to atomically:YES encoding:NSUTF8StringEncoding error:nil];
            _exit(0);
        }];
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:40]];
        _exit(1);
    }));
}
