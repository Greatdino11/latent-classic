// Runs the app's own printing code (LCDeveloper, LCFilmRenderer, LCStock) in the iOS Simulator, without the app.
//
//   simprint check                                    compare prints with what the film tables say they should be
//   simprint <photo.jpg> <out folder> [max side]      print a photo on every stock
//
// Built and started by `make test` and `make prints`.
#import <UIKit/UIKit.h>
#import <ImageIO/ImageIO.h>
#import <MobileCoreServices/MobileCoreServices.h>
#import "LCDeveloper.h"
#import "LCStock.h"

static int failures = 0, checks = 0;
static void expect(BOOL ok, NSString *what) {
    checks++;
    if (!ok) { failures++; printf("FAIL  %s\n", what.UTF8String); }
}

/// Develops and waits. The app gets its answer on the main queue, so the main run loop has to turn meanwhile.
static NSData *print(NSData *jpeg, LCStock *stock, NSDate *stamp, NSInteger maxSide) {
    __block NSData *result; __block BOOL done = NO;
    [[LCDeveloper shared] developJPEG:jpeg stock:stock stampDate:stamp maxSide:maxSide completion:^(NSData *p) { result = p; done = YES; }];
    while (!done) [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.002]];
    return result;
}

#pragma mark - Pixels

typedef struct { int w, h; uint8_t *px; } Pixels;

static Pixels pixels(NSData *jpeg) {
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)jpeg, NULL);
    CGImageRef image = CGImageSourceCreateImageAtIndex(src, 0, NULL);
    Pixels p = { (int)CGImageGetWidth(image), (int)CGImageGetHeight(image), NULL };
    p.px = malloc((size_t)p.w * p.h * 4);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(p.px, p.w, p.h, 8, p.w * 4, rgb, kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big);
    CGContextDrawImage(ctx, CGRectMake(0, 0, p.w, p.h), image);
    CGContextRelease(ctx); CGColorSpaceRelease(rgb); CGImageRelease(image); CFRelease(src);
    return p;
}

/// Average colour (0-255) of a block of pixels: grain has no bias, so it averages out.
static void average(Pixels p, int x, int y, int w, int h, double out[3]) {
    double sum[3] = { 0, 0, 0 };
    for (int j = y; j < y + h; j++) for (int i = x; i < x + w; i++) for (int c = 0; c < 3; c++) sum[c] += p.px[(j * p.w + i) * 4 + c];
    for (int c = 0; c < 3; c++) out[c] = sum[c] / ((double)w * h);
}

/// A JPEG whose colour at each row comes from `rowColor`, optionally with a camera's orientation tag.
static NSData *makeJPEG(int w, int h, int orientation, void (^rowColor)(int y, uint8_t rgb[3])) {
    uint8_t *px = malloc((size_t)w * h * 4);
    for (int y = 0; y < h; y++) {
        uint8_t c[3]; rowColor(y, c);
        for (int x = 0; x < w; x++) { uint8_t *p = px + ((size_t)y * w + x) * 4; p[0] = c[0]; p[1] = c[1]; p[2] = c[2]; p[3] = 255; }
    }
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(px, w, h, 8, w * 4, rgb, kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big);
    CGImageRef image = CGBitmapContextCreateImage(ctx);
    NSMutableData *data = [NSMutableData data];
    CGImageDestinationRef dest = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)data, kUTTypeJPEG, 1, NULL);
    CGImageDestinationAddImage(dest, image, (__bridge CFDictionaryRef)@{ (id)kCGImageDestinationLossyCompressionQuality: @1.0,
                                                                         (id)kCGImagePropertyOrientation: @(orientation) });
    CGImageDestinationFinalize(dest);
    CFRelease(dest); CGImageRelease(image); CGContextRelease(ctx); CGColorSpaceRelease(rgb); free(px);
    return data;
}

#pragma mark - What a print should be, worked out on the CPU straight from the stock's table

static void expected(LCStock *s, const double in[3], double out[3]) {
    const uint8_t *t = s.lutData.bytes;   // 32 blue slices side by side: texel (r + b*32, g)
    double f[3]; int i0[3], i1[3];
    for (int c = 0; c < 3; c++) { double v = in[c] / 255 * 31; i0[c] = (int)floor(v); i1[c] = MIN(i0[c] + 1, 31); f[c] = v - i0[c]; }
    double luma = 0, linear[3];
    for (int c = 0; c < 3; c++) {
        double v = 0;
        for (int k = 0; k < 8; k++) {
            int r = k & 1 ? i1[0] : i0[0], g = k & 2 ? i1[1] : i0[1], b = k & 4 ? i1[2] : i0[2];
            v += (k & 1 ? f[0] : 1 - f[0]) * (k & 2 ? f[1] : 1 - f[1]) * (k & 4 ? f[2] : 1 - f[2]) * t[(g * 1024 + b * 32 + r) * 4 + c];
        }
        linear[c] = (v / 255) * (v / 255);
        luma += (double[]){ 0.2126, 0.7152, 0.0722 }[c] * (in[c] / 255) * (in[c] / 255);
    }
    double glow = MAX(0, MIN(1, luma * pow(2, s.exposureBias) / 0.62 - 1));   // highlights light up the film around them
    double tint[3] = { s.halationR, s.halationG, s.halationB };
    for (int c = 0; c < 3; c++) out[c] = 255 * MIN(1, sqrt(linear[c] + glow * (tint[c] * s.halation * 0.5 + s.bloom * 0.3)));
}

static int check(void) {
    NSArray *stocks = [LCStock all];
    expect(stocks.count == 24, [NSString stringWithFormat:@"24 stocks, found %lu", (unsigned long)stocks.count]);
    double worst = 0;

    // 1. Flat colours, from shadow to a highlight that glows, on every stock.
    const uint8_t colours[][3] = { { 60, 60, 60 }, { 128, 128, 128 }, { 222, 222, 222 }, { 200, 90, 70 }, { 80, 140, 70 }, { 70, 110, 190 }, { 215, 170, 140 } };
    for (size_t k = 0; k < sizeof colours / sizeof *colours; k++) {
        const uint8_t *want = colours[k];
        NSData *flat = makeJPEG(480, 360, 1, ^(int y, uint8_t rgb[3]) { memcpy(rgb, want, 3); });
        Pixels in = pixels(flat); double source[3]; average(in, 0, 0, in.w, in.h, source); free(in.px);
        for (LCStock *s in stocks) {
            Pixels p = pixels(print(flat, s, nil, 0));
            double got[3], should[3];
            average(p, 180, 120, 120, 120, got);   // the middle, where the vignette is zero
            expected(s, source, should);
            for (int c = 0; c < 3; c++) {
                // Next to pure white, grain can only darken, so the average sits a little below the table.
                double off = should[c] > 245 && got[c] < should[c] ? MAX(0, 245 - got[c]) : fabs(got[c] - should[c]);
                worst = MAX(worst, off);
                expect(off < 4, [NSString stringWithFormat:@"%@ on (%d %d %d), channel %d: printed %.1f, table says %.1f",
                                 s.name, want[0], want[1], want[2], c, got[c], should[c]]);
            }
            free(p.px);
        }
    }
    printf("flat colours: largest difference from the film tables %.1f of 255\n", worst);

    // 2. A full 8 MP frame is printed in strips of 256 rows. Every strip has to land in its place, without a
    //    seam. The test picture rises and falls every 300 rows, so a strip that is a few rows off shows clearly.
    int W = 3264, H = 2448;
    NSData *ramp = makeJPEG(W, H, 6, ^(int y, uint8_t rgb[3]) { rgb[0] = rgb[1] = rgb[2] = 40 + abs(y % 300 - 150) * 14 / 15; });
    LCStock *s = [LCStock withID:@"clear"];
    NSData *jpeg = print(ramp, s, nil, 0);
    Pixels p = pixels(jpeg), in = pixels(ramp);
    expect(p.w == W && p.h == H, [NSString stringWithFormat:@"full size kept: %d x %d", p.w, p.h]);
    double seam = 0;
    for (int y = 640; y < 1800 && p.w == W && p.h == H; y += 4) {
        double got[3], source[3], should[3];
        average(p, W / 2 - 300, y, 600, 4, got); average(in, W / 2 - 300, y, 600, 4, source); expected(s, source, should);
        seam = MAX(seam, fabs(got[1] - should[1]));
    }
    expect(seam < 2, [NSString stringWithFormat:@"strips line up: worst row is off by %.1f", seam]);
    printf("8 MP print: worst row differs by %.1f of 255\n", seam);
    free(p.px); free(in.px);

    // 3. The camera's orientation survives, and the print says which film it is on.
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)jpeg, NULL);
    NSDictionary *meta = (__bridge_transfer NSDictionary *)CGImageSourceCopyPropertiesAtIndex(src, 0, NULL);
    CFRelease(src);
    expect([meta[(id)kCGImagePropertyOrientation] intValue] == 6, @"orientation kept");
    NSString *software = meta[(id)kCGImagePropertyTIFFDictionary][(id)kCGImagePropertyTIFFSoftware];
    expect([software hasSuffix:s.displayName], [NSString stringWithFormat:@"film named in the metadata: %@", software]);

    printf("%d checks, %d failed\n", checks, failures);
    return failures ? 1 : 0;
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IOLBF, 0);
        if (argc == 2 && !strcmp(argv[1], "check")) return check();
        if (argc < 3) { fprintf(stderr, "usage: simprint check | simprint <photo.jpg> <out folder> [max side]\n"); return 2; }
        NSData *photo = [NSData dataWithContentsOfFile:@(argv[1])];
        NSString *out = @(argv[2]);
        if (!photo) { fprintf(stderr, "can't read %s\n", argv[1]); return 1; }
        [[NSFileManager defaultManager] createDirectoryAtPath:out withIntermediateDirectories:YES attributes:nil error:NULL];
        for (LCStock *s in [LCStock all]) {
            NSData *p = print(photo, s, nil, argc > 3 ? atoi(argv[3]) : 0);
            if (![p writeToFile:[out stringByAppendingPathComponent:[s.stockID stringByAppendingString:@".jpg"]] atomically:YES]) return 1;
        }
        printf("printed on %lu stocks\n", (unsigned long)[LCStock all].count);
    }
    return 0;
}
