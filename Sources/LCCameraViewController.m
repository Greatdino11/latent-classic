#import "LCCameraViewController.h"
#import "LCFilmRenderer.h"
#import "LCStock.h"
#import "LCStockStrip.h"
#import "LCDeveloper.h"
#import "LCRoll.h"
#import "LCRollViewController.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreVideo/CVOpenGLESTextureCache.h>
#import <GLKit/GLKit.h>
#import <OpenGLES/ES2/glext.h>
#import <QuartzCore/QuartzCore.h>

static NSString *const kStockKey = @"stock", *const kStampKey = @"dateStamp";

@interface LCCameraViewController () <AVCaptureVideoDataOutputSampleBufferDelegate, GLKViewDelegate>
@end

@implementation LCCameraViewController {
    AVCaptureSession *_session;
    AVCaptureDeviceInput *_input;
    AVCaptureStillImageOutput *_still;
    AVCaptureVideoDataOutput *_video;

    EAGLContext *_context;
    GLKView *_preview;
    LCFilmRenderer *_renderer;
    CVOpenGLESTextureCacheRef _textureCache;
    CVOpenGLESTextureRef _frameTexture;
    CGSize _frameSize;   // camera feed, as delivered (landscape)
    float _seed;

    LCStockStrip *_strip;
    UIButton *_shutter, *_flip, *_rollButton, *_stampButton;
    UILabel *_stockLabel, *_toast, *_stampPreview;
    UIView *_focusRing, *_blink;
    BOOL _front, _busy;
    int _developing;
}

- (BOOL)prefersStatusBarHidden { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
- (BOOL)shouldAutorotateToInterfaceOrientation:(UIInterfaceOrientation)o { return o == UIInterfaceOrientationPortrait; }

#pragma mark - Layout

- (void)loadView {
    CGRect screen = [UIScreen mainScreen].bounds;   // 320 x 480 on the 4S
    UIView *root = [[UIView alloc] initWithFrame:screen];
    root.backgroundColor = [UIColor blackColor];
    self.view = root;

    CGFloat w = screen.size.width;
    CGFloat previewH = floor(w * 4 / 3);                 // the sensor's 3:4, full width
    CGFloat barH = screen.size.height - previewH;

    _context = [[EAGLContext alloc] initWithAPI:kEAGLRenderingAPIOpenGLES2];
    _preview = [[GLKView alloc] initWithFrame:CGRectMake(0, 0, w, previewH) context:_context];
    _preview.delegate = self;
    _preview.enableSetNeedsDisplay = NO;
    _preview.drawableDepthFormat = GLKViewDrawableDepthFormatNone;
    [root addSubview:_preview];
    [_preview addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapToFocus:)]];

    [EAGLContext setCurrentContext:_context];
    _renderer = [[LCFilmRenderer alloc] initForPreview:YES];
    CVOpenGLESTextureCacheCreate(kCFAllocatorDefault, NULL, _context, NULL, &_textureCache);

    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    LCStock *stock = [LCStock withID:[d stringForKey:kStockKey]];
    _renderer.stock = stock;

    // Stock strip along the bottom of the viewfinder.
    _strip = [[LCStockStrip alloc] initWithFrame:CGRectMake(0, previewH - 52, w, 52)];
    __weak LCCameraViewController *weakSelf = self;
    _strip.onSelect = ^(LCStock *s) { [weakSelf choose:s]; };
    [root addSubview:_strip];

    _stockLabel = [self label:CGRectMake(0, 8, w, 18) size:13];
    [root addSubview:_stockLabel];

    _stampButton = [self button:@"DATE" frame:CGRectMake(8, 6, 52, 24) action:@selector(toggleStamp)];
    [root addSubview:_stampButton];
    _stampPreview = [[UILabel alloc] initWithFrame:CGRectMake(w - 120, previewH - 52 - 30, 110, 22)];
    _stampPreview.font = [UIFont fontWithName:@"DBLCDTempBlack" size:15] ?: [UIFont boldSystemFontOfSize:14];
    _stampPreview.textColor = [UIColor colorWithRed:1 green:0.56 blue:0.16 alpha:0.95];
    _stampPreview.textAlignment = NSTextAlignmentRight;
    _stampPreview.backgroundColor = [UIColor clearColor];
    _stampPreview.layer.shadowColor = [UIColor orangeColor].CGColor;
    _stampPreview.layer.shadowRadius = 3; _stampPreview.layer.shadowOpacity = 0.8; _stampPreview.layer.shadowOffset = CGSizeZero;
    [root addSubview:_stampPreview];

    _focusRing = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 64, 64)];
    _focusRing.layer.borderColor = [UIColor colorWithRed:1 green:0.6 blue:0.2 alpha:1].CGColor;
    _focusRing.layer.borderWidth = 1.5; _focusRing.alpha = 0; _focusRing.userInteractionEnabled = NO;
    [root addSubview:_focusRing];

    _blink = [[UIView alloc] initWithFrame:_preview.frame];
    _blink.backgroundColor = [UIColor blackColor]; _blink.alpha = 0; _blink.userInteractionEnabled = NO;
    [root addSubview:_blink];

    // Bottom bar: roll, shutter, flip.
    CGFloat cy = previewH + barH / 2, s = MIN(62, barH - 6);
    _shutter = [UIButton buttonWithType:UIButtonTypeCustom];
    _shutter.frame = CGRectMake(0, 0, s, s);
    _shutter.center = CGPointMake(w / 2, cy);
    _shutter.backgroundColor = [UIColor colorWithWhite:0.94 alpha:1];
    _shutter.layer.cornerRadius = s / 2;
    _shutter.layer.borderColor = [UIColor colorWithWhite:0.45 alpha:1].CGColor;
    _shutter.layer.borderWidth = 3;
    [_shutter addTarget:self action:@selector(shoot) forControlEvents:UIControlEventTouchUpInside];
    [root addSubview:_shutter];

    _rollButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _rollButton.frame = CGRectMake(14, cy - 20, 40, 40);
    _rollButton.layer.cornerRadius = 4; _rollButton.layer.borderWidth = 1;
    _rollButton.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.4].CGColor;
    _rollButton.clipsToBounds = YES;
    _rollButton.imageView.contentMode = UIViewContentModeScaleAspectFill;
    [_rollButton setTitle:@"ROLL" forState:UIControlStateNormal];
    _rollButton.titleLabel.font = [UIFont boldSystemFontOfSize:10];
    [_rollButton addTarget:self action:@selector(openRoll) forControlEvents:UIControlEventTouchUpInside];
    [root addSubview:_rollButton];

    _flip = [self button:@"FLIP" frame:CGRectMake(w - 14 - 52, cy - 14, 52, 28) action:@selector(flipCamera)];
    [root addSubview:_flip];

    _toast = [self label:CGRectMake(40, previewH / 2 - 16, w - 80, 32) size:14];
    _toast.backgroundColor = [UIColor colorWithWhite:0 alpha:0.65];
    _toast.layer.cornerRadius = 6; _toast.alpha = 0;
    [root addSubview:_toast];

    [self showStock:stock];
    [self updateStampButton];
    [self updateRollButton];
}

- (UILabel *)label:(CGRect)frame size:(CGFloat)size {
    UILabel *l = [[UILabel alloc] initWithFrame:frame];
    l.font = [UIFont boldSystemFontOfSize:size];
    l.textColor = [UIColor whiteColor];
    l.textAlignment = NSTextAlignmentCenter;
    l.backgroundColor = [UIColor clearColor];
    l.shadowColor = [UIColor blackColor]; l.shadowOffset = CGSizeMake(0, 1);
    l.userInteractionEnabled = NO;
    return l;
}

- (UIButton *)button:(NSString *)title frame:(CGRect)frame action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = frame;
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    b.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
    b.layer.cornerRadius = 5; b.layer.borderWidth = 1;
    b.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.35].CGColor;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(pauseGL) name:@"LCPauseGL" object:nil];
    [nc addObserver:self selector:@selector(resumeGL) name:@"LCResumeGL" object:nil];
}

/// Leaving the app: stop the feed and let the GPU finish before iOS suspends us.
- (void)pauseGL {
    _busy = YES;
    [_session stopRunning];
    [EAGLContext setCurrentContext:_context];
    glFinish();
    if (_frameTexture) { CFRelease(_frameTexture); _frameTexture = NULL; }
    CVOpenGLESTextureCacheFlush(_textureCache, 0);
    glFinish();
    [EAGLContext setCurrentContext:nil];
}

- (void)resumeGL {
    _busy = NO;
    if (self.view.window && !self.presentedViewController) [_session startRunning];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self updateRollButton];
    [[UIDevice currentDevice] beginGeneratingDeviceOrientationNotifications];
    if (!_session) [self setUpCamera];
    if (!_session.running) [_session startRunning];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [_session stopRunning];
}

#pragma mark - Camera

- (AVCaptureDevice *)device:(BOOL)front {
    AVCaptureDevicePosition want = front ? AVCaptureDevicePositionFront : AVCaptureDevicePositionBack;
    for (AVCaptureDevice *d in [AVCaptureDevice devicesWithMediaType:AVMediaTypeVideo]) if (d.position == want) return d;
    return [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
}

- (void)setUpCamera {
    _session = [[AVCaptureSession alloc] init];
    _session.sessionPreset = AVCaptureSessionPresetPhoto;   // 8 MP stills; the feed comes at preview size
    _input = [AVCaptureDeviceInput deviceInputWithDevice:[self device:NO] error:NULL];
    if (_input && [_session canAddInput:_input]) [_session addInput:_input];

    _still = [[AVCaptureStillImageOutput alloc] init];
    _still.outputSettings = @{ AVVideoCodecKey: AVVideoCodecJPEG };
    if ([_session canAddOutput:_still]) [_session addOutput:_still];

    _video = [[AVCaptureVideoDataOutput alloc] init];
    _video.alwaysDiscardsLateVideoFrames = YES;
    _video.videoSettings = @{ (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA) };
    [_video setSampleBufferDelegate:self queue:dispatch_get_main_queue()];
    if ([_session canAddOutput:_video]) [_session addOutput:_video];
    [self configureDevice:_input.device];
}

- (void)configureDevice:(AVCaptureDevice *)d {
    if (![d lockForConfiguration:NULL]) return;
    if ([d isFocusModeSupported:AVCaptureFocusModeContinuousAutoFocus]) d.focusMode = AVCaptureFocusModeContinuousAutoFocus;
    if ([d isExposureModeSupported:AVCaptureExposureModeContinuousAutoExposure]) d.exposureMode = AVCaptureExposureModeContinuousAutoExposure;
    if ([d isWhiteBalanceModeSupported:AVCaptureWhiteBalanceModeContinuousAutoWhiteBalance])
        d.whiteBalanceMode = AVCaptureWhiteBalanceModeContinuousAutoWhiteBalance;
    if (d.hasFlash && [d isFlashModeSupported:AVCaptureFlashModeOff]) d.flashMode = AVCaptureFlashModeOff;
    [d unlockForConfiguration];
}

- (void)flipCamera {
    AVCaptureDeviceInput *input = [AVCaptureDeviceInput deviceInputWithDevice:[self device:!_front] error:NULL];
    if (!input) return;
    [_session beginConfiguration];
    [_session removeInput:_input];
    if ([_session canAddInput:input]) { [_session addInput:input]; _input = input; _front = !_front; }
    else [_session addInput:_input];
    [_session commitConfiguration];
    [self configureDevice:_input.device];
}

/// Screen point (0..1, portrait) -> the camera's point of interest (0..1 in the landscape sensor frame).
- (CGPoint)sensorPoint:(CGPoint)p { return CGPointMake(p.y, _front ? p.x : 1 - p.x); }

- (void)tapToFocus:(UITapGestureRecognizer *)tap {
    CGPoint at = [tap locationInView:_preview];
    CGPoint poi = [self sensorPoint:CGPointMake(at.x / _preview.bounds.size.width, at.y / _preview.bounds.size.height)];
    AVCaptureDevice *d = _input.device;
    if ([d lockForConfiguration:NULL]) {
        if (d.focusPointOfInterestSupported && [d isFocusModeSupported:AVCaptureFocusModeAutoFocus]) {
            d.focusPointOfInterest = poi; d.focusMode = AVCaptureFocusModeAutoFocus;
        }
        if (d.exposurePointOfInterestSupported && [d isExposureModeSupported:AVCaptureExposureModeContinuousAutoExposure]) {
            d.exposurePointOfInterest = poi; d.exposureMode = AVCaptureExposureModeContinuousAutoExposure;
        }
        [d unlockForConfiguration];
    }
    _focusRing.center = [_preview convertPoint:at toView:self.view];
    _focusRing.transform = CGAffineTransformMakeScale(1.4, 1.4);
    _focusRing.alpha = 1;
    [UIView animateWithDuration:0.2 animations:^{ self->_focusRing.transform = CGAffineTransformIdentity; }
                     completion:^(BOOL f) {
        [UIView animateWithDuration:0.4 delay:0.8 options:0 animations:^{ self->_focusRing.alpha = 0; } completion:nil];
    }];
}

#pragma mark - Live view

- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)sampleBuffer
       fromConnection:(AVCaptureConnection *)connection {
    if (_busy || [UIApplication sharedApplication].applicationState != UIApplicationStateActive) return;
    CVImageBufferRef pixels = CMSampleBufferGetImageBuffer(sampleBuffer);
    int w = (int)CVPixelBufferGetWidth(pixels), h = (int)CVPixelBufferGetHeight(pixels);
    [EAGLContext setCurrentContext:_context];
    if (_frameTexture) { CFRelease(_frameTexture); _frameTexture = NULL; }
    CVOpenGLESTextureCacheFlush(_textureCache, 0);
    CVReturn err = CVOpenGLESTextureCacheCreateTextureFromImage(kCFAllocatorDefault, _textureCache, pixels, NULL,
                        GL_TEXTURE_2D, GL_RGBA, w, h, GL_BGRA_EXT, GL_UNSIGNED_BYTE, 0, &_frameTexture);
    if (err) return;
    glBindTexture(CVOpenGLESTextureGetTarget(_frameTexture), CVOpenGLESTextureGetName(_frameTexture));
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    _frameSize = CGSizeMake(w, h);
    [_preview display];
}

/// Frame position (portrait, x right, y down) -> camera texture (landscape, as the sensor delivers it).
- (GLKMatrix3)feedMatrix {
    // tex.s = p.y; tex.t = 1 - p.x (back) or p.x (front, mirrored like a mirror). Column-major.
    return _front ? GLKMatrix3Make(0, 1, 0,  1, 0, 0,  0, 0, 1)
                  : GLKMatrix3Make(0, -1, 0,  1, 0, 0,  0, 1, 1);
}

- (void)glkView:(GLKView *)view drawInRect:(CGRect)rect {
    if (!_frameTexture) { glClearColor(0, 0, 0, 1); glClear(GL_COLOR_BUFFER_BIT); return; }
    GLuint tex = CVOpenGLESTextureGetName(_frameTexture);
    CGSize portrait = CGSizeMake(_frameSize.height, _frameSize.width);
    [_renderer buildGlowFromTexture:tex sourceSize:_frameSize texMatrix:[self feedMatrix] frameSize:portrait];
    [view bindDrawable];
    _seed = fmodf(_seed + 7.31f, 997.0f);   // fresh grain every frame, like the real thing
    [_renderer drawPrintFromTexture:tex texMatrix:[self feedMatrix] frameSize:portrait rowsFrom:0 to:1 flipY:YES seed:_seed];
}

#pragma mark - Controls

- (void)choose:(LCStock *)stock {
    [EAGLContext setCurrentContext:_context];
    _renderer.stock = stock;
    [[NSUserDefaults standardUserDefaults] setObject:stock.stockID forKey:kStockKey];
    [self showStock:stock];
}

- (void)showStock:(LCStock *)stock {
    _strip.selected = stock;
    _stockLabel.text = [stock.displayName uppercaseString];
}

- (BOOL)stampOn { return [[NSUserDefaults standardUserDefaults] boolForKey:kStampKey]; }

- (void)toggleStamp {
    [[NSUserDefaults standardUserDefaults] setBool:![self stampOn] forKey:kStampKey];
    [self updateStampButton];
}

- (void)updateStampButton {
    BOOL on = [self stampOn];
    [_stampButton setTitleColor:on ? [UIColor colorWithRed:1 green:0.6 blue:0.2 alpha:1] : [UIColor whiteColor] forState:UIControlStateNormal];
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.dateFormat = @"''yy MM dd";
    _stampPreview.text = [f stringFromDate:[NSDate date]];
    _stampPreview.hidden = !on;
}

- (void)updateRollButton {
    NSArray *frames = [[LCRoll shared] frames];
    UIImage *thumb = frames.count ? [frames[0] thumbnail] : nil;
    [_rollButton setImage:thumb forState:UIControlStateNormal];
    [_rollButton setTitle:thumb ? nil : @"ROLL" forState:UIControlStateNormal];
}

- (void)toast:(NSString *)text {
    _toast.text = text;
    [UIView animateWithDuration:0.15 animations:^{ self->_toast.alpha = 1; } completion:^(BOOL f) {
        [UIView animateWithDuration:0.4 delay:1.4 options:0 animations:^{ self->_toast.alpha = 0; } completion:nil];
    }];
}

- (AVCaptureVideoOrientation)captureOrientation {
    switch ([UIDevice currentDevice].orientation) {
        case UIDeviceOrientationLandscapeLeft: return AVCaptureVideoOrientationLandscapeRight;
        case UIDeviceOrientationLandscapeRight: return AVCaptureVideoOrientationLandscapeLeft;
        case UIDeviceOrientationPortraitUpsideDown: return AVCaptureVideoOrientationPortraitUpsideDown;
        default: return AVCaptureVideoOrientationPortrait;
    }
}

- (void)shoot {
    if (_developing >= 2) { [self toast:@"Still developing…"]; return; }   // two 8 MP frames in flight at most
    AVCaptureConnection *c = [_still connectionWithMediaType:AVMediaTypeVideo];
    if (!c) return;
    if (c.supportsVideoOrientation) c.videoOrientation = [self captureOrientation];
    _shutter.enabled = NO;
    _blink.alpha = 1;
    [UIView animateWithDuration:0.25 animations:^{ self->_blink.alpha = 0; }];

    LCStock *stock = _renderer.stock;
    BOOL stamp = [self stampOn];
    [_still captureStillImageAsynchronouslyFromConnection:c completionHandler:^(CMSampleBufferRef buffer, NSError *error) {
        NSData *jpeg = buffer ? [AVCaptureStillImageOutput jpegStillImageNSDataRepresentation:buffer] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_shutter.enabled = YES;
            if (!jpeg) { [self toast:@"The camera didn't take the picture"]; return; }
            LCFrame *frame = [[LCRoll shared] addOriginal:jpeg stockID:stock.stockID dateStamp:stamp];
            [self updateRollButton];
            [self develop:frame stock:stock];
        });
    }];
}

- (void)develop:(LCFrame *)frame stock:(LCStock *)stock {
    _developing++;
    [[LCDeveloper shared] developJPEG:[frame originalJPEG] stock:stock stampDate:frame.dateStamp ? frame.date : nil maxSide:0
                           completion:^(NSData *print) {
        if (!print) { self->_developing--; [self toast:@"Developing failed"]; return; }
        [[LCDeveloper shared] saveToCameraRoll:print completion:^(BOOL ok) {
            self->_developing--;
            [self toast:ok ? [NSString stringWithFormat:@"Printed on %@", stock.name] : @"Couldn't save to Camera Roll"];
        }];
    }];
}

- (void)openRoll {
    LCRollViewController *roll = [[LCRollViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:roll];
    nav.navigationBar.barStyle = UIBarStyleBlack;
    [self presentViewController:nav animated:YES completion:nil];
}

@end
