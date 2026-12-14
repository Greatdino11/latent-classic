#import <UIKit/UIKit.h>

/// One film stock, baked on the Mac from Latent's FilmStock.swift (see Tools/bake).
@interface LCStock : NSObject
@property (nonatomic, readonly) NSString *stockID, *name, *blurb;
@property (nonatomic, readonly) NSInteger iso;
@property (nonatomic, readonly) BOOL mono;
@property (nonatomic, readonly) float exposureBias, grain, grainSize, halation, bloom, vignette;
@property (nonatomic, readonly) float halationR, halationG, halationB;
@property (nonatomic, readonly) NSArray *chartColors;   // UIColors: how skin, sky, foliage, red, yellow print

+ (NSArray *)all;
+ (LCStock *)withID:(NSString *)stockID;   // falls back to the first stock
- (NSData *)lutData;                       // 1024x32 RGBA8, blue slices side by side
- (NSString *)displayName;                 // "Honey 200"
@end
