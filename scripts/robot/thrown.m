// For the random walk on GitHub's Macs, and only in its copy of Listy: whenever something is thrown, also when macOS catches it again
// and only says "NSRangeException: <private>", this writes down what it was and how it got there. Nothing gets slower by it, as it does
// in a debugger. (Nothing of this is in Listy.)
#import <Foundation/Foundation.h>
#import <objc/objc-exception.h>

static objc_exception_preprocessor before;
static _Atomic int many;

static id note(id thrown) {
    id e = before ? before(thrown) : thrown;
    const char *to = getenv("LISTY_THROWN");
    if (to && [e isKindOfClass:[NSException class]] && many++ < 60) {
        NSDateFormatter *clock = [NSDateFormatter new];
        clock.dateFormat = @"HH:mm:ss.SSS";
        NSMutableString *s = [NSMutableString stringWithFormat:@"%@ %@: %@ (%@)\n", [clock stringFromDate:[NSDate date]], [e name], [e reason],
                              NSThread.isMainThread ? @"main thread" : @"another thread"];
        for (NSString *l in NSThread.callStackSymbols) [s appendFormat:@"   %@\n", l];
        FILE *f = fopen(to, "a");
        if (f) { fputs(s.UTF8String, f); fclose(f); }
    }
    return e;
}

__attribute__((constructor)) static void start(void) { before = objc_setExceptionPreprocessor(note); }
