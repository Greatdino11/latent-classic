#import "LCRoll.h"
#import <ImageIO/ImageIO.h>

static NSString *rollDirectory(void) {
    // Apps installed in /Applications on a jailbroken phone have no sandbox container: keep everything in our own
    // folder under Library either way.
    NSString *lib = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES)[0];
    NSString *dir = [lib stringByAppendingPathComponent:@"LatentClassic/Roll"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    return dir;
}

@interface LCFrame ()
- (id)initWithName:(NSString *)name info:(NSDictionary *)info;
- (NSString *)path:(NSString *)ext;
- (NSDictionary *)info;
@end

@implementation LCFrame {
    NSString *_dir;
}

- (id)initWithName:(NSString *)name info:(NSDictionary *)info {
    if ((self = [super init])) {
        _name = [name copy];
        _dir = rollDirectory();
        _date = info[@"date"] ?: [NSDate date];
        _stockID = [info[@"stock"] copy];
        _dateStamp = [info[@"stamp"] boolValue];
    }
    return self;
}

- (NSString *)path:(NSString *)ext { return [_dir stringByAppendingPathComponent:[_name stringByAppendingPathExtension:ext]]; }
- (NSDictionary *)info { return @{ @"date": self.date, @"stock": self.stockID ?: @"", @"stamp": @(self.dateStamp) }; }
- (NSData *)originalJPEG { return [NSData dataWithContentsOfFile:[self path:@"jpg"]]; }

- (UIImage *)thumbnail {
    NSString *thumbPath = [self path:@"thumb.jpg"];
    UIImage *cached = [UIImage imageWithContentsOfFile:thumbPath];
    if (cached) return cached;
    CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:[self path:@"jpg"]], NULL);
    if (!src) return nil;
    NSDictionary *opts = @{ (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                            (id)kCGImageSourceCreateThumbnailWithTransform: @YES,   // upright
                            (id)kCGImageSourceThumbnailMaxPixelSize: @240 };
    CGImageRef t = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opts);
    CFRelease(src);
    if (!t) return nil;
    UIImage *image = [UIImage imageWithCGImage:t];
    CGImageRelease(t);
    [UIImageJPEGRepresentation(image, 0.8) writeToFile:thumbPath atomically:YES];
    return image;
}

@end

@implementation LCRoll

+ (LCRoll *)shared {
    static LCRoll *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [[LCRoll alloc] init]; });
    return shared;
}

- (NSArray *)frames {
    NSString *dir = rollDirectory();
    NSMutableArray *frames = [NSMutableArray array];
    NSArray *files = [[[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL] sortedArrayUsingSelector:@selector(compare:)];
    for (NSString *file in [files reverseObjectEnumerator]) {
        if (![file hasSuffix:@".plist"]) continue;
        NSString *name = [file stringByDeletingPathExtension];
        NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:file]];
        [frames addObject:[[LCFrame alloc] initWithName:name info:info]];
    }
    return frames;
}

- (LCFrame *)addOriginal:(NSData *)jpeg stockID:(NSString *)stockID dateStamp:(BOOL)stamp {
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.dateFormat = @"yyyyMMdd-HHmmss-SSS";
    f.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
    NSDate *now = [NSDate date];
    LCFrame *frame = [[LCFrame alloc] initWithName:[f stringFromDate:now] info:@{ @"date": now, @"stock": stockID, @"stamp": @(stamp) }];
    [jpeg writeToFile:[frame path:@"jpg"] atomically:YES];
    [self saveFrame:frame];   // the plist last: a frame is listed only once its JPEG is on disk
    return frame;
}

- (void)saveFrame:(LCFrame *)frame { [[frame info] writeToFile:[frame path:@"plist"] atomically:YES]; }

- (void)deleteFrame:(LCFrame *)frame {
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *ext in @[@"plist", @"jpg", @"thumb.jpg"]) [fm removeItemAtPath:[frame path:ext] error:NULL];
}

@end
