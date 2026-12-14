#import <Foundation/Foundation.h>
/// Appends a line to Library/LatentClassic/debug.log (iOS 6 jailbreaks often have no syslog to read NSLog from).
void LCLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
