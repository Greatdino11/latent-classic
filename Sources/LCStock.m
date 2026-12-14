#import "LCStock.h"

@implementation LCStock

- (id)initWithDictionary:(NSDictionary *)d {
    if ((self = [super init])) {
        _stockID = [d[@"id"] copy]; _name = [d[@"name"] copy]; _blurb = [d[@"blurb"] copy];
        _iso = [d[@"iso"] integerValue]; _mono = [d[@"mono"] boolValue];
        _exposureBias = [d[@"exposureBias"] floatValue]; _grain = [d[@"grain"] floatValue]; _grainSize = [d[@"grainSize"] floatValue];
        _halation = [d[@"halation"] floatValue]; _bloom = [d[@"bloom"] floatValue]; _vignette = [d[@"vignette"] floatValue];
        NSArray *t = d[@"halationTint"];
        _halationR = [t[0] floatValue]; _halationG = [t[1] floatValue]; _halationB = [t[2] floatValue];
        NSMutableArray *colors = [NSMutableArray array];
        for (NSArray *c in d[@"chart"])
            [colors addObject:[UIColor colorWithRed:[c[0] floatValue] green:[c[1] floatValue] blue:[c[2] floatValue] alpha:1]];
        _chartColors = colors;
    }
    return self;
}

+ (NSArray *)all {
    static NSArray *all;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *path = [[NSBundle mainBundle] pathForResource:@"Stocks" ofType:@"plist"];
        NSMutableArray *list = [NSMutableArray array];
        for (NSDictionary *d in [NSArray arrayWithContentsOfFile:path]) [list addObject:[[LCStock alloc] initWithDictionary:d]];
        all = list;
    });
    return all;
}

+ (LCStock *)withID:(NSString *)stockID {
    for (LCStock *s in [self all]) if ([s.stockID isEqualToString:stockID]) return s;
    NSArray *a = [self all]; return a.count ? a[0] : nil;
}

- (NSData *)lutData {
    NSString *path = [[NSBundle mainBundle] pathForResource:self.stockID ofType:@"lut" inDirectory:@"LUTs"];
    return [NSData dataWithContentsOfFile:path];
}

- (NSString *)displayName { return [NSString stringWithFormat:@"%@ %ld", self.name, (long)self.iso]; }

@end
