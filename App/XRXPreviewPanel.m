#import "XRXPreviewPanel.h"
#import "XRXLang.h"
#import "XRXPaper.h"

static UIColor *XRXMix(UIColor *a, UIColor *b, double t) {
    CGFloat p[4], q[4];
    [a getRed:p green:p + 1 blue:p + 2 alpha:p + 3]; [b getRed:q green:q + 1 blue:q + 2 alpha:q + 3];
    t = fmax(0, fmin(1, t));
    return [UIColor colorWithRed:p[0] + (q[0] - p[0]) * t green:p[1] + (q[1] - p[1]) * t blue:p[2] + (q[2] - p[2]) * t alpha:1];
}

// 天色：夜里是蓝灰，太阳贴着地平线是琥珀，升高以后是浅麦色
static UIColor *XRXSkyTint(double altitude) {
    double deg = altitude * 180 / M_PI;
    UIColor *dark = [UIColor colorWithRed:.27 green:.31 blue:.46 alpha:1], *amber = [UIColor colorWithRed:.88 green:.66 blue:.41 alpha:1], *noon = [UIColor colorWithRed:.95 green:.87 blue:.70 alpha:1];
    return deg < 0 ? XRXMix(dark, amber, (deg + 9) / 9) : XRXMix(amber, noon, deg / 22);
}

#pragma mark - 时间轴

@implementation XRXDayLine {
    CAGradientLayer *_track;
    UIView *_knob, *_ticks[2];
    UILabel *_names[2], *_clock;
    double _events[2];
    CGFloat _grab;
}

static const CGFloat kClockWidth = 62, kTrackY = 16;

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _events[0] = _events[1] = -1;
        _track = [CAGradientLayer layer];
        _track.startPoint = CGPointMake(0, .5);
        _track.endPoint = CGPointMake(1, .5);
        _track.cornerRadius = 2;
        [self.layer addSublayer:_track];
        for (int i = 0; i < 2; i++) {
            _ticks[i] = [UIView new];
            _names[i] = XRXLabel(@"", 11.5, nil);
            _names[i].font = XRXSerif(11.5);
            _ticks[i].userInteractionEnabled = NO;
            [self addSubview:_ticks[i]];
            [self addSubview:_names[i]];
        }
        _knob = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 24, 24)];
        _knob.backgroundColor = UIColor.whiteColor;
        _knob.layer.cornerRadius = 12;
        _knob.layer.shadowOpacity = .25;
        _knob.layer.shadowRadius = 3;
        _knob.layer.shadowOffset = CGSizeMake(0, 2);
        _knob.userInteractionEnabled = NO;
        [self addSubview:_knob];
        _clock = XRXLabel(@"", 18, nil);
        _clock.font = XRXSerif(18);
        _clock.textAlignment = NSTextAlignmentRight;
        [self addSubview:_clock];
        self.isAccessibilityElement = YES;
        self.accessibilityLabel = XRXT(@"时间");
        self.accessibilityTraits = UIAccessibilityTraitAdjustable;
        [self setNight:NO];
    }
    return self;
}

- (CGFloat)trackWidth { return MAX(1, self.bounds.size.width - kClockWidth); }

- (void)setAltitudes:(NSArray<NSNumber *> *)altitudes rise:(double)rise set:(double)set {
    NSMutableArray *colors = [NSMutableArray array];
    for (NSNumber *a in altitudes) [colors addObject:(id)XRXSkyTint(a.doubleValue).CGColor];
    _track.colors = colors;
    _events[0] = rise;
    _events[1] = set;
    for (int i = 0; i < 2; i++) {
        int m = (int)round(_events[i]);
        _names[i].hidden = _ticks[i].hidden = _events[i] < 0;
        _names[i].text = [NSString stringWithFormat:@"%@ %02d:%02d", i ? XRXT(@"日落") : XRXT(@"日出"), m / 60 % 24, m % 60];
    }
    [self setNeedsLayout];
}

- (void)setNight:(BOOL)night {
    _night = night;
    UIColor *ink = XRXInk(night);
    _clock.textColor = ink;
    for (int i = 0; i < 2; i++) {
        _names[i].textColor = [ink colorWithAlphaComponent:.68];
        _ticks[i].backgroundColor = [ink colorWithAlphaComponent:.5];
    }
}

- (void)setMinutes:(double)minutes {
    _minutes = MAX(0, MIN(1439, round(minutes)));
    _clock.text = [NSString stringWithFormat:@"%02d:%02d", (int)_minutes / 60, (int)_minutes % 60];
    self.accessibilityValue = _clock.text;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.trackWidth;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _track.frame = CGRectMake(0, kTrackY - 2, w, 4);
    [CATransaction commit];
    _knob.center = CGPointMake(w * _minutes / 1440, kTrackY);
    _clock.frame = CGRectMake(w, kTrackY - 14, kClockWidth, 28);
    CGFloat mid[2];
    CGSize size[2];
    for (int i = 0; i < 2; i++) {
        size[i] = [_names[i] sizeThatFits:CGSizeMake(200, 30)];
        CGFloat x = w * _events[i] / 1440;
        _ticks[i].frame = CGRectMake(x - .5, kTrackY + 6, 1, 7);
        mid[i] = MAX(size[i].width / 2, MIN(w - size[i].width / 2, x));
    }
    if (_events[0] >= 0 && _events[1] >= 0) {   // 高纬度的冬天白昼很短，两个字别叠上
        int l = mid[0] <= mid[1] ? 0 : 1, r = 1 - l;
        CGFloat need = (size[0].width + size[1].width) / 2 + 8 - (mid[r] - mid[l]);
        if (need > 0) { mid[l] -= need / 2; mid[r] += need / 2; }
    }
    for (int i = 0; i < 2; i++) _names[i].frame = CGRectMake(mid[i] - size[i].width / 2, kTrackY + 15, size[i].width, size[i].height);
}

- (void)moveTo:(CGFloat)x {
    double before = _minutes;
    self.minutes = x / self.trackWidth * 1440;
    if (_minutes != before) [self sendActionsForControlEvents:UIControlEventValueChanged];
}

// 按住圆点拖，圆点不跳；按在别处，圆点直接过来
- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    CGFloat x = [touch locationInView:self].x;
    if (x > self.trackWidth + 12) return NO;
    _grab = fabs(x - _knob.center.x) < 24 ? _knob.center.x - x : 0;
    [self moveTo:x + _grab];
    return YES;
}
- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    [self moveTo:[touch locationInView:self].x + _grab];
    return YES;
}
- (void)accessibilityIncrement { [self moveTo:(_minutes + 30) / 1440 * self.trackWidth]; }
- (void)accessibilityDecrement { [self moveTo:(_minutes - 30) / 1440 * self.trackWidth]; }

@end

#pragma mark - 控件

@implementation XRXPreviewPanel {
    UIView *_line, *_subs;
    UILabel *_noteLabel;
    UIButton *_backButton;
    NSArray<UIButton *> *_styles, *_words, *_levels;   // 原版 / 深色；大类；全部的种
    NSArray<NSArray *> *_kinds;
    NSMutableArray<NSNumber *> *_last;                 // 每一类上次选的，切回来还是它
}

- (UIButton *)word:(NSString *)text size:(CGFloat)size action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.titleLabel.font = XRXSerif(size);
    [b setTitle:text forState:UIControlStateNormal];
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (instancetype)initWithKinds:(NSArray<NSArray *> *)kinds titles:(NSArray<NSString *> *)titles {
    if ((self = [super initWithFrame:CGRectZero])) {
        _kinds = kinds;
        _last = [NSMutableArray array];
        _header = [UIView new];
        _backButton = [UIButton buttonWithType:UIButtonTypeCustom];
        [_backButton setImage:[UIImage systemImageNamed:@"chevron.left" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightMedium]] forState:UIControlStateNormal];
        _backButton.accessibilityLabel = XRXT(@"返回");
        [_backButton addTarget:self action:@selector(goBack) forControlEvents:UIControlEventTouchUpInside];
        [_header addSubview:_backButton];

        _noteLabel = XRXLabel(@"", 14, nil);
        _noteLabel.font = XRXSerif(14);
        _noteLabel.textAlignment = NSTextAlignmentCenter;
        _noteLabel.numberOfLines = 1;
        _noteLabel.adjustsFontSizeToFitWidth = YES;
        _noteLabel.minimumScaleFactor = .8;
        [_header addSubview:_noteLabel];

        _styles = @[ [self word:XRXT(@"原版") size:13 action:@selector(tapStyle:)], [self word:XRXT(@"深色") size:13 action:@selector(tapStyle:)] ];
        _styles[0].accessibilityLabel = XRXT(@"原版图标");
        _styles[1].accessibilityLabel = XRXT(@"深色图标");
        for (UIButton *b in _styles) [_header addSubview:b];

        NSMutableArray *words = [NSMutableArray array], *levels = [NSMutableArray array];
        for (NSArray *k in kinds) {
            [_last addObject:@([k[1] integerValue] + [k[3] integerValue])];
            UIButton *b = [self word:XRXT(k[0]) size:XRXEnglish() ? 16 : 19 action:@selector(tapKind:)];
            [self addSubview:b];
            [words addObject:b];
        }
        _subs = [UIView new];
        [self addSubview:_subs];
        for (NSString *t in titles) {
            // 大类已经写了雨、雪，下面只写小、中、大；旁白还是念全名
            BOOL sized = t.length > 1 && [@"小中大" containsString:[t substringToIndex:1]];
            UIButton *b = [self word:XRXT(sized ? [t substringToIndex:1] : t) size:14 action:@selector(tapLevel:)];
            b.accessibilityLabel = XRXT(t);
            [_subs addSubview:b];
            [levels addObject:b];
        }
        _words = words;
        _levels = levels;
        _line = [UIView new];
        _line.layer.cornerRadius = 1;
        [self addSubview:_line];

        _day = [XRXDayLine new];
        [_day addTarget:self action:@selector(moved) forControlEvents:UIControlEventValueChanged];
        [self addSubview:_day];
        [self paint];
    }
    return self;
}

- (NSInteger)kindOf:(NSInteger)index {
    for (NSUInteger i = 0; i < _kinds.count; i++) if (index >= [_kinds[i][1] integerValue] && index < [_kinds[i][1] integerValue] + [_kinds[i][2] integerValue]) return i;
    return 0;
}

- (void)goBack { if (self.back) self.back(); }
- (void)moved { if (self.timed) self.timed(); }
- (void)tapStyle:(UIButton *)b {
    BOOL dark = b == _styles[1];
    if (dark == _darkIcons) return;
    self.darkIcons = dark;
    if (self.styled) self.styled(dark);
}
- (void)choose:(NSInteger)i {
    if (i == _selected) return;
    [UIView animateWithDuration:.28 delay:0 options:UIViewAnimationOptionCurveEaseInOut | UIViewAnimationOptionAllowUserInteraction animations:^{ self.selected = i; } completion:nil];
    if (self.picked) self.picked(i);
}
- (void)tapKind:(UIButton *)b {
    NSUInteger k = [_words indexOfObject:b];
    if ((NSInteger)k != [self kindOf:_selected]) [self choose:_last[k].integerValue];
}
- (void)tapLevel:(UIButton *)b { [self choose:[_levels indexOfObject:b]]; }

- (void)setNote:(NSString *)note { _noteLabel.text = note; }
- (NSString *)note { return _noteLabel.text; }
- (void)setDarkIcons:(BOOL)dark { _darkIcons = dark; [self paint]; }
- (void)setSelected:(NSInteger)i {
    _selected = i;
    _last[[self kindOf:i]] = @(i);
    [self paint];
    [self place];
}
- (void)setNight:(BOOL)night { _night = night; [self paint]; }

- (void)paint {
    UIColor *ink = XRXInk(_night);
    NSInteger kind = [self kindOf:_selected];
    _backButton.tintColor = ink;
    _noteLabel.textColor = [ink colorWithAlphaComponent:.8];
    _line.backgroundColor = XRXAmber(_night);
    _day.night = _night;
    void (^mark)(UIButton *, BOOL) = ^(UIButton *b, BOOL on) {
        [b setTitleColor:[ink colorWithAlphaComponent:on ? 1 : .55] forState:UIControlStateNormal];
        b.accessibilityTraits = UIAccessibilityTraitButton | (on ? UIAccessibilityTraitSelected : 0);
    };
    for (NSInteger i = 0; i < (NSInteger)_words.count; i++) mark(_words[i], i == kind);
    for (NSInteger i = 0; i < (NSInteger)_levels.count; i++) {
        mark(_levels[i], i == _selected);
        BOOL shown = [self kindOf:i] == kind && [_kinds[kind][2] integerValue] > 1;   // 只有一种的（晴、雾）下面空着
        _levels[i].alpha = shown ? 1 : 0;
        _levels[i].accessibilityElementsHidden = !shown;
    }
    mark(_styles[0], !_darkIcons);
    mark(_styles[1], _darkIcons);
}

- (void)place {
    CGRect f = _words[[self kindOf:_selected]].frame;
    if (f.size.width > 0) _line.frame = CGRectMake(CGRectGetMidX(f) - 12, 35, 24, 2);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, side = 22, cell = (w - side * 2) / _words.count;
    for (NSUInteger i = 0; i < _words.count; i++) _words[i].frame = CGRectMake(side + cell * i, 0, cell, 40);
    _subs.frame = CGRectMake(0, 40, w, 36);
    for (NSUInteger i = 0; i < _kinds.count; i++) {   // 排在自己那个大类的正下方；靠边的一组整个往里挪
        NSInteger first = [_kinds[i][1] integerValue], n = [_kinds[i][2] integerValue];
        CGFloat widths[8], all = 0;
        for (NSInteger j = 0; j < n && j < 8; j++) all += widths[j] = ceil([_levels[first + j] sizeThatFits:CGSizeMake(300, 36)].width) + (XRXEnglish() ? 22 : 30);
        CGFloat x = MAX(14, MIN(w - 14 - all, CGRectGetMidX(_words[i].frame) - all / 2));
        for (NSInteger j = 0; j < n && j < 8; j++) { _levels[first + j].frame = CGRectMake(x, 0, widths[j], 36); x += widths[j]; }
    }
    _day.frame = CGRectMake(34, 80, w - 68, 50);
    [self place];
    CGFloat hw = _header.bounds.size.width;
    _backButton.frame = CGRectMake(20, 0, 44, 44);
    CGFloat right = hw - 29;
    for (UIButton *b in _styles.reverseObjectEnumerator) {
        CGFloat bw = ceil([b sizeThatFits:CGSizeMake(200, 44)].width) + 10;
        b.frame = CGRectMake(right - bw, 0, bw, 44);
        right -= bw;
    }
    _noteLabel.frame = CGRectMake(60, 8, right - 60 - 4, 28);
}

@end
