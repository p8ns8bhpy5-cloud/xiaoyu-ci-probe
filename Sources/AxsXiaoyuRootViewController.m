#import "AxsXiaoyuRootViewController.h"
#import "AxsXiaoyuIslandView.h"

@interface AxsXiaoyuRootViewController ()
@property (nonatomic, strong) AxsXiaoyuIslandView *island;
@end

@implementation AxsXiaoyuRootViewController

- (instancetype)initWithIsland:(AxsXiaoyuIslandView *)island {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _island = island;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    if (self.island != nil && self.island.superview == nil) {
        [self.view addSubview:self.island];
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.island.frame = self.view.bounds;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskAllButUpsideDown;
}

- (BOOL)_canShowWhileLocked {
    return YES;
}

@end
