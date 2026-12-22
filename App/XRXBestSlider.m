#import "XRXBestSlider.h"
#import "XRXLang.h"
#import "XRXPaper.h"

static const double kPull = .04;        // 离推荐值这么近就吸过去（× 全程）
static const CGFloat kNumber = 46;      // 右边留给百分比的宽度

@implementation XRXBestSlider {
    UISlider *_slider;
    UILabel *_number, *_best;
    UIView *_tick;
    UISelectionFeedbackGenerator *_click;
    double _bestValue, _pull;
    BOOL _held;   // 正吸在推荐值上
}

- (instancetype)initWithMin:(double)min max:(double)max best:(double)best track:(UIImage *)track ink:(UIColor *)ink label:(NSString *)label {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _bestValue = best;
    _pull = (max - min) * kPull;
    _slider = [UISlider new];
    _slider.minimumValue = min;
    _slider.maximumValue = max;
    [_slider setMinimumTrackImage:track forState:UIControlStateNormal];
    [_slider setMaximumTrackImage:track forState:UIControlStateNormal];
    _slider.accessibilityLabel = label;
    _number = XRXLabel(@"", 16, ink);
    _number.font = XRXSerif(16);
    _number.textAlignment = NSTextAlignmentRight;
    _number.isAccessibilityElement = NO;
    _best = XRXLabel([NSString stringWithFormat:XRXT(@"推荐 %.0f%%"), best * 100], 13, [ink colorWithAlphaComponent:.68]);
    _best.isAccessibilityElement = NO;
    _tick = [UIView new];
    _tick.backgroundColor = [ink colorWithAlphaComponent:.45];
    _tick.layer.cornerRadius = .75;
    _tick.userInteractionEnabled = NO;
    for (UIView *v in @[ _tick, _slider, _number, _best ]) [self addSubview:v];
    [_slider addTarget:self action:@selector(move) forControlEvents:UIControlEventValueChanged];
    [_slider addTarget:self action:@selector(begin) forControlEvents:UIControlEventTouchDown];
    [_slider addTarget:self action:@selector(end) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    return self;
}

- (CGSize)intrinsicContentSize { return CGSizeMake(UIViewNoIntrinsicMetric, 62); }

- (double)settle:(double)raw { return fabs(raw - _bestValue) < _pull ? _bestValue : round(raw * 100) / 100; }

- (void)setValue:(double)value {
    _value = [self settle:value];
    _held = _value == _bestValue;
    _slider.value = _value;
    [self write];
}

- (void)write {
    _number.text = [NSString stringWithFormat:@"%.0f%%", _value * 100];
    _slider.accessibilityValue = _number.text;
}

- (void)begin {
    _click = [UISelectionFeedbackGenerator new];
    [_click prepare];
}

- (void)move {
    _value = [self settle:_slider.value];
    BOOL held = _value == _bestValue;
    if (held) _slider.value = _value;   // 圆钮停在刻度上，手指再走远一点才放开
    if (held && !_held) [_click selectionChanged];
    _held = held;
    [self write];
    if (!_slider.tracking && _done) _done(_value);   // 旁白用手势调，没有松手这一下
}

- (void)end {
    _click = nil;
    if (_done) _done(_value);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    _slider.frame = CGRectMake(0, 0, w - kNumber, 40);
    _number.frame = CGRectMake(w - kNumber, 0, kNumber, 40);
    CGRect track = [_slider trackRectForBounds:_slider.bounds];
    CGFloat x = CGRectGetMidX([_slider thumbRectForBounds:_slider.bounds trackRect:track value:_bestValue]);
    _tick.frame = CGRectMake(x - .75, 34, 1.5, 6);
    CGSize s = [_best sizeThatFits:self.bounds.size];
    _best.frame = CGRectMake(x - s.width / 2, 41, s.width, s.height);
}
@end
