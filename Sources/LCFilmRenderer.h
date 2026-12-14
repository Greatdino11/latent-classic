#import <UIKit/UIKit.h>
#import <OpenGLES/ES2/gl.h>
#import <GLKit/GLKMath.h>
@class LCStock;

/// Prints a photo through a film stock on the GPU (OpenGL ES 2.0): the stock's 3D LUT, halation and bloom from
/// a small blurred highlight mask, vignette and grain. One renderer belongs to one EAGLContext, which must be current.
///
/// Coordinates: "frame position" p runs 0..1 across the finished picture, x right, y in the order rows are read
/// out. `texMatrix` maps p to the source texture's coordinates (identity for a still; a rotation for the camera feed).
@interface LCFilmRenderer : NSObject

- (id)initForPreview:(BOOL)preview;   // preview: cheaper grain for 30 fps
@property (nonatomic, strong) LCStock *stock;   // loads its LUT texture

/// Pass 1: threshold and blur the highlights into a small glow texture (about 1/8 of the frame).
- (void)buildGlowFromTexture:(GLuint)source sourceSize:(CGSize)sourceSize texMatrix:(GLKMatrix3)texMatrix
                   frameSize:(CGSize)frameSize;

/// Pass 2: draw rows [y0, y1) (0..1) of the print into the currently bound framebuffer, filling its viewport.
/// `flipY` = the framebuffer's top row is the first row (on-screen drawing).
- (void)drawPrintFromTexture:(GLuint)source texMatrix:(GLKMatrix3)texMatrix frameSize:(CGSize)frameSize
                       rowsFrom:(float)y0 to:(float)y1 flipY:(BOOL)flipY seed:(float)seed;

- (void)deleteGLObjects;
@end
