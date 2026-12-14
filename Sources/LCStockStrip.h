#import <UIKit/UIKit.h>
@class LCStock;

/// A horizontal strip of film-stock chips: name, ISO and a little colour chart of how the stock prints.
@interface LCStockStrip : UIScrollView
@property (nonatomic, strong) LCStock *selected;
@property (nonatomic, copy) void (^onSelect)(LCStock *stock);
@end
