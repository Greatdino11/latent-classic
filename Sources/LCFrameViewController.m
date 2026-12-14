#import "LCFrameViewController.h"
#import "LCRoll.h"
#import "LCStock.h"
#import "LCStockStrip.h"
#import "LCDeveloper.h"
#import "LCLog.h"

@interface LCFrameViewController () <UIActionSheetDelegate>
@end

@implementation LCFrameViewController {
    LCFrame *_frame;
    LCStock *_stock;
    UIImageView *_image;
    UIActivityIndicatorView *_spinner;
    UIBarButtonItem *_print;
    UISwitch *_stamp;
    NSUInteger _request;
}

- (id)initWithFrame:(LCFrame *)frame {
    if ((self = [super init])) {
        _frame = frame;
        _stock = [LCStock withID:frame.stockID];
    }
    return self;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }

- (void)loadView {
    LCLog(@"frame %p loadView", self);
    UIView *root = [[UIView alloc] initWithFrame:[UIScreen mainScreen].applicationFrame];
    root.backgroundColor = [UIColor colorWithWhite:0.08 alpha:1];
    self.view = root;
    CGFloat w = root.bounds.size.width, h = root.bounds.size.height - 44;   // under the navigation bar

    _image = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, w, h - 100)];
    _image.contentMode = UIViewContentModeScaleAspectFit;
    _image.image = [_frame thumbnail];
    _image.autoresizingMask = UIViewAutoresizingFlexibleHeight;
    [root addSubview:_image];

    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhiteLarge];
    _spinner.center = _image.center;
    _spinner.hidesWhenStopped = YES;
    [root addSubview:_spinner];

    UILabel *stampLabel = [[UILabel alloc] initWithFrame:CGRectMake(12, h - 96, 120, 31)];
    stampLabel.text = @"Date stamp";
    stampLabel.textColor = [UIColor whiteColor]; stampLabel.backgroundColor = [UIColor clearColor];
    stampLabel.font = [UIFont systemFontOfSize:14];
    [root addSubview:stampLabel];
    _stamp = [[UISwitch alloc] init];
    _stamp.center = CGPointMake(w - 12 - _stamp.bounds.size.width / 2, h - 80);
    _stamp.on = _frame.dateStamp;
    _stamp.onTintColor = [UIColor colorWithRed:1 green:0.55 blue:0.15 alpha:1];
    [_stamp addTarget:self action:@selector(stampChanged) forControlEvents:UIControlEventValueChanged];
    [root addSubview:_stamp];

    LCStockStrip *strip = [[LCStockStrip alloc] initWithFrame:CGRectMake(0, h - 58, w, 52)];
    strip.selected = _stock;
    __weak LCFrameViewController *weakSelf = self;
    strip.onSelect = ^(LCStock *s) { [weakSelf choose:s]; };
    [root addSubview:strip];

    _print = [[UIBarButtonItem alloc] initWithTitle:@"Print" style:UIBarButtonItemStyleDone target:self action:@selector(printFrame)];
    UIBarButtonItem *trash = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemTrash
                                                                           target:self action:@selector(confirmDelete)];
    self.navigationItem.rightBarButtonItems = @[_print, trash];
    [self updateTitle];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    LCLog(@"frame %p viewDidAppear %@ stock=%@", self, _frame.name, _stock.stockID);
    [self developPreview];
}

- (void)updateTitle { self.title = _stock.displayName; }

- (void)choose:(LCStock *)stock {
    LCLog(@"frame %p choose %@ (was %@)", self, stock.stockID, _stock.stockID);
    _stock = stock;
    [self remember];
    [self updateTitle];
    [self developPreview];
}

- (void)stampChanged { [self remember]; [self developPreview]; }

/// The frame keeps the last stock and stamp you picked, so it reopens the way you left it.
- (void)remember {
    _frame.stockID = _stock.stockID;
    _frame.dateStamp = _stamp.on;
    [[LCRoll shared] saveFrame:_frame];
}

/// A screen-sized develop (about 1000 px) so switching stocks is quick.
- (void)developPreview {
    NSUInteger request = ++_request;
    LCLog(@"frame %p developPreview #%lu %@", self, (unsigned long)request, _stock.stockID);
    [_spinner startAnimating];
    [[LCDeveloper shared] developJPEG:[_frame originalJPEG] stock:_stock stampDate:_stamp.on ? _frame.date : nil maxSide:1024
                           completion:^(NSData *print) {
        LCLog(@"frame %p preview #%lu done (latest #%lu) %lu bytes", self, (unsigned long)request,
              (unsigned long)self->_request, (unsigned long)print.length);
        if (request != self->_request) return;   // a newer stock was picked meanwhile
        [self->_spinner stopAnimating];
        if (print) self->_image.image = [UIImage imageWithData:print];
    }];
}

- (void)printFrame {
    _print.enabled = NO;
    [_spinner startAnimating];
    LCStock *stock = _stock;
    [self remember];
    [[LCDeveloper shared] developJPEG:[_frame originalJPEG] stock:stock stampDate:_stamp.on ? _frame.date : nil maxSide:0
                           completion:^(NSData *print) {
        void (^finish)(NSString *) = ^(NSString *message) {
            self->_print.enabled = YES;
            [self->_spinner stopAnimating];
            [[[UIAlertView alloc] initWithTitle:message message:nil delegate:nil cancelButtonTitle:@"OK" otherButtonTitles:nil] show];
        };
        if (!print) { finish(@"Developing failed"); return; }
        [[LCDeveloper shared] saveToCameraRoll:print completion:^(BOOL ok) {
            finish(ok ? [NSString stringWithFormat:@"Printed on %@", stock.displayName] : @"Couldn't save to Camera Roll");
        }];
    }];
}

- (void)confirmDelete {
    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"Throw away this original? Prints already in the Camera Roll stay."
                                                       delegate:self cancelButtonTitle:@"Cancel"
                                         destructiveButtonTitle:@"Delete Original" otherButtonTitles:nil];
    [sheet showInView:self.view];
}

- (void)actionSheet:(UIActionSheet *)sheet clickedButtonAtIndex:(NSInteger)index {
    if (index != sheet.destructiveButtonIndex) return;
    [[LCRoll shared] deleteFrame:_frame];
    [self.navigationController popViewControllerAnimated:YES];
}

@end
