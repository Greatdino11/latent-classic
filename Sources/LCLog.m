#import "LCLog.h"

void LCLog(NSString *format, ...) {
    va_list args; va_start(args, format);
    NSString *msg = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    static NSString *path; static dispatch_queue_t q; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *lib = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES)[0];
        NSString *dir = [lib stringByAppendingPathComponent:@"LatentClassic"];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
        path = [dir stringByAppendingPathComponent:@"debug.log"];
        NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
        if ([attrs fileSize] > 256 * 1024) [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];   // keep it small
        q = dispatch_queue_create("latent.log", DISPATCH_QUEUE_SERIAL);
    });
    NSString *line = [NSString stringWithFormat:@"%.3f %@ %@\n", [NSDate timeIntervalSinceReferenceDate],
                      [NSThread isMainThread] ? @"main" : @"bg", msg];
    dispatch_async(q, ^{
        NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:path];
        if (!h) { [line writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL]; return; }
        [h seekToEndOfFile]; [h writeData:[line dataUsingEncoding:NSUTF8StringEncoding]]; [h closeFile];
    });
}
