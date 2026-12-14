#import <UIKit/UIKit.h>

/// One frame on the roll: the camera's original JPEG, kept in the app so it can be developed again.
@interface LCFrame : NSObject
@property (nonatomic, readonly) NSString *name;        // file stem, e.g. 20261214-153012-123
@property (nonatomic, readonly) NSDate *date;
@property (nonatomic, copy) NSString *stockID;         // the stock it was last printed on
@property (nonatomic) BOOL dateStamp;
- (NSData *)originalJPEG;
- (UIImage *)thumbnail;                                 // small, cached on disk
@end

@interface LCRoll : NSObject
+ (LCRoll *)shared;
- (NSArray *)frames;                                     // newest first
- (LCFrame *)addOriginal:(NSData *)jpeg stockID:(NSString *)stockID dateStamp:(BOOL)stamp;
- (void)saveFrame:(LCFrame *)frame;                      // after changing its stock
- (void)deleteFrame:(LCFrame *)frame;
@end
