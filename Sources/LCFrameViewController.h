#import <UIKit/UIKit.h>
@class LCFrame;
/// One frame from the roll: preview it on any stock, print it to the Camera Roll, or throw the original away.
@interface LCFrameViewController : UIViewController
- (id)initWithFrame:(LCFrame *)frame;
@end
