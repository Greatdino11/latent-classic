#import <UIKit/UIKit.h>
@class LCStock;

/// Develops a camera JPEG into a print on a background thread with its own OpenGL ES context.
/// Full-size 8 MP frames are drawn and read back in strips of rows, so the peak memory is the decoded photo plus
/// one output buffer (about 32 MB each) rather than several full-size copies.
@interface LCDeveloper : NSObject

+ (LCDeveloper *)shared;

/// maxSide 0 = full size. stampDate nil = no date stamp. Calls back on the main thread with a JPEG
/// (orientation and EXIF kept from the original), or nil.
- (void)developJPEG:(NSData *)jpeg stock:(LCStock *)stock stampDate:(NSDate *)stampDate maxSide:(NSInteger)maxSide
         completion:(void (^)(NSData *print))completion;

/// iOS kills an app that touches the GPU in the background, or is suspended while the GPU driver holds its
/// shader cache (0xdead10cc). pause waits for the GPU work in flight and holds back queued develops; resume
/// lets them run. Call from the app delegate's resign/become-active.
- (void)pause;
- (void)resume;

/// Saves a JPEG to the Camera Roll. Calls back on the main thread.
- (void)saveToCameraRoll:(NSData *)jpeg completion:(void (^)(BOOL ok))completion;
@end
