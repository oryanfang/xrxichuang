#import "XRXShutter.h"

static const CGFloat kShade = 9;   // 板的前沿投在画上的影子有多宽

@implementation XRXShutter {
    UIView *_panel;
    UIImageView *_board, *_light;
    CAGradientLayer *_shade;
    UIView *_shadeHolder;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.clipsToBounds = YES;
    self.userInteractionEnabled = NO;
    _shadeHolder = [UIView new];
    _shade = [CAGradientLayer layer];
    _shade.startPoint = CGPointMake(0, .5);
    _shade.endPoint = CGPointMake(1, .5);
    UIColor *ink = [UIColor colorWithRed:.12 green:.08 blue:.05 alpha:1];
    _shade.colors = @[ (id)[ink colorWithAlphaComponent:0].CGColor, (id)[ink colorWithAlphaComponent:.06].CGColor, (id)[ink colorWithAlphaComponent:.24].CGColor ];
    _shade.locations = @[ @0, @.55, @1 ];
    [_shadeHolder.layer addSublayer:_shade];
    _panel = [UIView new];
    _panel.clipsToBounds = YES;
    // 素材由 tools/home/panes.py 算好
    _board = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"board.jpg"]];
    _light = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"board-light.png"]];
    [_panel addSubview:_board];
    [_panel addSubview:_light];
    [self addSubview:_shadeHolder];
    [self addSubview:_panel];
    return self;
}

- (void)place {
    CGSize s = self.bounds.size;
    CGFloat x = (s.width + kShade) * (1 - _closed);   // 全开时连影子也推到窗外
    _panel.frame = CGRectMake(x, 0, s.width, s.height);
    _light.frame = CGRectMake(-x, 0, s.width, s.height);   // 抵掉板的位移，光就停在原处
    _shadeHolder.frame = CGRectMake(x - kShade, 0, kShade, s.height);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize s = self.bounds.size;
    _board.frame = CGRectMake(0, 0, s.width, s.height);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _shade.frame = CGRectMake(0, 0, kShade, s.height);
    [CATransaction commit];
    [self place];
}

- (void)setClosed:(CGFloat)closed {
    _closed = closed;
    [self place];
}

- (void)setClosed:(BOOL)closed animated:(BOOL)animated {
    if (!animated) { self.closed = closed; return; }
    // 起步稍沉、停得轻，不回弹；推到一半再点，会从半路顺势折回
    [UIView animateWithDuration:.85 delay:0 usingSpringWithDamping:1 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{
        self.closed = closed;
    } completion:nil];
}
@end
