#import "LCDeveloper.h"
#import "LCFilmRenderer.h"
#import "LCStock.h"
#import "LCLog.h"
#import <OpenGLES/EAGL.h>
#import <ImageIO/ImageIO.h>
#import <MobileCoreServices/MobileCoreServices.h>
#import <AssetsLibrary/AssetsLibrary.h>

static const int kStripRows = 256;

@implementation LCDeveloper {
    dispatch_queue_t _queue;
    EAGLContext *_context;
    LCFilmRenderer *_renderer;
    ALAssetsLibrary *_library;
    GLint _maxTexture;
    BOOL _paused;
}

+ (LCDeveloper *)shared {
    static LCDeveloper *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [[LCDeveloper alloc] init]; });
    return shared;
}

- (id)init {
    if ((self = [super init])) {
        _queue = dispatch_queue_create("latent.develop", DISPATCH_QUEUE_SERIAL);
        _library = [[ALAssetsLibrary alloc] init];
    }
    return self;
}

- (void)setUpGL {
    if (_context) return;
    _context = [[EAGLContext alloc] initWithAPI:kEAGLRenderingAPIOpenGLES2];
    [EAGLContext setCurrentContext:_context];
    _renderer = [[LCFilmRenderer alloc] initForPreview:NO];
    glGetIntegerv(GL_MAX_TEXTURE_SIZE, &_maxTexture);
}

- (void)developJPEG:(NSData *)jpeg stock:(LCStock *)stock stampDate:(NSDate *)stampDate maxSide:(NSInteger)maxSide
         completion:(void (^)(NSData *))completion {
    // A develop in flight when the app leaves is finished by -pause, which needs the time this asks for.
    UIApplication *app = [UIApplication sharedApplication];
    __block UIBackgroundTaskIdentifier task = [app beginBackgroundTaskWithExpirationHandler:^{
        [app endBackgroundTask:task]; task = UIBackgroundTaskInvalid;
    }];
    dispatch_async(_queue, ^{
        NSData *print = nil;
        LCLog(@"develop start %@ max=%ld", stock.stockID, (long)maxSide);
        @autoreleasepool { print = [self develop:jpeg stock:stock stampDate:stampDate maxSide:maxSide]; }
        LCLog(@"develop end %@ -> %lu bytes", stock.stockID, (unsigned long)print.length);
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(print);
            if (task != UIBackgroundTaskInvalid) { [app endBackgroundTask:task]; task = UIBackgroundTaskInvalid; }
        });
    });
}

/// Decodes the JPEG (downscaled to maxSide, or to the largest texture the GPU takes) into RGBA bytes.
static CGImageRef decode(CGImageSourceRef src, NSInteger maxSide, GLint maxTexture) {
    NSDictionary *props = (__bridge_transfer NSDictionary *)CGImageSourceCopyPropertiesAtIndex(src, 0, NULL);
    NSInteger w = [props[(id)kCGImagePropertyPixelWidth] integerValue], h = [props[(id)kCGImagePropertyPixelHeight] integerValue];
    NSInteger limit = maxSide > 0 ? MIN(maxSide, maxTexture) : maxTexture;
    if (MAX(w, h) <= limit) return CGImageSourceCreateImageAtIndex(src, 0, NULL);
    // Thumbnail API without the transform option keeps the sensor orientation, like the full image.
    NSDictionary *opts = @{ (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                            (id)kCGImageSourceThumbnailMaxPixelSize: @(limit) };
    return CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opts);
}

- (NSData *)develop:(NSData *)jpeg stock:(LCStock *)stock stampDate:(NSDate *)stampDate maxSide:(NSInteger)maxSide {
    [self setUpGL];
    [EAGLContext setCurrentContext:_context];

    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)jpeg, NULL);
    if (!src) return nil;
    NSMutableDictionary *meta = [(__bridge_transfer NSDictionary *)CGImageSourceCopyPropertiesAtIndex(src, 0, NULL) mutableCopy];
    CGImageRef image = decode(src, maxSide, _maxTexture);
    CFRelease(src);
    if (!image) return nil;
    int W = (int)CGImageGetWidth(image), H = (int)CGImageGetHeight(image);

    // Upload the photo, then free the decoded bytes before allocating the output.
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    GLuint source;
    {
        void *bytes = malloc((size_t)W * H * 4);
        if (!bytes) { CGImageRelease(image); CGColorSpaceRelease(rgb); return nil; }
        CGContextRef ctx = CGBitmapContextCreate(bytes, W, H, 8, W * 4, rgb, kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big);
        CGContextDrawImage(ctx, CGRectMake(0, 0, W, H), image);
        CGContextRelease(ctx);
        CGImageRelease(image);
        glGenTextures(1, &source);
        glBindTexture(GL_TEXTURE_2D, source);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, W, H, 0, GL_RGBA, GL_UNSIGNED_BYTE, bytes);
        glFinish();
        free(bytes);
    }

    _renderer.stock = stock;
    CGSize size = CGSizeMake(W, H);
    [_renderer buildGlowFromTexture:source sourceSize:size texMatrix:GLKMatrix3Identity frameSize:size];

    // Print in strips of rows into a small framebuffer and read each strip straight into the output.
    uint8_t *out = malloc((size_t)W * H * 4);
    GLuint stripTex, stripFBO;
    glGenTextures(1, &stripTex);
    glBindTexture(GL_TEXTURE_2D, stripTex);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, W, kStripRows, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
    glGenFramebuffers(1, &stripFBO);
    glBindFramebuffer(GL_FRAMEBUFFER, stripFBO);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, stripTex, 0);
    BOOL ok = out && glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE;
    float seed = (float)(arc4random_uniform(1000));
    for (int y = 0; ok && y < H; y += kStripRows) {
        int rows = MIN(kStripRows, H - y);
        glBindFramebuffer(GL_FRAMEBUFFER, stripFBO);
        glViewport(0, 0, W, rows);
        [_renderer drawPrintFromTexture:source texMatrix:GLKMatrix3Identity frameSize:size
                               rowsFrom:(float)y / H to:(float)(y + rows) / H flipY:NO seed:seed];
        glReadPixels(0, 0, W, rows, GL_RGBA, GL_UNSIGNED_BYTE, out + (size_t)y * W * 4);
    }
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    glDeleteFramebuffers(1, &stripFBO);
    glDeleteTextures(1, &stripTex);
    glDeleteTextures(1, &source);
    glFinish();
    if (!ok) { free(out); CGColorSpaceRelease(rgb); return nil; }

    // Wrap the bytes as an image (row 0 = top, as decoded), stamp the date, encode.
    CGContextRef ctx = CGBitmapContextCreate(out, W, H, 8, W * 4, rgb, kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(rgb);
    int orientation = [meta[(id)kCGImagePropertyOrientation] intValue];
    if (stampDate) stamp(ctx, W, H, orientation, stampDate);
    CGImageRef printed = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    free(out);

    [meta removeObjectForKey:(id)kCGImagePropertyPixelWidth];
    [meta removeObjectForKey:(id)kCGImagePropertyPixelHeight];
    NSMutableDictionary *exif = [meta[(id)kCGImagePropertyExifDictionary] mutableCopy];
    [exif removeObjectForKey:(id)kCGImagePropertyExifPixelXDimension];
    [exif removeObjectForKey:(id)kCGImagePropertyExifPixelYDimension];
    if (exif) meta[(id)kCGImagePropertyExifDictionary] = exif;
    NSMutableDictionary *tiff = [meta[(id)kCGImagePropertyTIFFDictionary] mutableCopy] ?: [NSMutableDictionary dictionary];
    tiff[(id)kCGImagePropertyTIFFSoftware] = [NSString stringWithFormat:@"Latent Classic · %@", stock.displayName];
    meta[(id)kCGImagePropertyTIFFDictionary] = tiff;
    meta[(id)kCGImageDestinationLossyCompressionQuality] = @0.92;

    NSMutableData *result = [NSMutableData data];
    CGImageDestinationRef dest = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)result, kUTTypeJPEG, 1, NULL);
    CGImageDestinationAddImage(dest, printed, (__bridge CFDictionaryRef)meta);
    BOOL done = CGImageDestinationFinalize(dest);
    CFRelease(dest);
    CGImageRelease(printed);
    return done ? result : nil;
}

/// The orange date stamp of a 90s compact, bottom right of the picture as it is viewed.
static void stamp(CGContextRef ctx, int W, int H, int orientation, NSDate *date) {
    // Map "display" coordinates (y down, as UIKit draws) onto the sensor-oriented bitmap (y up).
    BOOL sideways = orientation == 5 || orientation == 6 || orientation == 7 || orientation == 8;
    CGFloat dw = sideways ? H : W, dh = sideways ? W : H;
    CGAffineTransform toRaw;   // display (y up) -> raw (y up)
    switch (orientation) {
        case 3: case 4: toRaw = CGAffineTransformMake(-1, 0, 0, -1, W, H); break;
        case 6: case 7: toRaw = CGAffineTransformMake(0, 1, -1, 0, W, 0); break;
        case 8: case 5: toRaw = CGAffineTransformMake(0, -1, 1, 0, 0, H); break;
        default: toRaw = CGAffineTransformIdentity;
    }
    CGAffineTransform flip = CGAffineTransformMake(1, 0, 0, -1, 0, dh);   // y down -> y up
    CGContextSaveGState(ctx);
    CGContextConcatCTM(ctx, CGAffineTransformConcat(flip, toRaw));

    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.dateFormat = @"''yy MM dd";
    NSString *text = [f stringFromDate:date];
    CGFloat shortSide = MIN(dw, dh);
    UIFont *font = [UIFont fontWithName:@"DBLCDTempBlack" size:shortSide * 0.045] ?: [UIFont boldSystemFontOfSize:shortSide * 0.04];
    CGSize ts = [text sizeWithFont:font];
    CGPoint at = CGPointMake(dw - ts.width - shortSide * 0.07, dh - ts.height - shortSide * 0.06);

    UIGraphicsPushContext(ctx);
    UIColor *orange = [UIColor colorWithRed:1.0 green:0.56 blue:0.16 alpha:0.92];
    CGContextSetShadowWithColor(ctx, CGSizeZero, shortSide * 0.008, [UIColor colorWithRed:1 green:0.35 blue:0.05 alpha:0.9].CGColor);
    [orange set];
    [text drawAtPoint:at withFont:font];
    CGContextSetShadowWithColor(ctx, CGSizeZero, 0, NULL);
    [[UIColor colorWithRed:1.0 green:0.78 blue:0.45 alpha:0.55] set];   // hot core of the LED
    [text drawAtPoint:at withFont:font];
    UIGraphicsPopContext();
    CGContextRestoreGState(ctx);
}

- (void)pause {
    if (_paused) return;
    _paused = YES;
    dispatch_sync(_queue, ^{                 // waits for the develop in flight, if any
        if (self->_context) { [EAGLContext setCurrentContext:self->_context]; glFinish(); [EAGLContext setCurrentContext:nil]; }
    });
    dispatch_suspend(_queue);                 // queued develops wait for -resume
    LCLog(@"developer paused");
}

- (void)resume {
    if (!_paused) return;
    _paused = NO;
    dispatch_resume(_queue);
    LCLog(@"developer resumed");
}

- (void)saveToCameraRoll:(NSData *)jpeg completion:(void (^)(BOOL))completion {
    [_library writeImageDataToSavedPhotosAlbum:jpeg metadata:nil completionBlock:^(NSURL *url, NSError *error) {
        if (error) NSLog(@"Latent: saving to Camera Roll failed: %@", error);
        dispatch_async(dispatch_get_main_queue(), ^{ completion(error == nil); });
    }];
}

@end
