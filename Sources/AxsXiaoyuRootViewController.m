#import "AxsXiaoyuRootViewController.h"
#import "AxsXiaoyuView.h"

@interface AxsXiaoyuRootViewController ()
@property (nonatomic, strong) AxsXiaoyuView *island;
@end

@implementation AxsXiaoyuRootViewController

- (instancetype)initWithIsland:(AxsXiaoyuView *)island {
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

@end
