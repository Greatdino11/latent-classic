#import "LCStockStrip.h"
#import "LCStock.h"
#import "LCLog.h"
#import <QuartzCore/QuartzCore.h>

static const CGFloat kChipWidth = 74, kGap = 6;

@implementation LCStockStrip {
    NSMutableArray *_chips;
}

- (id)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.showsHorizontalScrollIndicator = NO;
        self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
        _chips = [NSMutableArray array];
        NSArray *stocks = [LCStock all];
        CGFloat h = frame.size.height;
        for (NSUInteger i = 0; i < stocks.count; i++) {
            LCStock *stock = stocks[i];
            UIButton *chip = [UIButton buttonWithType:UIButtonTypeCustom];
            chip.frame = CGRectMake(kGap + i * (kChipWidth + kGap), 4, kChipWidth, h - 8);
            chip.tag = i;
            chip.layer.cornerRadius = 5;
            chip.layer.borderWidth = 1.5;
            chip.backgroundColor = [UIColor colorWithWhite:0.1 alpha:0.8];
            [chip addTarget:self action:@selector(tap:) forControlEvents:UIControlEventTouchUpInside];

            UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(0, 3, kChipWidth, 16)];
            label.text = stock.name;
            label.font = [UIFont boldSystemFontOfSize:12];
            label.textAlignment = NSTextAlignmentCenter;
            label.textColor = [UIColor whiteColor];
            label.backgroundColor = [UIColor clearColor];
            [chip addSubview:label];

            UILabel *iso = [[UILabel alloc] initWithFrame:CGRectMake(0, 17, kChipWidth, 12)];
            iso.text = [NSString stringWithFormat:@"ISO %ld", (long)stock.iso];
            iso.font = [UIFont systemFontOfSize:9];
            iso.textAlignment = NSTextAlignmentCenter;
            iso.textColor = [UIColor colorWithWhite:0.75 alpha:1];
            iso.backgroundColor = [UIColor clearColor];
            [chip addSubview:iso];

            CGFloat sw = (kChipWidth - 12) / stock.chartColors.count;
            for (NSUInteger c = 0; c < stock.chartColors.count; c++) {
                UIView *swatch = [[UIView alloc] initWithFrame:CGRectMake(6 + c * sw, h - 8 - 11, sw, 6)];
                swatch.backgroundColor = stock.chartColors[c];
                swatch.userInteractionEnabled = NO;
                [chip addSubview:swatch];
            }
            [self addSubview:chip];
            [_chips addObject:chip];
        }
        self.contentSize = CGSizeMake(kGap + stocks.count * (kChipWidth + kGap), h);
    }
    return self;
}

- (void)tap:(UIButton *)chip {
    self.selected = [LCStock all][chip.tag];
    if (self.onSelect) self.onSelect(self.selected);
}

- (void)setSelected:(LCStock *)selected {
    LCLog(@"strip %p selected %@", self, selected.stockID);
    _selected = selected;
    NSUInteger index = [[LCStock all] indexOfObject:selected];
    for (UIButton *chip in _chips) {
        BOOL on = (NSUInteger)chip.tag == index;
        chip.layer.borderColor = (on ? [UIColor colorWithRed:1 green:0.6 blue:0.2 alpha:1] : [UIColor colorWithWhite:1 alpha:0.15]).CGColor;
    }
    if (index != NSNotFound) {
        UIButton *chip = _chips[index];
        [self scrollRectToVisible:CGRectInset(chip.frame, -kChipWidth, 0) animated:YES];
    }
}

@end
