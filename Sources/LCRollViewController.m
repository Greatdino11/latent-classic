#import "LCRollViewController.h"
#import "LCFrameViewController.h"
#import "LCRoll.h"

@implementation LCRollViewController {
    NSArray *_frames;
}

- (id)init {
    UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
    layout.itemSize = CGSizeMake(77, 77);
    layout.minimumInteritemSpacing = 2; layout.minimumLineSpacing = 4;
    layout.sectionInset = UIEdgeInsetsMake(4, 2, 4, 2);
    return [super initWithCollectionViewLayout:layout];
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Roll";
    self.collectionView.backgroundColor = [UIColor colorWithWhite:0.08 alpha:1];
    [self.collectionView registerClass:[UICollectionViewCell class] forCellWithReuseIdentifier:@"frame"];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                                          target:self action:@selector(done)];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _frames = [[LCRoll shared] frames];
    [self.collectionView reloadData];
    self.title = [NSString stringWithFormat:@"Roll · %lu", (unsigned long)_frames.count];
}

- (void)done { [self dismissViewControllerAnimated:YES completion:nil]; }

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)section { return _frames.count; }

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    UICollectionViewCell *cell = [cv dequeueReusableCellWithReuseIdentifier:@"frame" forIndexPath:indexPath];
    UIImageView *iv = (UIImageView *)[cell.contentView viewWithTag:1];
    if (!iv) {
        iv = [[UIImageView alloc] initWithFrame:cell.contentView.bounds];
        iv.tag = 1; iv.contentMode = UIViewContentModeScaleAspectFill; iv.clipsToBounds = YES;
        [cell.contentView addSubview:iv];
    }
    iv.image = [_frames[indexPath.item] thumbnail];
    return cell;
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    LCFrameViewController *vc = [[LCFrameViewController alloc] initWithFrame:_frames[indexPath.item]];
    [self.navigationController pushViewController:vc animated:YES];
}

@end
