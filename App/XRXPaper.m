#import "XRXPaper.h"
#import <CoreText/CoreText.h>

UIFont *XRXSerif(CGFloat size) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURL *url = [NSBundle.mainBundle URLForResource:@"XiChuangSerif" withExtension:@"otf"];
        if (url) CTFontManagerRegisterFontsForURL((__bridge CFURLRef)url, kCTFontManagerScopeProcess, NULL);
    });
    // 收了首页的字、常用汉字和英文字母；生僻的地名由系统自动换成苹方
    return [UIFont fontWithName:@"XiChuangSerif" size:size] ?: [UIFont systemFontOfSize:size weight:UIFontWeightLight];
}

NSAttributedString *XRXSet(NSString *text, CGFloat size, CGFloat kern, CGFloat line) {
    NSMutableParagraphStyle *p = [NSMutableParagraphStyle new];
    p.minimumLineHeight = p.maximumLineHeight = line;
    return [[NSAttributedString alloc] initWithString:text attributes:@{ NSFontAttributeName: XRXSerif(size), NSKernAttributeName: @(kern), NSParagraphStyleAttributeName: p }];
}

UILabel *XRXLabel(NSString *text, CGFloat size, UIColor *color) {
    UILabel *l = [UILabel new];
    l.numberOfLines = 0;
    l.attributedText = XRXSet(text, size, size * .04, ceil(size * 1.42));
    l.textColor = color;
    return l;
}

static UIColor *XRXHex(int v) { return [UIColor colorWithRed:(v >> 16) / 255. green:(v >> 8 & 255) / 255. blue:(v & 255) / 255. alpha:1]; }
static UIColor *XRXMixed(int a, int b, double t) {
    int v = 0;
    for (int s = 16; s >= 0; s -= 8) v |= (int)lround((a >> s & 255) + ((b >> s & 255) - (a >> s & 255)) * t) << s;
    return XRXHex(v);
}
UIColor *XRXInk(BOOL night) { return XRXHex(night ? 0xECDFD0 : 0x3A2F26); }
UIColor *XRXAmber(BOOL night) { return XRXHex(night ? 0xB9804A : 0xD3A067); }

@implementation XRXPaperView {
    CAGradientLayer *_lamp;
    XRXWallLight *_wall;
    CAGradientLayer *_fade;
}
+ (Class)layerClass { return CAGradientLayer.class; }
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _wall = [[XRXWallLight alloc] initWithFrame:self.bounds];
    _fade = [CAGradientLayer layer];
    _fade.colors = @[ (id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor ];
    _fade.locations = @[ @.45, @.95 ];
    _wall.layer.mask = _fade;
    _lamp = [CAGradientLayer layer];
    _lamp.type = kCAGradientLayerRadial;
    _lamp.colors = @[ (id)[XRXHex(0x6B452C) CGColor], (id)[[XRXHex(0x6B452C) colorWithAlphaComponent:0] CGColor] ];
    _lamp.startPoint = CGPointMake(1, 1);
    _lamp.endPoint = CGPointMake(-.1, .5);
    [self.layer addSublayer:_lamp];
    [self addSubview:_wall];
    self.accessibilityElementsHidden = YES;
    return self;
}
- (void)setNight:(BOOL)night dusk:(double)dusk look:(XRXWallLook)look {
    NSArray<UIColor *> *c = night ? @[ XRXHex(0x262B40), XRXHex(0x1F2030), XRXHex(0x2A2228) ] : @[ XRXMixed(0xF1EADF, 0xDDC5A8, dusk), XRXMixed(0xE4DACB, 0xCFB496, dusk), XRXMixed(0xDCCFBE, 0xC2A68B, dusk) ];
    ((CAGradientLayer *)self.layer).colors = @[ (id)c[0].CGColor, (id)c[1].CGColor, (id)c[2].CGColor ];
    _lamp.hidden = !night;
    // 窗外是白天、这边却是晚上：墙上的日光只留一点点
    BOOL brightOutside = night && XRXWallLuminance(look, NO) > .5;
    _wall.alpha = brightOutside ? .1 : night ? .5 : .4;
    _wall.look = look;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _wall.frame = _fade.frame = _lamp.frame = self.bounds;
    [CATransaction commit];
}
@end
