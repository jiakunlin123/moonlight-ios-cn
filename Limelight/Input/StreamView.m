//
//  StreamView.m
//  Moonlight
//
//  Created by Cameron Gutman on 10/19/14.
//  Copyright (c) 2014 Moonlight Stream. All rights reserved.
//

#import "StreamView.h"
#include <Limelight.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import "DataManager.h"
#import "ControllerSupport.h"
#import "KeyboardSupport.h"
#import "RelativeTouchHandler.h"
#import "AbsoluteTouchHandler.h"
#import "KeyboardInputField.h"
#import "Utils.h"

#if !TARGET_OS_TV
@interface NNMagicKeyButton : UIButton
@property (nonatomic, assign) short vkCode;
@property (nonatomic, assign) BOOL isModifierKey;
@property (nonatomic, assign) BOOL isRepeatableKey;
@property (nonatomic, copy) NSString *mainTitle;
@property (nonatomic, copy) NSString *shiftSubTitle;
- (void)applyLightTheme:(BOOL)light activeModifier:(BOOL)active pressed:(BOOL)pressed;
@end

@implementation NNMagicKeyButton {
    UIView *_baseWallView;
    UIView *_faceView;
    UILabel *_mainLabel;
    UILabel *_subLabel;
    BOOL _isPressedVisual;
}

- (instancetype)initWithFrame:(CGRect)frame mainTitle:(NSString *)title subTitle:(NSString *)subTitle vkCode:(short)vk isModifier:(BOOL)isMod repeatable:(BOOL)repeatable {
    self = [super initWithFrame:frame];
    if (!self) return nil;

    _vkCode = vk;
    _isModifierKey = isMod;
    _isRepeatableKey = repeatable;
    _mainTitle = [title copy];
    _shiftSubTitle = [subTitle copy];
    self.clipsToBounds = NO;
    self.backgroundColor = [UIColor clearColor];

    _baseWallView = [[UIView alloc] initWithFrame:CGRectMake(0, 2.6f, frame.size.width, frame.size.height)];
    _baseWallView.userInteractionEnabled = NO;
    _baseWallView.layer.cornerRadius = 7.5f;
    _baseWallView.layer.cornerCurve = kCACornerCurveContinuous;
    [self addSubview:_baseWallView];

    _faceView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, frame.size.width, frame.size.height)];
    _faceView.userInteractionEnabled = NO;
    _faceView.layer.cornerRadius = 7.5f;
    _faceView.layer.cornerCurve = kCACornerCurveContinuous;
    _faceView.layer.borderWidth = 0.85f;
    [self addSubview:_faceView];

    CGFloat mainFontSize = (title.length > 2) ? 11.0f : ((title.length == 2) ? 12.0f : 14.5f);
    if (frame.size.height < 24.0f) {
        mainFontSize = 11.5f;
    }

    if (subTitle.length > 0) {
        _subLabel = [[UILabel alloc] initWithFrame:CGRectMake(0, 3.0f, frame.size.width, 13.0f)];
        _subLabel.text = subTitle;
        _subLabel.textAlignment = NSTextAlignmentCenter;
        _subLabel.font = [UIFont systemFontOfSize:9.5f weight:UIFontWeightRegular];
        _subLabel.userInteractionEnabled = NO;
        [_faceView addSubview:_subLabel];

        _mainLabel = [[UILabel alloc] initWithFrame:CGRectMake(0, 15.0f, frame.size.width, frame.size.height - 17.0f)];
    } else {
        _mainLabel = [[UILabel alloc] initWithFrame:_faceView.bounds];
    }
    _mainLabel.text = title;
    _mainLabel.textAlignment = NSTextAlignmentCenter;
    _mainLabel.font = [UIFont systemFontOfSize:mainFontSize weight:UIFontWeightMedium];
    _mainLabel.userInteractionEnabled = NO;
    [_faceView addSubview:_mainLabel];

    return self;
}

- (void)applyLightTheme:(BOOL)light activeModifier:(BOOL)active pressed:(BOOL)pressed {
    _isPressedVisual = pressed;
    UIColor *accent = light
        ? [UIColor colorWithRed:0.0 green:0.478 blue:1.0 alpha:1.0]
        : [UIColor colorWithRed:0.039 green:0.518 blue:1.0 alpha:1.0];

    UIColor *wallColor;
    if (active) {
        wallColor = [UIColor colorWithRed:0.0 green:0.30 blue:0.72 alpha:1.0];
    } else {
        wallColor = light
            ? [UIColor colorWithRed:0.67 green:0.69 blue:0.73 alpha:1.0]
            : [UIColor colorWithWhite:0.04 alpha:0.96];
    }
    _baseWallView.backgroundColor = wallColor;
    _baseWallView.alpha = pressed ? 0.25f : 1.0f;

    UIColor *faceColor;
    if (active) {
        faceColor = accent;
    } else if (pressed) {
        faceColor = light
            ? [UIColor colorWithRed:0.84 green:0.91 blue:1.0 alpha:1.0]
            : [UIColor colorWithRed:0.16 green:0.35 blue:0.62 alpha:1.0];
    } else {
        faceColor = light
            ? [UIColor colorWithWhite:0.99 alpha:1.0]
            : [UIColor colorWithRed:0.215 green:0.225 blue:0.25 alpha:1.0];
    }
    _faceView.backgroundColor = faceColor;
    _faceView.layer.borderColor = active
        ? [UIColor colorWithWhite:1.0 alpha:0.32].CGColor
        : (light ? [UIColor colorWithWhite:1.0 alpha:0.95].CGColor : [UIColor colorWithWhite:1.0 alpha:0.14].CGColor);

    UIColor *txtColor = active
        ? [UIColor whiteColor]
        : (pressed ? accent : (light ? [UIColor colorWithWhite:0.12 alpha:1.0] : [UIColor colorWithWhite:0.94 alpha:1.0]));
    _mainLabel.textColor = txtColor;
    _subLabel.textColor = [txtColor colorWithAlphaComponent:0.50f];

    CGAffineTransform targetTransform = pressed ? CGAffineTransformMakeTranslation(0, 2.0f) : CGAffineTransformIdentity;
    if (pressed) {
        _faceView.transform = targetTransform;
    } else {
        [UIView animateWithDuration:0.07 animations:^{
            self->_faceView.transform = targetTransform;
        }];
    }
}

@end

@interface NNFloatingMacKeyboardView : UIView
@property (nonatomic, copy) void (^onClose)(void);
@property (nonatomic, copy) void (^onSwitchToSystemKeyboard)(void);
@property (nonatomic, copy) void (^onScaleChanged)(float newScale);
@property (nonatomic, copy) void (^onNumpadToggled)(BOOL showNumpad);
- (void)applyScale:(float)scale withinBounds:(CGRect)bounds;
- (void)setShowNumpad:(BOOL)show withinBounds:(CGRect)bounds;
- (void)releaseAllModifiers;
- (void)refreshTheme;
@end

@implementation NNFloatingMacKeyboardView {
    UIView *_chassisView;
    UIVisualEffectView *_blurView;
    UIView *_headerBar;
    UIView *_gripView;
    UILabel *_titleLabel;
    UILabel *_scaleLabel;
    UIButton *_minusBtn;
    UIButton *_plusBtn;
    UIButton *_numpadToggleBtn;
    UIButton *_switchBtn;
    UIButton *_closeBtn;
    UIView *_numpadContainer;
    UIView *_numpadDivider;
    UIView *_keyPreviewBubble;
    UILabel *_keyPreviewLabel;
    UIImpactFeedbackGenerator *_haptic;
    NSMutableSet<NSNumber *> *_heldModifiers;
    NSMutableArray<NNMagicKeyButton *> *_modifierButtons;
    NSMutableArray<NNMagicKeyButton *> *_normalButtons;
    NSTimer *_repeatDelayTimer;
    NSTimer *_repeatFireTimer;
    __weak NNMagicKeyButton *_repeatingButton;
    BOOL _repeatDidFire;
    float _currentScale;
    BOOL _showNumpad;
    CGPoint _dragStartCenter;
}

static const CGFloat kFullKbWidth = 910.0f;
static const CGFloat kCompactKbWidth = 700.0f;
static const CGFloat kBaseKbHeight = 296.0f;

- (CGFloat)activeBaseWidth {
    return _showNumpad ? kFullKbWidth : kCompactKbWidth;
}

- (instancetype)init {
    self = [super initWithFrame:CGRectMake(0, 0, kFullKbWidth, kBaseKbHeight)];
    if (!self) return nil;

    _heldModifiers = [NSMutableSet set];
    _modifierButtons = [NSMutableArray array];
    _normalButtons = [NSMutableArray array];
    _currentScale = [Utils floatingKeyboardScale];
    _showNumpad = [Utils floatingKeyboardShowNumpad];
    _haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];

    // Outer view does NOT clip so top-row key preview bubbles can float cleanly above the chassis
    self.clipsToBounds = NO;
    self.backgroundColor = [UIColor clearColor];
    self.layer.shadowColor = [UIColor blackColor].CGColor;
    self.layer.shadowOffset = CGSizeMake(0, 10.0f);
    self.layer.shadowRadius = 22.0f;

    _chassisView = [[UIView alloc] initWithFrame:self.bounds];
    _chassisView.layer.cornerRadius = 18.0f;
    _chassisView.layer.cornerCurve = kCACornerCurveContinuous;
    _chassisView.clipsToBounds = YES;
    _chassisView.layer.borderWidth = 1.0f;
    [self addSubview:_chassisView];

    _blurView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark]];
    _blurView.frame = _chassisView.bounds;
    _blurView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_chassisView addSubview:_blurView];

    // Header bar (draggable)
    _headerBar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kFullKbWidth, 34)];
    [_chassisView addSubview:_headerBar];

    UIPanGestureRecognizer *dragPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleHeaderDrag:)];
    [_headerBar addGestureRecognizer:dragPan];

    _gripView = [[UIView alloc] initWithFrame:CGRectMake(16, 15, 32, 4)];
    _gripView.layer.cornerRadius = 2.0f;
    _gripView.backgroundColor = [UIColor colorWithWhite:0.5 alpha:0.45];
    [_headerBar addSubview:_gripView];

    _titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(58, 7, 160, 20)];
    _titleLabel.text = @"Mac 妙控悬浮键盘";
    _titleLabel.font = [UIFont systemFontOfSize:12.5f weight:UIFontWeightSemibold];
    [_headerBar addSubview:_titleLabel];

    _minusBtn = [self createHeaderPill:@"A-" frame:CGRectZero action:@selector(decreaseScale)];
    [_headerBar addSubview:_minusBtn];

    _scaleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _scaleLabel.font = [UIFont monospacedDigitSystemFontOfSize:11.5f weight:UIFontWeightMedium];
    _scaleLabel.textAlignment = NSTextAlignmentCenter;
    [_headerBar addSubview:_scaleLabel];

    _plusBtn = [self createHeaderPill:@"A+" frame:CGRectZero action:@selector(increaseScale)];
    [_headerBar addSubview:_plusBtn];

    _numpadToggleBtn = [self createHeaderPill:@"收起小键盘" frame:CGRectZero action:@selector(toggleNumpadTapped)];
    [_headerBar addSubview:_numpadToggleBtn];

    _switchBtn = [self createHeaderPill:@"系统键盘" frame:CGRectZero action:@selector(switchToSystemTapped)];
    [_headerBar addSubview:_switchBtn];

    _closeBtn = [self createHeaderPill:@"收起" frame:CGRectZero action:@selector(closeTapped)];
    [_headerBar addSubview:_closeBtn];

    [self buildKeys];

    // Floating magnified keycap feedback bubble
    _keyPreviewBubble = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 52, 52)];
    _keyPreviewBubble.userInteractionEnabled = NO;
    _keyPreviewBubble.hidden = YES;
    _keyPreviewBubble.layer.cornerRadius = 12.0f;
    _keyPreviewBubble.layer.cornerCurve = kCACornerCurveContinuous;
    _keyPreviewBubble.layer.borderWidth = 1.4f;
    _keyPreviewBubble.layer.shadowColor = [UIColor blackColor].CGColor;
    _keyPreviewBubble.layer.shadowOffset = CGSizeMake(0, 6);
    _keyPreviewBubble.layer.shadowRadius = 12.0f;
    _keyPreviewBubble.layer.shadowOpacity = 0.28f;
    _keyPreviewLabel = [[UILabel alloc] initWithFrame:_keyPreviewBubble.bounds];
    _keyPreviewLabel.textAlignment = NSTextAlignmentCenter;
    _keyPreviewLabel.font = [UIFont systemFontOfSize:24.0f weight:UIFontWeightSemibold];
    [_keyPreviewBubble addSubview:_keyPreviewLabel];
    [self addSubview:_keyPreviewBubble];

    [self layoutForNumpadVisibility];
    [self refreshTheme];
    return self;
}

// Consume ALL touches inside the keyboard panel so gaps/margins NEVER bleed through to the remote desktop
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {}

- (void)layoutForNumpadVisibility {
    CGFloat w = [self activeBaseWidth];
    self.bounds = CGRectMake(0, 0, w, kBaseKbHeight);
    _chassisView.frame = self.bounds;
    _headerBar.frame = CGRectMake(0, 0, w, 34);
    _blurView.frame = _chassisView.bounds;
    _numpadContainer.hidden = !_showNumpad;
    self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:18.0f].CGPath;

    [_numpadToggleBtn setTitle:(_showNumpad ? @"收起小键盘" : @"显示小键盘") forState:UIControlStateNormal];

    CGFloat rx = w - 14.0f;
    _closeBtn.frame = CGRectMake(rx - 48, 6, 48, 22); rx -= 54;
    _switchBtn.frame = CGRectMake(rx - 70, 6, 70, 22); rx -= 76;
    _numpadToggleBtn.frame = CGRectMake(rx - 82, 6, 82, 22); rx -= 88;
    _plusBtn.frame = CGRectMake(rx - 34, 6, 34, 22); rx -= 40;
    _scaleLabel.frame = CGRectMake(rx - 46, 6, 46, 22); rx -= 52;
    _minusBtn.frame = CGRectMake(rx - 34, 6, 34, 22);
}

- (UIButton *)createHeaderPill:(NSString *)title frame:(CGRect)frame action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = frame;
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:11.5f weight:UIFontWeightMedium];
    b.layer.cornerRadius = 6.0f;
    b.backgroundColor = [UIColor colorWithWhite:0.5 alpha:0.16];
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)buildKeys {
    CGFloat pad = 12.0f;
    CGFloat gap = 6.0f;
    CGFloat mainTotalW = 676.0f;
    CGFloat rowY = 38.0f;
    CGFloat rowH = 42.0f;

    // 4 upper flush rows (Apple Magic Keyboard proportions)
    NSArray<NSArray<NSDictionary *> *> *upperRows = @[
        @[
            @{@"t":@"Esc",@"c":@(0x1B),@"u":@(1.15)},
            @{@"t":@"1",@"s":@"!",@"c":@(0x31),@"u":@(1.0)}, @{@"t":@"2",@"s":@"@",@"c":@(0x32),@"u":@(1.0)},
            @{@"t":@"3",@"s":@"#",@"c":@(0x33),@"u":@(1.0)}, @{@"t":@"4",@"s":@"$",@"c":@(0x34),@"u":@(1.0)},
            @{@"t":@"5",@"s":@"%",@"c":@(0x35),@"u":@(1.0)}, @{@"t":@"6",@"s":@"^",@"c":@(0x36),@"u":@(1.0)},
            @{@"t":@"7",@"s":@"&",@"c":@(0x37),@"u":@(1.0)}, @{@"t":@"8",@"s":@"*",@"c":@(0x38),@"u":@(1.0)},
            @{@"t":@"9",@"s":@"(",@"c":@(0x39),@"u":@(1.0)}, @{@"t":@"0",@"s":@")",@"c":@(0x30),@"u":@(1.0)},
            @{@"t":@"-",@"s":@"_",@"c":@(0xBD),@"u":@(1.0)}, @{@"t":@"=",@"s":@"+",@"c":@(0xBB),@"u":@(1.0)},
            @{@"t":@"⌫",@"c":@(0x08),@"u":@(1.55),@"r":@YES}
        ],
        @[
            @{@"t":@"Tab",@"c":@(0x09),@"u":@(1.55)},
            @{@"t":@"Q",@"c":@(0x51),@"u":@(1.0)}, @{@"t":@"W",@"c":@(0x57),@"u":@(1.0)},
            @{@"t":@"E",@"c":@(0x45),@"u":@(1.0)}, @{@"t":@"R",@"c":@(0x52),@"u":@(1.0)},
            @{@"t":@"T",@"c":@(0x54),@"u":@(1.0)}, @{@"t":@"Y",@"c":@(0x59),@"u":@(1.0)},
            @{@"t":@"U",@"c":@(0x55),@"u":@(1.0)}, @{@"t":@"I",@"c":@(0x49),@"u":@(1.0)},
            @{@"t":@"O",@"c":@(0x4F),@"u":@(1.0)}, @{@"t":@"P",@"c":@(0x50),@"u":@(1.0)},
            @{@"t":@"[",@"s":@"{",@"c":@(0xDB),@"u":@(1.0)}, @{@"t":@"]",@"s":@"}",@"c":@(0xDD),@"u":@(1.0)},
            @{@"t":@"\\",@"s":@"|",@"c":@(0xDC),@"u":@(1.15)}
        ],
        @[
            @{@"t":@"中/英",@"c":@(0x14),@"u":@(1.80)},
            @{@"t":@"A",@"c":@(0x41),@"u":@(1.0)}, @{@"t":@"S",@"c":@(0x53),@"u":@(1.0)},
            @{@"t":@"D",@"c":@(0x44),@"u":@(1.0)}, @{@"t":@"F",@"c":@(0x46),@"u":@(1.0)},
            @{@"t":@"G",@"c":@(0x47),@"u":@(1.0)}, @{@"t":@"H",@"c":@(0x48),@"u":@(1.0)},
            @{@"t":@"J",@"c":@(0x4A),@"u":@(1.0)}, @{@"t":@"K",@"c":@(0x4B),@"u":@(1.0)},
            @{@"t":@"L",@"c":@(0x4C),@"u":@(1.0)}, @{@"t":@";",@"s":@":",@"c":@(0xBA),@"u":@(1.0)},
            @{@"t":@"'",@"s":@"\"",@"c":@(0xDE),@"u":@(1.0)}, @{@"t":@"Return",@"c":@(0x0D),@"u":@(1.90)}
        ],
        @[
            @{@"t":@"⇧",@"c":@(0xA0),@"u":@(2.35),@"m":@YES},
            @{@"t":@"Z",@"c":@(0x5A),@"u":@(1.0)}, @{@"t":@"X",@"c":@(0x58),@"u":@(1.0)},
            @{@"t":@"C",@"c":@(0x43),@"u":@(1.0)}, @{@"t":@"V",@"c":@(0x56),@"u":@(1.0)},
            @{@"t":@"B",@"c":@(0x42),@"u":@(1.0)}, @{@"t":@"N",@"c":@(0x4E),@"u":@(1.0)},
            @{@"t":@"M",@"c":@(0x4D),@"u":@(1.0)}, @{@"t":@",",@"s":@"<",@"c":@(0xBC),@"u":@(1.0)},
            @{@"t":@".",@"s":@">",@"c":@(0xBE),@"u":@(1.0)}, @{@"t":@"/",@"s":@"?",@"c":@(0xBF),@"u":@(1.0)},
            @{@"t":@"⇧",@"c":@(0xA0),@"u":@(2.35),@"m":@YES}
        ]
    ];

    for (NSInteger r = 0; r < upperRows.count; r++) {
        NSArray<NSDictionary *> *row = upperRows[r];
        CGFloat sumU = 0;
        for (NSDictionary *k in row) sumU += [k[@"u"] floatValue];
        CGFloat availW = mainTotalW - (row.count - 1) * gap;
        CGFloat x = pad;
        CGFloat y = rowY + r * (rowH + gap);
        for (NSDictionary *k in row) {
            CGFloat w = availW * ([k[@"u"] floatValue] / sumU);
            NNMagicKeyButton *btn = [self createKeyButtonWithTitle:k[@"t"]
                                                          subTitle:k[@"s"]
                                                           keyCode:[k[@"c"] shortValue]
                                                        isModifier:[k[@"m"] boolValue]
                                                        repeatable:[k[@"r"] boolValue]
                                                             frame:CGRectMake(x, y, w, rowH)];
            [_chassisView addSubview:btn];
            x += w + gap;
        }
    }

    // Row 5: Bottom modifiers + Space + flush Inverted-T Arrow Cluster
    CGFloat arrowClusterW = 132.0f;
    CGFloat leftBlockW = mainTotalW - arrowClusterW - gap;
    NSArray<NSDictionary *> *botSpecs = @[
        @{@"t":@"⌃",@"c":@(0xA2),@"u":@(1.15),@"m":@YES},
        @{@"t":@"⌥",@"c":@(0xA4),@"u":@(1.15),@"m":@YES},
        @{@"t":@"⌘",@"c":@(0x5B),@"u":@(1.45),@"m":@YES},
        @{@"t":@"Space",@"c":@(0x20),@"u":@(5.20),@"r":@YES},
        @{@"t":@"⌘",@"c":@(0x5B),@"u":@(1.35),@"m":@YES},
        @{@"t":@"⌥",@"c":@(0xA4),@"u":@(1.15),@"m":@YES}
    ];
    CGFloat botSumU = 0;
    for (NSDictionary *k in botSpecs) botSumU += [k[@"u"] floatValue];
    CGFloat botAvailW = leftBlockW - (botSpecs.count - 1) * gap;
    CGFloat bx = pad;
    CGFloat botY = rowY + 4 * (rowH + gap);
    for (NSDictionary *k in botSpecs) {
        CGFloat w = botAvailW * ([k[@"u"] floatValue] / botSumU);
        NNMagicKeyButton *btn = [self createKeyButtonWithTitle:k[@"t"]
                                                      subTitle:nil
                                                       keyCode:[k[@"c"] shortValue]
                                                    isModifier:[k[@"m"] boolValue]
                                                    repeatable:[k[@"r"] boolValue]
                                                         frame:CGRectMake(bx, botY, w, rowH)];
        [_chassisView addSubview:btn];
        bx += w + gap;
    }

    CGFloat aw = (arrowClusterW - 8.0f) / 3.0f;
    CGFloat halfH = (rowH - 3.0f) / 2.0f;
    [_chassisView addSubview:[self createKeyButtonWithTitle:@"←" subTitle:nil keyCode:0x25 isModifier:NO repeatable:YES frame:CGRectMake(bx, botY + halfH + 3.0f, aw, halfH)]];
    [_chassisView addSubview:[self createKeyButtonWithTitle:@"↑" subTitle:nil keyCode:0x26 isModifier:NO repeatable:YES frame:CGRectMake(bx + aw + 4.0f, botY, aw, halfH)]];
    [_chassisView addSubview:[self createKeyButtonWithTitle:@"↓" subTitle:nil keyCode:0x28 isModifier:NO repeatable:YES frame:CGRectMake(bx + aw + 4.0f, botY + halfH + 3.0f, aw, halfH)]];
    [_chassisView addSubview:[self createKeyButtonWithTitle:@"→" subTitle:nil keyCode:0x27 isModifier:NO repeatable:YES frame:CGRectMake(bx + (aw + 4.0f) * 2.0f, botY + halfH + 3.0f, aw, halfH)]];

    // Right side independent Magic Keyboard Numpad container (4x5, tall 2-row Enter!)
    CGFloat npStartX = pad + mainTotalW + 20.0f;
    _numpadContainer = [[UIView alloc] initWithFrame:CGRectMake(npStartX - 12.0f, rowY, kFullKbWidth - (npStartX - 12.0f), kBaseKbHeight - rowY)];
    [_chassisView addSubview:_numpadContainer];

    _numpadDivider = [[UIView alloc] initWithFrame:CGRectMake(2.0f, 4.0f, 1.0f, 5 * rowH + 4 * gap - 8.0f)];
    [_numpadContainer addSubview:_numpadDivider];

    CGFloat npU = 43.0f;
    NSArray<NSArray<NSDictionary *> *> *numRows = @[
        @[@{@"t":@"`",@"c":@(0xC0)}, @{@"t":@"=",@"c":@(0xBB)}, @{@"t":@"/",@"c":@(0x6F)}, @{@"t":@"*",@"c":@(0x6A)}],
        @[@{@"t":@"7",@"c":@(0x67)}, @{@"t":@"8",@"c":@(0x68)}, @{@"t":@"9",@"c":@(0x69)}, @{@"t":@"-",@"c":@(0x6D)}],
        @[@{@"t":@"4",@"c":@(0x64)}, @{@"t":@"5",@"c":@(0x65)}, @{@"t":@"6",@"c":@(0x66)}, @{@"t":@"+",@"c":@(0x6B)}],
        @[@{@"t":@"1",@"c":@(0x61)}, @{@"t":@"2",@"c":@(0x62)}, @{@"t":@"3",@"c":@(0x63)}, @{@"t":@"↵",@"c":@(0x0D),@"rh":@(2)}],
        @[@{@"t":@"0",@"c":@(0x60),@"cw":@(2)}, @{@"t":@".",@"c":@(0x6E)}]
    ];
    for (NSInteger r = 0; r < numRows.count; r++) {
        NSArray<NSDictionary *> *row = numRows[r];
        CGFloat x = 12.0f;
        CGFloat y = r * (rowH + gap);
        for (NSDictionary *k in row) {
            NSInteger cw = k[@"cw"] ? [k[@"cw"] integerValue] : 1;
            NSInteger rh = k[@"rh"] ? [k[@"rh"] integerValue] : 1;
            CGFloat w = cw * npU + (cw - 1) * gap;
            CGFloat h = rh * rowH + (rh - 1) * gap;
            NNMagicKeyButton *btn = [self createKeyButtonWithTitle:k[@"t"]
                                                          subTitle:nil
                                                           keyCode:[k[@"c"] shortValue]
                                                        isModifier:NO
                                                        repeatable:NO
                                                             frame:CGRectMake(x, y, w, h)];
            [_numpadContainer addSubview:btn];
            x += w + gap;
        }
    }
}

- (NNMagicKeyButton *)createKeyButtonWithTitle:(NSString *)title subTitle:(NSString *)subTitle keyCode:(short)code isModifier:(BOOL)isModifier repeatable:(BOOL)repeatable frame:(CGRect)frame {
    NNMagicKeyButton *btn = [[NNMagicKeyButton alloc] initWithFrame:frame mainTitle:title subTitle:subTitle vkCode:code isModifier:isModifier repeatable:repeatable];
    if (isModifier) {
        [btn addTarget:self action:@selector(modifierTouchDown:) forControlEvents:UIControlEventTouchDown];
        [btn addTarget:self action:@selector(modifierTouchUpInside:) forControlEvents:UIControlEventTouchUpInside];
        [btn addTarget:self action:@selector(modifierTouchCancel:) forControlEvents:UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
        [_modifierButtons addObject:btn];
    } else {
        [btn addTarget:self action:@selector(normalKeyTouchDown:) forControlEvents:UIControlEventTouchDown];
        [btn addTarget:self action:@selector(normalKeyTouchDragEnter:) forControlEvents:UIControlEventTouchDragEnter];
        [btn addTarget:self action:@selector(normalKeyTouchDragExit:) forControlEvents:UIControlEventTouchDragExit];
        [btn addTarget:self action:@selector(normalKeyTouchUpInside:) forControlEvents:UIControlEventTouchUpInside];
        [btn addTarget:self action:@selector(normalKeyTouchCancel:) forControlEvents:UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        [_normalButtons addObject:btn];
    }
    return btn;
}

- (BOOL)isLightTheme {
    return (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleLight);
}

- (char)currentModifierFlags {
    char flags = 0;
    for (NSNumber *n in _heldModifiers) {
        short c = [n shortValue];
        if (c == 0x5B) flags |= MODIFIER_META;
        else if (c == 0xA2) flags |= MODIFIER_CTRL;
        else if (c == 0xA4) flags |= MODIFIER_ALT;
        else if (c == 0xA0) flags |= MODIFIER_SHIFT;
    }
    return flags;
}

- (void)showPreviewBubbleForButton:(NNMagicKeyButton *)btn {
    if (btn.bounds.size.width > 92.0f || btn.bounds.size.height < 26.0f) {
        _keyPreviewBubble.hidden = YES;
        return;
    }
    CGRect frameInSelf = [btn convertRect:btn.bounds toView:self];
    CGFloat bw = 52.0f, bh = 52.0f;
    _keyPreviewBubble.frame = CGRectMake(CGRectGetMidX(frameInSelf) - bw / 2.0f, CGRectGetMinY(frameInSelf) - bh - 6.0f, bw, bh);
    _keyPreviewLabel.text = btn.mainTitle;
    _keyPreviewLabel.font = [UIFont systemFontOfSize:(btn.mainTitle.length > 2 ? 14.0f : 24.0f) weight:UIFontWeightSemibold];
    BOOL light = [self isLightTheme];
    _keyPreviewBubble.backgroundColor = light ? [UIColor whiteColor] : [UIColor colorWithRed:0.25 green:0.27 blue:0.31 alpha:1.0];
    _keyPreviewBubble.layer.borderColor = [[Utils nnAccentBlueColor] colorWithAlphaComponent:0.78f].CGColor;
    _keyPreviewLabel.textColor = light ? [UIColor colorWithWhite:0.08 alpha:1.0] : [UIColor whiteColor];
    _keyPreviewBubble.hidden = NO;
    [self bringSubviewToFront:_keyPreviewBubble];
    _keyPreviewBubble.transform = CGAffineTransformMakeScale(0.88f, 0.88f);
    [UIView animateWithDuration:0.06 animations:^{
        self->_keyPreviewBubble.transform = CGAffineTransformIdentity;
    }];
}

- (void)hidePreviewBubble {
    _keyPreviewBubble.hidden = YES;
}

- (void)stopRepeatTimers {
    [_repeatDelayTimer invalidate];
    _repeatDelayTimer = nil;
    [_repeatFireTimer invalidate];
    _repeatFireTimer = nil;
    _repeatingButton = nil;
}

- (void)emitSingleTapKeyCode:(short)code {
    char mods = [self currentModifierFlags];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        LiSendKeyboardEvent(code, KEY_ACTION_DOWN, mods);
        usleep(22 * 1000);
        LiSendKeyboardEvent(code, KEY_ACTION_UP, mods);
    });
}

- (void)modifierTouchDown:(NNMagicKeyButton *)sender {
    [_haptic impactOccurred];
    BOOL active = [_heldModifiers containsObject:@(sender.vkCode)];
    [sender applyLightTheme:[self isLightTheme] activeModifier:active pressed:YES];
}

- (void)modifierTouchUpInside:(NNMagicKeyButton *)sender {
    short code = sender.vkCode;
    NSNumber *keyObj = @(code);
    BOOL nowOn = ![_heldModifiers containsObject:keyObj];
    if (nowOn) {
        [_heldModifiers addObject:keyObj];
        LiSendKeyboardEvent(code, KEY_ACTION_DOWN, [self currentModifierFlags]);
    } else {
        [_heldModifiers removeObject:keyObj];
        LiSendKeyboardEvent(code, KEY_ACTION_UP, [self currentModifierFlags]);
    }
    [self refreshTheme];
}

- (void)modifierTouchCancel:(NNMagicKeyButton *)sender {
    BOOL active = [_heldModifiers containsObject:@(sender.vkCode)];
    [sender applyLightTheme:[self isLightTheme] activeModifier:active pressed:NO];
}

// Anti-mistouch: TouchDown gives immediate 3D visual + bubble + haptic; keystroke commits on TouchUpInside (unless hold-repeating)
- (void)normalKeyTouchDown:(NNMagicKeyButton *)sender {
    [self stopRepeatTimers];
    _repeatDidFire = NO;
    [_haptic impactOccurred];
    [sender applyLightTheme:[self isLightTheme] activeModifier:NO pressed:YES];
    [self showPreviewBubbleForButton:sender];

    if (sender.isRepeatableKey) {
        _repeatingButton = sender;
        _repeatDelayTimer = [NSTimer scheduledTimerWithTimeInterval:0.38 target:self selector:@selector(beginKeyRepeat:) userInfo:nil repeats:NO];
    }
}

- (void)beginKeyRepeat:(NSTimer *)timer {
    if (_repeatingButton == nil) return;
    _repeatDidFire = YES;
    [self emitSingleTapKeyCode:_repeatingButton.vkCode];
    _repeatFireTimer = [NSTimer scheduledTimerWithTimeInterval:0.065 target:self selector:@selector(fireKeyRepeat:) userInfo:nil repeats:YES];
}

- (void)fireKeyRepeat:(NSTimer *)timer {
    if (_repeatingButton == nil) {
        [self stopRepeatTimers];
        return;
    }
    [self emitSingleTapKeyCode:_repeatingButton.vkCode];
}

- (void)normalKeyTouchDragEnter:(NNMagicKeyButton *)sender {
    [sender applyLightTheme:[self isLightTheme] activeModifier:NO pressed:YES];
    [self showPreviewBubbleForButton:sender];
}

- (void)normalKeyTouchDragExit:(NNMagicKeyButton *)sender {
    [self stopRepeatTimers];
    [sender applyLightTheme:[self isLightTheme] activeModifier:NO pressed:NO];
    [self hidePreviewBubble];
}

- (void)normalKeyTouchUpInside:(NNMagicKeyButton *)sender {
    BOOL alreadyRepeated = (_repeatDidFire && _repeatingButton == sender);
    [self stopRepeatTimers];
    [sender applyLightTheme:[self isLightTheme] activeModifier:NO pressed:NO];
    [self hidePreviewBubble];
    if (!alreadyRepeated) {
        [self emitSingleTapKeyCode:sender.vkCode];
    }
}

- (void)normalKeyTouchCancel:(NNMagicKeyButton *)sender {
    [self stopRepeatTimers];
    [sender applyLightTheme:[self isLightTheme] activeModifier:NO pressed:NO];
    [self hidePreviewBubble];
}

- (void)releaseAllModifiers {
    [self stopRepeatTimers];
    [self hidePreviewBubble];
    for (NSNumber *n in [_heldModifiers copy]) {
        LiSendKeyboardEvent([n shortValue], KEY_ACTION_UP, 0);
    }
    [_heldModifiers removeAllObjects];
    [self refreshTheme];
}

- (void)refreshTheme {
    BOOL light = [self isLightTheme];
    _blurView.effect = [UIBlurEffect effectWithStyle:(light ? UIBlurEffectStyleSystemChromeMaterialLight : UIBlurEffectStyleSystemChromeMaterialDark)];
    _chassisView.backgroundColor = light
        ? [UIColor colorWithRed:0.87 green:0.885 blue:0.905 alpha:0.95]
        : [UIColor colorWithRed:0.125 green:0.132 blue:0.148 alpha:0.95];
    _chassisView.layer.borderColor = (light ? [UIColor colorWithWhite:1.0 alpha:0.85] : [UIColor colorWithWhite:1.0 alpha:0.16]).CGColor;
    self.layer.shadowOpacity = light ? 0.16f : 0.48f;

    UIColor *primary = light ? [UIColor colorWithWhite:0.14 alpha:1.0] : [UIColor colorWithWhite:0.92 alpha:1.0];
    UIColor *pillBg = light ? [UIColor colorWithWhite:0.0 alpha:0.08] : [UIColor colorWithWhite:1.0 alpha:0.11];
    _titleLabel.textColor = primary;
    _scaleLabel.textColor = primary;
    _scaleLabel.text = [NSString stringWithFormat:@"%d%%", (int)roundf([Utils floatingKeyboardScale] * 100.0f)];
    _numpadDivider.backgroundColor = light ? [UIColor colorWithWhite:0.0 alpha:0.14] : [UIColor colorWithWhite:1.0 alpha:0.14];

    for (UIButton *p in @[_minusBtn, _plusBtn, _numpadToggleBtn, _switchBtn, _closeBtn]) {
        p.backgroundColor = pillBg;
        [p setTitleColor:primary forState:UIControlStateNormal];
    }
    for (NNMagicKeyButton *b in _normalButtons) {
        [b applyLightTheme:light activeModifier:NO pressed:NO];
    }
    for (NNMagicKeyButton *b in _modifierButtons) {
        BOOL on = [_heldModifiers containsObject:@(b.vkCode)];
        [b applyLightTheme:light activeModifier:on pressed:NO];
    }
}

- (void)applyScale:(float)scale withinBounds:(CGRect)bounds {
    CGFloat baseW = [self activeBaseWidth];
    float clamped = MAX(0.7f, MIN(1.3f, scale));
    if (bounds.size.width > 0) {
        float maxFit = (bounds.size.width - 16.0f) / baseW;
        clamped = MIN(clamped, MAX(0.45f, maxFit));
    }
    _currentScale = clamped;
    self.transform = CGAffineTransformMakeScale(clamped, clamped);
    [self clampCenterWithinBounds:bounds];
    _scaleLabel.text = [NSString stringWithFormat:@"%d%%", (int)roundf([Utils floatingKeyboardScale] * 100.0f)];
}

- (void)setShowNumpad:(BOOL)show withinBounds:(CGRect)bounds {
    _showNumpad = show;
    [Utils setFloatingKeyboardShowNumpad:show];
    self.transform = CGAffineTransformIdentity;
    [self layoutForNumpadVisibility];
    [self applyScale:[Utils floatingKeyboardScale] withinBounds:bounds];
}

- (void)toggleNumpadTapped {
    BOOL next = !_showNumpad;
    [self setShowNumpad:next withinBounds:self.superview.bounds];
    if (self.onNumpadToggled) self.onNumpadToggled(next);
}

- (void)clampCenterWithinBounds:(CGRect)bounds {
    if (bounds.size.width <= 0 || bounds.size.height <= 0) return;
    CGFloat halfW = ([self activeBaseWidth] * _currentScale) / 2.0f;
    CGFloat halfH = (kBaseKbHeight * _currentScale) / 2.0f;
    CGFloat cx = MAX(halfW + 8, MIN(bounds.size.width - halfW - 8, self.center.x));
    CGFloat cy = MAX(halfH + 8, MIN(bounds.size.height - halfH - 8, self.center.y));
    self.center = CGPointMake(cx, cy);
}

- (void)handleHeaderDrag:(UIPanGestureRecognizer *)pan {
    if (pan.state == UIGestureRecognizerStateBegan) {
        _dragStartCenter = self.center;
    } else if (pan.state == UIGestureRecognizerStateChanged) {
        CGPoint t = [pan translationInView:self.superview];
        self.center = CGPointMake(_dragStartCenter.x + t.x, _dragStartCenter.y + t.y);
        [self clampCenterWithinBounds:self.superview.bounds];
    }
}

- (void)decreaseScale {
    float next = MAX(0.7f, roundf(([Utils floatingKeyboardScale] - 0.1f) * 10.0f) / 10.0f);
    [Utils setFloatingKeyboardScale:next];
    [self applyScale:next withinBounds:self.superview.bounds];
    if (self.onScaleChanged) self.onScaleChanged(next);
}

- (void)increaseScale {
    float next = MIN(1.3f, roundf(([Utils floatingKeyboardScale] + 0.1f) * 10.0f) / 10.0f);
    [Utils setFloatingKeyboardScale:next];
    [self applyScale:next withinBounds:self.superview.bounds];
    if (self.onScaleChanged) self.onScaleChanged(next);
}

- (void)switchToSystemTapped {
    if (self.onSwitchToSystemKeyboard) self.onSwitchToSystemKeyboard();
}

- (void)closeTapped {
    if (self.onClose) self.onClose();
}

@end
#endif

@implementation StreamView {
    OnScreenControls* onScreenControls;
    
    KeyboardInputField* keyInputField;
    BOOL isInputingText;
    NSMutableSet* keysDown;
    
    float streamAspectRatio;
    int videoScalingMode;

    // iOS 13.4 mouse support
    NSInteger lastMouseButtonMask;
    float lastMouseX;
    float lastMouseY;
    CGPoint lastScrollTranslation;
    
    UIResponder* touchHandler;
    
    id<UserInteractionDelegate> interactionDelegate;
    __weak ControllerSupport* controllerSupport;
    NSTimer* interactionTimer;
    BOOL hasUserInteracted;
#if !TARGET_OS_TV
    NSInteger lastHingeStatus;
    NNFloatingMacKeyboardView* floatingKeyboardView;
    BOOL threeFingerActive;
    BOOL threeFingerSwipeTriggered;
    CGFloat threeFingerStartX;
    CGFloat threeFingerStartY;
    CGFloat threeFingerMaxDrift;
    CFTimeInterval threeFingerStartTime;
#endif
    
    NSDictionary<NSString *, NSNumber *> *dictCodes;
}

- (void) setupStreamView:(ControllerSupport*)controllerSupport
     interactionDelegate:(id<UserInteractionDelegate>)interactionDelegate
                  config:(StreamConfiguration*)streamConfig {
    self->interactionDelegate = interactionDelegate;
    self->controllerSupport = controllerSupport;
    self->streamAspectRatio = (float)streamConfig.width / (float)streamConfig.height;
    
    TemporarySettings* settings = [[[DataManager alloc] init] getSettings];

    // The video can extend past our bounds when it's scaled to fill them
    self->videoScalingMode = settings.videoScalingMode;
    self.clipsToBounds = (videoScalingMode == VIDEO_SCALING_FILL);

    keysDown = [[NSMutableSet alloc] init];
    keyInputField = [[KeyboardInputField alloc] initWithFrame:CGRectZero];
    [keyInputField setKeyboardType:UIKeyboardTypeDefault];
    [keyInputField setAutocorrectionType:UITextAutocorrectionTypeNo];
    [keyInputField setAutocapitalizationType:UITextAutocapitalizationTypeNone];
    [keyInputField setSpellCheckingType:UITextSpellCheckingTypeNo];
#if !TARGET_OS_TV
    keyInputField.inputAssistantItem.leadingBarButtonGroups = @[];
    keyInputField.inputAssistantItem.trailingBarButtonGroups = @[];
#endif
    [self addSubview:keyInputField];
    
#if TARGET_OS_TV
    // tvOS requires RelativeTouchHandler to manage Apple Remote input
    self->touchHandler = [[RelativeTouchHandler alloc] initWithView:self];
#else
    // iOS uses RelativeTouchHandler or AbsoluteTouchHandler depending on user preference
    if (settings.absoluteTouchMode) {
        self->touchHandler = [[AbsoluteTouchHandler alloc] initWithView:self];
    }
    else {
        self->touchHandler = [[RelativeTouchHandler alloc] initWithView:self];
    }
    
    onScreenControls = [[OnScreenControls alloc] initWithView:self controllerSup:controllerSupport streamConfig:streamConfig];
    OnScreenControlsLevel level = (OnScreenControlsLevel)[settings.onscreenControls integerValue];
    if (settings.absoluteTouchMode) {
        Log(LOG_I, @"On-screen controls disabled in absolute touch mode");
        [onScreenControls setLevel:OnScreenControlsLevelOff];
    }
    else if (level == OnScreenControlsLevelAuto) {
        [controllerSupport initAutoOnScreenControlMode:onScreenControls];
    }
    else {
        Log(LOG_I, @"Setting manual on-screen controls level: %d", (int)level);
        [onScreenControls setLevel:level];
    }
    
    // It would be nice to just use GCMouse,
    // but unfortunately that isn't possible today. GCMouse doesn't recognize many
    // mice correctly, but UIKit does. We will register for both and ignore UIKit
    // events if a GCMouse is connected.
    [self addInteraction:[[UIPointerInteraction alloc] initWithDelegate:self]];
    
    UIPanGestureRecognizer *discreteMouseWheelRecognizer = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(mouseWheelMovedDiscrete:)];
    discreteMouseWheelRecognizer.maximumNumberOfTouches = 0;
    discreteMouseWheelRecognizer.allowedScrollTypesMask = UIScrollTypeMaskDiscrete;
    discreteMouseWheelRecognizer.allowedTouchTypes = @[@(UITouchTypeIndirectPointer)];
    [self addGestureRecognizer:discreteMouseWheelRecognizer];
    
    UIPanGestureRecognizer *continuousMouseWheelRecognizer = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(mouseWheelMovedContinuous:)];
    continuousMouseWheelRecognizer.maximumNumberOfTouches = 0;
    continuousMouseWheelRecognizer.allowedScrollTypesMask = UIScrollTypeMaskContinuous;
    continuousMouseWheelRecognizer.allowedTouchTypes = @[@(UITouchTypeIndirectPointer)];
    [self addGestureRecognizer:continuousMouseWheelRecognizer];
    
    UIHoverGestureRecognizer *stylusHoverRecognizer = [[UIHoverGestureRecognizer alloc] initWithTarget:self action:@selector(sendStylusHoverEvent:)];
    stylusHoverRecognizer.allowedTouchTypes = @[@(UITouchTypePencil)];
    [self addGestureRecognizer:stylusHoverRecognizer];
#if defined(__IPHONE_27_1) && __IPHONE_OS_VERSION_MAX_ALLOWED >= __IPHONE_27_1
    if (@available(iOS 27.1, *)) {
        lastHingeStatus = UIHingeStatusUnknown;
        __weak typeof(self) weakSelf = self;
        UIHingeInteraction *hingeInteraction = [[UIHingeInteraction alloc] initWithUpdateHandler:^(UIHingeInteraction *interaction, UIHingeInteractionUpdate *update) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (strongSelf == nil) {
                return;
            }
            UIHingeStatus status = update.hinge != nil ? update.hinge.status : UIHingeStatusUnknown;
            if (status != strongSelf->lastHingeStatus) {
                strongSelf->lastHingeStatus = status;
                [strongSelf->onScreenControls updateLayout];
            }
        }];
        [self addInteraction:hingeInteraction];
    }
#endif
#endif
    
    // This is critical to ensure keyboard events are delivered to this
    // StreamView and not our parent UIView, especially on tvOS.
    [self becomeFirstResponder];
}

- (void)startInteractionTimer {
    // Restart user interaction tracking
    hasUserInteracted = NO;
    
    BOOL timerAlreadyRunning = interactionTimer != nil;
    
    // Start/restart the timer
    [interactionTimer invalidate];
    interactionTimer = [NSTimer scheduledTimerWithTimeInterval:2.0
                        target:self
                        selector:@selector(interactionTimerExpired:)
                        userInfo:nil
                        repeats:NO];
    
    // Notify the delegate if this was a new user interaction
    if (!timerAlreadyRunning) {
        [interactionDelegate userInteractionBegan];
    }
}

- (void)interactionTimerExpired:(NSTimer *)timer {
    if (!hasUserInteracted) {
        // User has finished touching the screen
        interactionTimer = nil;
        [interactionDelegate userInteractionEnded];
    }
    else {
        // User is still touching the screen. Restart the timer.
        [self startInteractionTimer];
    }
}

- (void) showOnScreenControls {
#if !TARGET_OS_TV
    [onScreenControls show];
#endif
}

- (OnScreenControlsLevel) getCurrentOscState {
    if (onScreenControls == nil) {
        return OnScreenControlsLevelOff;
    }
    else {
        return [onScreenControls getLevel];
    }
}

- (CGSize) getVideoAreaSize {
    if (streamAspectRatio <= 0) {
        // Not set up yet
        return self.bounds.size;
    }

    switch (videoScalingMode) {
        case VIDEO_SCALING_STRETCH:
            // Fill our bounds, distorting the video if the aspect ratios differ
            return self.bounds.size;

        case VIDEO_SCALING_FILL:
            // Fill our bounds while preserving the aspect ratio, cropping the edges
            // of the video that don't fit (like the sides of a 16:9 stream on the
            // inner display of iPhone Duo)
            if (self.bounds.size.width > self.bounds.size.height * streamAspectRatio) {
                return CGSizeMake(self.bounds.size.width, self.bounds.size.width / streamAspectRatio);
            } else {
                return CGSizeMake(self.bounds.size.height * streamAspectRatio, self.bounds.size.height);
            }

        case VIDEO_SCALING_FIT:
        default:
            if (self.bounds.size.width > self.bounds.size.height * streamAspectRatio) {
                return CGSizeMake(self.bounds.size.height * streamAspectRatio, self.bounds.size.height);
            } else {
                return CGSizeMake(self.bounds.size.width, self.bounds.size.width / streamAspectRatio);
            }
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];

    // Our size can change mid-stream (rotation, iPad multitasking, or folding and
    // unfolding a foldable like iPhone Duo), so keep the video layer sized to the
    // same video region that we use for mapping touch and mouse input.
    CGSize videoSize = [self getVideoAreaSize];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (CALayer* layer in self.layer.sublayers) {
        if ([layer isKindOfClass:[AVSampleBufferDisplayLayer class]]) {
            layer.position = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
            layer.bounds = CGRectMake(0, 0, videoSize.width, videoSize.height);
        }
    }
    [CATransaction commit];

#if !TARGET_OS_TV
    [onScreenControls updateLayout];
    if (floatingKeyboardView != nil && !floatingKeyboardView.hidden) {
        [floatingKeyboardView applyScale:[Utils floatingKeyboardScale] withinBounds:self.bounds];
    }
#endif
}

#if !TARGET_OS_TV
- (void)setAbsoluteTouchModeEnabled:(BOOL)absolute {
    if (absolute) {
        self->touchHandler = [[AbsoluteTouchHandler alloc] initWithView:self];
        [onScreenControls setLevel:OnScreenControlsLevelOff];
    } else {
        self->touchHandler = [[RelativeTouchHandler alloc] initWithView:self];
    }
}

- (void)ensureFloatingKeyboardCreated {
    if (floatingKeyboardView != nil) {
        return;
    }
    floatingKeyboardView = [[NNFloatingMacKeyboardView alloc] init];
    floatingKeyboardView.hidden = YES;
    floatingKeyboardView.center = CGPointMake(self.bounds.size.width / 2.0f, self.bounds.size.height - 150.0f);
    __weak typeof(self) weakSelf = self;
    floatingKeyboardView.onClose = ^{
        [weakSelf hideFloatingKeyboard];
    };
    floatingKeyboardView.onSwitchToSystemKeyboard = ^{
        [Utils setKeyboardMode:0];
        [weakSelf hideFloatingKeyboard];
        [weakSelf openSystemKeyboard];
    };
    [self addSubview:floatingKeyboardView];
    [floatingKeyboardView applyScale:[Utils floatingKeyboardScale] withinBounds:self.bounds];
}

- (void)openSystemKeyboard {
    Log(LOG_D, @"Opening system keyboard");
    keyInputField.delegate = self;
    keyInputField.text = @"0";
    keyInputField.inputAccessoryView = [self createMacKeyboardAccessoryBar];
    [keyInputField becomeFirstResponder];
    [keyInputField addTarget:self action:@selector(onKeyboardPressed:) forControlEvents:UIControlEventEditingChanged];
    [keyInputField.undoManager disableUndoRegistration];
    isInputingText = true;
}

- (void)closeSystemKeyboard {
    Log(LOG_D, @"Closing system keyboard");
    [keyInputField resignFirstResponder];
    isInputingText = false;
    [self nudgeCursorAwake:NO];
}

- (void)showFloatingKeyboard {
    [self closeSystemKeyboard];
    [self ensureFloatingKeyboardCreated];
    [floatingKeyboardView setShowNumpad:[Utils floatingKeyboardShowNumpad] withinBounds:self.bounds];
    [floatingKeyboardView refreshTheme];
    [floatingKeyboardView applyScale:[Utils floatingKeyboardScale] withinBounds:self.bounds];
    floatingKeyboardView.hidden = NO;
    [self bringSubviewToFront:floatingKeyboardView];
}

- (void)hideFloatingKeyboard {
    if (floatingKeyboardView != nil) {
        [floatingKeyboardView releaseAllModifiers];
        floatingKeyboardView.hidden = YES;
        [self nudgeCursorAwake:NO];
    }
}

- (void)setFloatingKeyboardShowNumpad:(BOOL)show {
    [Utils setFloatingKeyboardShowNumpad:show];
    if (floatingKeyboardView != nil) {
        [floatingKeyboardView setShowNumpad:show withinBounds:self.bounds];
    }
}

- (void)nudgeCursorAwake:(BOOL)strongShake {
    if (strongShake) {
        // Force macOS cursor visible: recenter via absolute position event + shake
        CGSize videoSize = [self getVideoAreaSize];
        LiSendMousePositionEvent(videoSize.width / 2.0f, videoSize.height / 2.0f, videoSize.width, videoSize.height);
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
            for (int i = 0; i < 3; i++) {
                usleep(22 * 1000);
                LiSendMouseMoveEvent(26, 0);
                usleep(22 * 1000);
                LiSendMouseMoveEvent(-26, 0);
            }
        });
    } else {
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
            LiSendMouseMoveEvent(8, 0);
            usleep(20 * 1000);
            LiSendMouseMoveEvent(-8, 0);
        });
    }
}

- (void)toggleKeyboardVisibility {
    if ([Utils keyboardMode] == 1) {
        if (floatingKeyboardView != nil && !floatingKeyboardView.hidden) {
            [self hideFloatingKeyboard];
        } else {
            [self showFloatingKeyboard];
        }
    } else {
        if (isInputingText) {
            [self closeSystemKeyboard];
        } else {
            [self hideFloatingKeyboard];
            [self openSystemKeyboard];
        }
    }
}

- (void)applyKeyboardModeFromPreferences {
    BOOL anyVisible = isInputingText || (floatingKeyboardView != nil && !floatingKeyboardView.hidden);
    if (!anyVisible) {
        return;
    }
    if ([Utils keyboardMode] == 1) {
        [self showFloatingKeyboard];
    } else {
        [self hideFloatingKeyboard];
        [self openSystemKeyboard];
    }
}

- (void)updateFloatingKeyboardScale:(float)scale {
    [Utils setFloatingKeyboardScale:scale];
    if (floatingKeyboardView != nil) {
        [floatingKeyboardView applyScale:scale withinBounds:self.bounds];
    }
}

- (void)sendMacSpaceSwitchDirectionRight:(BOOL)goRight {
    // macOS Spaces / Fullscreen App switch: Control + Right / Control + Left
    short arrowKey = goRight ? 0x27 : 0x25;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        LiSendKeyboardEvent(0xA2, KEY_ACTION_DOWN, MODIFIER_CTRL);
        usleep(25 * 1000);
        LiSendKeyboardEvent(arrowKey, KEY_ACTION_DOWN, MODIFIER_CTRL);
        usleep(45 * 1000);
        LiSendKeyboardEvent(arrowKey, KEY_ACTION_UP, MODIFIER_CTRL);
        usleep(25 * 1000);
        LiSendKeyboardEvent(0xA2, KEY_ACTION_UP, 0);
    });
}
#endif

- (CGPoint) adjustCoordinatesForVideoArea:(CGPoint)point {
    // These are now relative to the StreamView, however we need to scale them
    // further to make them relative to the actual video portion.
    float x = point.x - self.bounds.origin.x;
    float y = point.y - self.bounds.origin.y;
    
    // For some reason, we don't seem to always get to the bounds of the window
    // so we'll subtract 1 pixel if we're to the left/below of the origin and
    // and add 1 pixel if we're to the right/above. It should be imperceptible
    // to the user but it will allow activation of gestures that require contact
    // with the edge of the screen (like Aero Snap).
    if (x < self.bounds.size.width / 2) {
        x--;
    }
    else {
        x++;
    }
    if (y < self.bounds.size.height / 2) {
        y--;
    }
    else {
        y++;
    }
    
    // The video is centered in our bounds (see layoutSubviews)
    CGSize videoSize = [self getVideoAreaSize];
    CGPoint videoOrigin = CGPointMake(self.bounds.size.width / 2 - videoSize.width / 2,
                                      self.bounds.size.height / 2 - videoSize.height / 2);
    
    // Confine the cursor to the video region. We don't just discard events outside
    // the region because we won't always get one exactly when the mouse leaves the region.
    return CGPointMake(MIN(MAX(x, videoOrigin.x), videoOrigin.x + videoSize.width) - videoOrigin.x,
                       MIN(MAX(y, videoOrigin.y), videoOrigin.y + videoSize.height) - videoOrigin.y);
}

#if !TARGET_OS_TV

- (uint16_t)getRotationFromAzimuthAngle:(float)azimuthAngle {
    // iOS reports azimuth of 0 when the stylus is pointing west, but Moonlight expects
    // rotation of 0 to mean the stylus is pointing north. Rotate the azimuth angle
    // clockwise by 90 degrees to convert from iOS to Moonlight rotation conventions.
    int32_t rotationAngle = (azimuthAngle - M_PI_2) * (180.f / M_PI);
    if (rotationAngle < 0) {
        rotationAngle += 360;
    }
    return (uint16_t)rotationAngle;
}

- (uint8_t)getTiltFromAltitudeAngle:(float)altitudeAngle {
    // iOS reports an altitude of 0 when the stylus is parallel to the touch surface,
    // while Moonlight expects a tilt of 0 when the stylus is perpendicular to the surface.
    // Subtract the tilt angle from 90 to convert from iOS to Moonlight tilt conventions.
    uint8_t altitudeDegs = abs((int16_t)(altitudeAngle * (180.f / M_PI)));
    return 90 - MIN(90, altitudeDegs);
}

- (BOOL)sendStylusEvent:(UITouch*)event {
    uint8_t type;
    
    // Don't touch stylus events if the host doesn't support them. We want to pass
    // them as normal touches for legacy hosts that don't understand pen events.
    if (!(LiGetHostFeatureFlags() & LI_FF_PEN_TOUCH_EVENTS)) {
        return NO;
    }
    
    switch (event.phase) {
        case UITouchPhaseBegan:
            type = LI_TOUCH_EVENT_DOWN;
            break;
        case UITouchPhaseMoved:
            type = LI_TOUCH_EVENT_MOVE;
            break;
        case UITouchPhaseEnded:
            type = LI_TOUCH_EVENT_UP;
            break;
        case UITouchPhaseCancelled:
            type = LI_TOUCH_EVENT_CANCEL;
            break;
        default:
            return YES;
    }

    CGPoint location = [self adjustCoordinatesForVideoArea:[event locationInView:self]];
    CGSize videoSize = [self getVideoAreaSize];
    
    return LiSendPenEvent(type, LI_TOOL_TYPE_PEN, 0, location.x / videoSize.width, location.y / videoSize.height,
                          (event.force / event.maximumPossibleForce) / sin(event.altitudeAngle),
                          0.0f, 0.0f,
                          [self getRotationFromAzimuthAngle:[event azimuthAngleInView:self]],
                          [self getTiltFromAltitudeAngle:event.altitudeAngle]) != LI_ERR_UNSUPPORTED;
}

- (void)sendStylusHoverEvent:(UIHoverGestureRecognizer*)gesture {
    uint8_t type;
    
    switch (gesture.state) {
        case UIGestureRecognizerStateBegan:
        case UIGestureRecognizerStateChanged:
            type = LI_TOUCH_EVENT_HOVER;
            break;

        case UIGestureRecognizerStateEnded:
            type = LI_TOUCH_EVENT_HOVER_LEAVE;
            break;

        default:
            return;
    }

    CGPoint location = [self adjustCoordinatesForVideoArea:[gesture locationInView:self]];
    CGSize videoSize = [self getVideoAreaSize];
    
    float distance = gesture.zOffset;
    uint16_t rotationAngle = [self getRotationFromAzimuthAngle:[gesture azimuthAngleInView:self]];
    uint8_t tiltAngle = [self getTiltFromAltitudeAngle:gesture.altitudeAngle];
    
    LiSendPenEvent(type, LI_TOOL_TYPE_PEN, 0, location.x / videoSize.width, location.y / videoSize.height,
                   distance, 0.0f, 0.0f, rotationAngle, tiltAngle);
}

#endif

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {
    if ([self handleMouseButtonEvent:BUTTON_ACTION_PRESS
                          forTouches:touches
                           withEvent:event]) {
        // If it's a mouse event, we're done
        return;
    }
    
    Log(LOG_D, @"Touch down");
    
    // Notify of user interaction and start expiration timer
    [self startInteractionTimer];
    
#if !TARGET_OS_TV
    // Ignore touches that land inside the visible floating keyboard panel
    if (floatingKeyboardView != nil && !floatingKeyboardView.hidden) {
        for (UITouch *t in touches) {
            if (CGRectContainsPoint(floatingKeyboardView.frame, [t locationInView:self])) {
                return;
            }
        }
    }
    for (UITouch* touch in touches) {
        if (touch.type == UITouchTypePencil) {
            if ([self sendStylusEvent:touch]) {
                return;
            }
        }
    }
#endif
    
    if (![onScreenControls handleTouchDownEvent:touches]) {
        [touchHandler touchesBegan:touches withEvent:event];
        
        if ([[event allTouches] count] == 3) {
#if !TARGET_OS_TV
            threeFingerActive = YES;
            threeFingerSwipeTriggered = NO;
            threeFingerMaxDrift = 0.0f;
            threeFingerStartTime = CACurrentMediaTime();
            CGFloat sumX = 0, sumY = 0;
            for (UITouch *t in [event allTouches]) {
                CGPoint p = [t locationInView:self];
                sumX += p.x;
                sumY += p.y;
            }
            threeFingerStartX = sumX / 3.0f;
            threeFingerStartY = sumY / 3.0f;
#else
            if (isInputingText) {
                [keyInputField resignFirstResponder];
                isInputingText = false;
            } else {
                keyInputField.delegate = self;
                keyInputField.text = @"0";
                [keyInputField becomeFirstResponder];
                [keyInputField addTarget:self action:@selector(onKeyboardPressed:) forControlEvents:UIControlEventEditingChanged];
                [keyInputField.undoManager disableUndoRegistration];
                isInputingText = true;
            }
#endif
        }
    }
}

#if !TARGET_OS_TV
- (UIView *)createMacKeyboardAccessoryBar {
    CGFloat barHeight = 44.0f;
    BOOL light = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleLight);
    UIInputView *container = [[UIInputView alloc] initWithFrame:CGRectMake(0, 0, self.bounds.size.width, barHeight) inputViewStyle:UIInputViewStyleKeyboard];
    container.allowsSelfSizing = YES;
    container.translatesAutoresizingMaskIntoConstraints = NO;
    [container.heightAnchor constraintEqualToConstant:barHeight].active = YES;
    container.backgroundColor = [UIColor clearColor];

    UIVisualEffectView *blurView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:(light ? UIBlurEffectStyleSystemChromeMaterialLight : UIBlurEffectStyleSystemChromeMaterialDark)]];
    blurView.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:blurView];
    [NSLayoutConstraint activateConstraints:@[
        [blurView.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [blurView.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [blurView.topAnchor constraintEqualToAnchor:container.topAnchor],
        [blurView.bottomAnchor constraintEqualToAnchor:container.bottomAnchor],
    ]];

    UIView *topBorder = [[UIView alloc] init];
    topBorder.translatesAutoresizingMaskIntoConstraints = NO;
    topBorder.backgroundColor = light ? [UIColor colorWithWhite:0.0 alpha:0.10] : [UIColor colorWithWhite:1.0 alpha:0.15];
    [container addSubview:topBorder];
    [NSLayoutConstraint activateConstraints:@[
        [topBorder.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [topBorder.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [topBorder.topAnchor constraintEqualToAnchor:container.topAnchor],
        [topBorder.heightAnchor constraintEqualToConstant:0.5f],
    ]];

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.showsHorizontalScrollIndicator = NO;
    scroll.showsVerticalScrollIndicator = NO;
    [container addSubview:scroll];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:container.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:container.bottomAnchor],
    ]];

    NSArray<NSDictionary *> *items = @[
        @{@"title": @"完成",  @"code": @(0x00), @"toggle": @NO,  @"width": @(46), @"accent": @YES},
        @{@"title": @"Esc",  @"code": @(0x1B), @"toggle": @NO,  @"width": @(40)},
        @{@"title": @"Tab",  @"code": @(0x09), @"toggle": @NO,  @"width": @(40)},
        @{@"title": @"1",    @"code": @(0x31), @"toggle": @NO,  @"width": @(32)},
        @{@"title": @"2",    @"code": @(0x32), @"toggle": @NO,  @"width": @(32)},
        @{@"title": @"3",    @"code": @(0x33), @"toggle": @NO,  @"width": @(32)},
        @{@"title": @"4",    @"code": @(0x34), @"toggle": @NO,  @"width": @(32)},
        @{@"title": @"5",    @"code": @(0x35), @"toggle": @NO,  @"width": @(32)},
        @{@"title": @"6",    @"code": @(0x36), @"toggle": @NO,  @"width": @(32)},
        @{@"title": @"7",    @"code": @(0x37), @"toggle": @NO,  @"width": @(32)},
        @{@"title": @"8",    @"code": @(0x38), @"toggle": @NO,  @"width": @(32)},
        @{@"title": @"9",    @"code": @(0x39), @"toggle": @NO,  @"width": @(32)},
        @{@"title": @"0",    @"code": @(0x30), @"toggle": @NO,  @"width": @(32)},
        @{@"title": @"⌃",    @"code": @(0xA2), @"toggle": @YES, @"width": @(36)},
        @{@"title": @"⌥",    @"code": @(0xA4), @"toggle": @YES, @"width": @(36)},
        @{@"title": @"⌘",    @"code": @(0x5B), @"toggle": @YES, @"width": @(38)},
        @{@"title": @"⇧",    @"code": @(0xA0), @"toggle": @YES, @"width": @(36)},
        @{@"title": @"Del",  @"code": @(0x2E), @"toggle": @NO,  @"width": @(40)},
        @{@"title": @"←",    @"code": @(0x25), @"toggle": @NO,  @"width": @(32)},
        @{@"title": @"↑",    @"code": @(0x26), @"toggle": @NO,  @"width": @(32)},
        @{@"title": @"↓",    @"code": @(0x28), @"toggle": @NO,  @"width": @(32)},
        @{@"title": @"→",    @"code": @(0x27), @"toggle": @NO,  @"width": @(32)},
    ];

    CGFloat x = 8.0f;
    CGFloat btnHeight = 32.0f;
    CGFloat y = (barHeight - btnHeight) / 2.0f;
    CGFloat spacing = 6.0f;
    UIColor *normalBg = light ? [UIColor colorWithWhite:0.99 alpha:0.98] : [UIColor colorWithRed:0.215 green:0.225 blue:0.25 alpha:0.98];
    UIColor *normalText = light ? [UIColor colorWithWhite:0.12 alpha:1.0] : [UIColor whiteColor];
    UIColor *borderColor = light ? [UIColor colorWithWhite:0.0 alpha:0.12] : [UIColor colorWithWhite:1.0 alpha:0.16];
    UIColor *accentBlue = [Utils nnAccentBlueColor];

    for (NSDictionary *item in items) {
        CGFloat w = [item[@"width"] floatValue];
        NSInteger keyCode = [item[@"code"] integerValue];
        BOOL isToggleable = [item[@"toggle"] boolValue];
        BOOL isAccent = [item[@"accent"] boolValue];

        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.frame = CGRectMake(x, y, w, btnHeight);
        [button setTitle:item[@"title"] forState:UIControlStateNormal];
        [button setTitleColor:(isAccent ? [UIColor whiteColor] : normalText) forState:UIControlStateNormal];
        button.titleLabel.font = [UIFont systemFontOfSize:13.0f weight:UIFontWeightMedium];
        button.backgroundColor = isAccent ? accentBlue : normalBg;
        button.layer.cornerRadius = 7.0f;
        button.layer.cornerCurve = kCACornerCurveContinuous;
        button.layer.borderWidth = 0.6f;
        button.layer.borderColor = (isAccent ? [UIColor colorWithWhite:1.0 alpha:0.25] : borderColor).CGColor;
        button.layer.shadowColor = [UIColor blackColor].CGColor;
        button.layer.shadowOffset = CGSizeMake(0, 1.5f);
        button.layer.shadowRadius = 0.5f;
        button.layer.shadowOpacity = light ? 0.18f : 0.45f;

        [button addTarget:self action:@selector(toolbarButtonTouchDown:) forControlEvents:UIControlEventTouchDown];
        [button addTarget:self action:@selector(toolbarButtonTouchReset:) forControlEvents:UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
        [button addTarget:self action:@selector(toolbarButtonClicked:) forControlEvents:UIControlEventTouchUpInside];
        objc_setAssociatedObject(button, "keyCode", @(keyCode), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(button, "isToggleable", @(isToggleable), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(button, "isOn", @(NO), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(button, "normalBg", isAccent ? accentBlue : normalBg, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(button, "normalText", isAccent ? [UIColor whiteColor] : normalText, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

        [scroll addSubview:button];
        x += w + spacing;
    }

    scroll.contentSize = CGSizeMake(x + 4.0f, barHeight);
    return container;
}

- (void)toolbarButtonTouchDown:(UIButton *)sender {
    sender.transform = CGAffineTransformMakeTranslation(0, 1.2f);
    sender.alpha = 0.78f;
}

- (void)toolbarButtonTouchReset:(UIButton *)sender {
    sender.transform = CGAffineTransformIdentity;
    sender.alpha = 1.0f;
}

- (char)activeToolbarModifierFlags {
    char flags = 0;
    for (NSNumber *keyNum in keysDown) {
        short code = [keyNum shortValue];
        if (code == 0x5B) {
            flags |= MODIFIER_META;
        } else if (code == 0xA2) {
            flags |= MODIFIER_CTRL;
        } else if (code == 0xA4) {
            flags |= MODIFIER_ALT;
        } else if (code == 0xA0) {
            flags |= MODIFIER_SHIFT;
        }
    }
    return flags;
}
#endif

- (void)toolbarButtonClicked:(UIButton *)sender {
    sender.transform = CGAffineTransformIdentity;
    sender.alpha = 1.0f;
    BOOL isToggleable = [objc_getAssociatedObject(sender, "isToggleable") boolValue];
    BOOL isOn = [objc_getAssociatedObject(sender, "isOn") boolValue];
    if (isToggleable) {
        isOn = !isOn;
        UIColor *normalBg = objc_getAssociatedObject(sender, "normalBg") ?: [UIColor colorWithWhite:0.15 alpha:0.95];
        UIColor *normalText = objc_getAssociatedObject(sender, "normalText") ?: [UIColor whiteColor];
        sender.backgroundColor = isOn
            ? [UIColor colorWithRed:0.04 green:0.52 blue:1.0 alpha:1.0]
            : normalBg;
        [sender setTitleColor:(isOn ? [UIColor whiteColor] : normalText) forState:UIControlStateNormal];
    }
    objc_setAssociatedObject(sender, "isOn", @(isOn), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    short keyCode = [objc_getAssociatedObject(sender, "keyCode") shortValue];
    if (!keyCode) {
        [keyInputField resignFirstResponder];
        isInputingText = false;
    }
    else {
        if (isToggleable) {
            if (isOn) {
                [keysDown addObject:@(keyCode)];
#if !TARGET_OS_TV
                char mods = [self activeToolbarModifierFlags];
#else
                char mods = 0;
#endif
                LiSendKeyboardEvent(keyCode, KEY_ACTION_DOWN, mods);
            } else {
                [keysDown removeObject:@(keyCode)];
#if !TARGET_OS_TV
                char mods = [self activeToolbarModifierFlags];
#else
                char mods = 0;
#endif
                LiSendKeyboardEvent(keyCode, KEY_ACTION_UP, mods);
            }
        }
        else {
#if !TARGET_OS_TV
            char mods = [self activeToolbarModifierFlags];
#else
            char mods = 0;
#endif
            dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
                LiSendKeyboardEvent(keyCode, KEY_ACTION_DOWN, mods);
                usleep(50 * 1000);
                LiSendKeyboardEvent(keyCode, KEY_ACTION_UP, mods);
            });
        }
    }
}

- (BOOL)handleMouseButtonEvent:(int)buttonAction forTouches:(NSSet *)touches withEvent:(UIEvent *)event {
#if !TARGET_OS_TV
    UITouch* touch = [touches anyObject];
    if (touch.type == UITouchTypeIndirectPointer) {
        // iPhone only supports mice through AssistiveTouch, which doesn't always
        // give us the mouse buttons through GCMouse. Use these button events until
        // GCMouse delivers one, so each click isn't sent to the host twice.
        if ([GCMouse current] != nil &&
            ([UIDevice currentDevice].userInterfaceIdiom != UIUserInterfaceIdiomPhone ||
             [controllerSupport hasReceivedMouseButtonEvents])) {
            // We'll handle this with GCMouse. Do nothing here.
            return YES;
        }
        
        UIEventButtonMask normalizedButtonMask;
        
        // iOS 14+ includes the released button in the buttonMask for the release
        // event. Normalize that behavior here.
        if (buttonAction == BUTTON_ACTION_RELEASE) {
            normalizedButtonMask = lastMouseButtonMask & ~event.buttonMask;
        }
        else {
            normalizedButtonMask = event.buttonMask;
        }
        
        UIEventButtonMask changedButtons = lastMouseButtonMask ^ normalizedButtonMask;
                    
        for (int i = BUTTON_LEFT; i <= BUTTON_X2; i++) {
            UIEventButtonMask buttonFlag;
            
            switch (i) {
                // Right and Middle are reversed from what iOS uses
                case BUTTON_RIGHT:
                    buttonFlag = UIEventButtonMaskForButtonNumber(2);
                    break;
                case BUTTON_MIDDLE:
                    buttonFlag = UIEventButtonMaskForButtonNumber(3);
                    break;
                    
                default:
                    buttonFlag = UIEventButtonMaskForButtonNumber(i);
                    break;
            }
            
            if (changedButtons & buttonFlag) {
                LiSendMouseButtonEvent(buttonAction, i);
            }
        }
        
        lastMouseButtonMask = normalizedButtonMask;
        return YES;
    }
#endif
    
    return NO;
}

- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event {
#if !TARGET_OS_TV
    for (UITouch* touch in touches) {
        if (touch.type == UITouchTypePencil) {
            if ([self sendStylusEvent:touch]) {
                return;
            }
        }
    }
    
    UITouch *touch = [touches anyObject];
    if (touch.type == UITouchTypeIndirectPointer) {
        if ([GCMouse current] != nil) {
            // We'll handle this with GCMouse. Do nothing here.
            return;
        }
        
        // We must handle this event to properly support
        // drags while the middle, X1, or X2 mouse buttons are
        // held down. For some reason, left and right buttons
        // don't require this, but we do it anyway for them too.
        // Cursor movement without a button held down is handled
        // in pointerInteraction:regionForRequest:defaultRegion.
        [self updateCursorLocation:[touch locationInView:self] isMouse:YES];
        return;
    }
#endif
    
    hasUserInteracted = YES;

#if !TARGET_OS_TV
    if (threeFingerActive && !threeFingerSwipeTriggered && [[event allTouches] count] == 3) {
        CGFloat sumX = 0, sumY = 0;
        for (UITouch *t in [event allTouches]) {
            CGPoint p = [t locationInView:self];
            sumX += p.x;
            sumY += p.y;
        }
        CGFloat dx = (sumX / 3.0f) - threeFingerStartX;
        CGFloat dy = (sumY / 3.0f) - threeFingerStartY;
        CGFloat drift = hypotf(dx, dy);
        if (drift > threeFingerMaxDrift) {
            threeFingerMaxDrift = drift;
        }
        if (fabs(dx) >= 55.0f && fabs(dx) > fabs(dy) * 1.4f) {
            threeFingerSwipeTriggered = YES;
            // Natural direction: swipe left -> next fullscreen space (Ctrl+Right); swipe right -> previous (Ctrl+Left)
            [self sendMacSpaceSwitchDirectionRight:(dx < 0)];
        }
    }
#endif
    
    if (![onScreenControls handleTouchMovedEvent:touches]) {
        [touchHandler touchesMoved:touches withEvent:event];
    }
}

- (void)pressesBegan:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    BOOL handled = NO;
    
    for (UIPress* press in presses) {
        // For now, we'll treated it as handled if we handle at least one of the
        // UIPress events inside the set.
        if ([KeyboardSupport sendKeyEventForPress:press down:YES]) {
            // This will prevent the legacy UITextField from receiving the event
            handled = YES;
        }
    }
    
    if (!handled) {
        [super pressesBegan:presses withEvent:event];
    }
}

- (void)pressesEnded:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    BOOL handled = NO;
    
    for (UIPress* press in presses) {
        // For now, we'll treated it as handled if we handle at least one of the
        // UIPress events inside the set.
        if ([KeyboardSupport sendKeyEventForPress:press down:NO]) {
            // This will prevent the legacy UITextField from receiving the event
            handled = YES;
        }
    }
    
    if (!handled) {
        [super pressesEnded:presses withEvent:event];
    }
}

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    if ([self handleMouseButtonEvent:BUTTON_ACTION_RELEASE
                          forTouches:touches
                           withEvent:event]) {
        // If it's a mouse event, we're done
        return;
    }
    
    Log(LOG_D, @"Touch up");
    
    hasUserInteracted = YES;
    
#if !TARGET_OS_TV
    for (UITouch* touch in touches) {
        if (touch.type == UITouchTypePencil) {
            if ([self sendStylusEvent:touch]) {
                return;
            }
        }
    }
#endif
    
    if (![onScreenControls handleTouchUpEvent:touches]) {
        [touchHandler touchesEnded:touches withEvent:event];
    }

#if !TARGET_OS_TV
    if (threeFingerActive && [[event allTouches] count] == [touches count]) {
        BOOL wasSwipe = threeFingerSwipeTriggered;
        CFTimeInterval elapsed = CACurrentMediaTime() - threeFingerStartTime;
        CGFloat drift = threeFingerMaxDrift;
        threeFingerActive = NO;
        threeFingerSwipeTriggered = NO;
        if (!wasSwipe && [Utils threeFingerKeyboardToggleEnabled] && elapsed < 0.28 && drift < 16.0f) {
            [self toggleKeyboardVisibility];
        }
    }
#endif
}

- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event {
#if !TARGET_OS_TV
    threeFingerActive = NO;
    threeFingerSwipeTriggered = NO;
#endif
    // Release any on-screen controls held by these touches, so they don't
    // keep a stick deflected (or get re-applied when the controls are laid
    // out again) after the system cancels the touches
    [onScreenControls handleTouchUpEvent:touches];
    [touchHandler touchesCancelled:touches withEvent:event];
    [self handleMouseButtonEvent:BUTTON_ACTION_RELEASE
                      forTouches:touches
                       withEvent:event];
#if !TARGET_OS_TV
    for (UITouch* touch in touches) {
        if (touch.type == UITouchTypePencil) {
            [self sendStylusEvent:touch];
        }
    }
#endif
}

#if !TARGET_OS_TV
- (void) updateCursorLocation:(CGPoint)location isMouse:(BOOL)isMouse {
    CGPoint normalizedLocation = [self adjustCoordinatesForVideoArea:location];
    CGSize videoSize = [self getVideoAreaSize];
    
    // Send the mouse position relative to the video region if it has changed
    // if we're receiving coordinates from a real mouse.
    //
    // NB: It is important for functionality (not just optimization) to only
    // send it if the value has changed. We will receive one of these events
    // any time the user presses a modifier key, which can result in errant
    // mouse motion when using a Citrix X1 mouse.
    if (normalizedLocation.x != lastMouseX || normalizedLocation.y != lastMouseY || !isMouse) {
        if (lastMouseX != 0 || lastMouseY != 0 || !isMouse) {
            LiSendMousePositionEvent(normalizedLocation.x, normalizedLocation.y, videoSize.width, videoSize.height);
        }
        
        if (isMouse) {
            lastMouseX = normalizedLocation.x;
            lastMouseY = normalizedLocation.y;
        }
    }
}

- (UIPointerRegion *)pointerInteraction:(UIPointerInteraction *)interaction
                       regionForRequest:(UIPointerRegionRequest *)request
                          defaultRegion:(UIPointerRegion *)defaultRegion {
    if ([GCMouse current] != nil) {
        // We'll handle this with GCMouse. On iPhone, the system pointer comes from
        // AssistiveTouch, so keep it hidden over the stream (see styleForRegion)
        // instead of showing it in addition to the host's cursor.
        if ([UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPhone) {
            return [UIPointerRegion regionWithRect:self.bounds identifier:nil];
        }
        return nil;
    }
    
    // The video is centered in our bounds (see layoutSubviews)
    CGSize videoSize = [self getVideoAreaSize];
    CGPoint videoOrigin = CGPointMake(self.bounds.size.width / 2 - videoSize.width / 2,
                                      self.bounds.size.height / 2 - videoSize.height / 2);

    // Move the cursor on the host if no buttons are pressed.
    // Motion with buttons pressed in handled in touchesMoved:
    if (lastMouseButtonMask == 0) {
        [self updateCursorLocation:request.location isMouse:YES];
    }
    
    // The pointer interaction should cover the visible video region only
    return [UIPointerRegion regionWithRect:CGRectIntersection(CGRectMake(videoOrigin.x, videoOrigin.y, videoSize.width, videoSize.height), self.bounds) identifier:nil];
}

- (UIPointerStyle *)pointerInteraction:(UIPointerInteraction *)interaction styleForRegion:(UIPointerRegion *)region {
    // Always hide the mouse cursor over our stream view
    return [UIPointerStyle hiddenPointerStyle];
}

- (void)mouseWheelMovedContinuous:(UIPanGestureRecognizer *)gesture {
    switch (gesture.state) {
        case UIGestureRecognizerStateBegan:
        case UIGestureRecognizerStateChanged:
            break;
        
        case UIGestureRecognizerStateEnded:
        default:
            // Ignore recognition failure and other states
            lastScrollTranslation = CGPointMake(0, 0);
            return;
    }
    
    CGPoint currentScrollTranslation = [gesture translationInView:self];
    const short translationMultiplier = 120 * 20; // WHEEL_DELTA * 20
    
    {
        short translationDeltaY = ((currentScrollTranslation.y - lastScrollTranslation.y) / self.bounds.size.height) * translationMultiplier;
        if (translationDeltaY != 0) {
            LiSendHighResScrollEvent(translationDeltaY);
            lastScrollTranslation = currentScrollTranslation;
        }
    }

    {
        short translationDeltaX = ((currentScrollTranslation.x - lastScrollTranslation.x) / self.bounds.size.width) * translationMultiplier;
        if (translationDeltaX != 0) {
            // Direction is reversed from vertical scrolling
            LiSendHighResHScrollEvent(-translationDeltaX);
            lastScrollTranslation = currentScrollTranslation;
        }
    }
}

- (void)mouseWheelMovedDiscrete:(UIPanGestureRecognizer *)gesture {
    switch (gesture.state) {
        case UIGestureRecognizerStateBegan:
        case UIGestureRecognizerStateChanged:
            break;
        
        case UIGestureRecognizerStateEnded:
        default:
            // Ignore recognition failure and other states
            lastScrollTranslation = CGPointMake(0, 0);
            return;
    }
    
    // Using velocityInView is 0 for discrete scroll events
    // when scrolling very slowly, but translationInView does work.
    CGPoint currentScrollTranslation = [gesture translationInView:self];
    
    {
        short translationDeltaY = currentScrollTranslation.y - lastScrollTranslation.y;
        if (translationDeltaY != 0) {
            LiSendScrollEvent(translationDeltaY > 0 ? 1 : -1);
        }
    }

    {
        short translationDeltaX = currentScrollTranslation.x - lastScrollTranslation.x;
        if (translationDeltaX != 0) {
            // Direction is reversed from vertical scrolling
            LiSendHScrollEvent(translationDeltaX < 0 ? 1 : -1);
        }
    }
    
    lastScrollTranslation = currentScrollTranslation;
}

#endif

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    // Disable the 3 finger tap gestures that trigger the copy/paste/undo toolbar on iOS 13+
    return gestureRecognizer.name == nil || ![gestureRecognizer.name hasPrefix:@"kbProductivity."];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    // This method is called when the "Return" key is pressed.
#if !TARGET_OS_TV
    char toolbarMods = [self activeToolbarModifierFlags];
#else
    char toolbarMods = 0;
#endif
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        LiSendKeyboardEvent(0x0d, KEY_ACTION_DOWN, toolbarMods);
        usleep(50 * 1000);
        LiSendKeyboardEvent(0x0d, KEY_ACTION_UP, toolbarMods);
    });
    return NO;
}

- (void)textFieldDidEndEditing:(UITextField *)textField {
    for (NSNumber* keyCode in keysDown) {
        LiSendKeyboardEvent([keyCode shortValue], KEY_ACTION_UP, 0);
    }
    [keysDown removeAllObjects];
}

- (void)onKeyboardPressed:(UITextField *)textField {
    NSString* inputText = textField.text;
#if !TARGET_OS_TV
    char toolbarMods = [self activeToolbarModifierFlags];
#else
    char toolbarMods = 0;
#endif
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        // If the text became empty, we know the user pressed the backspace key.
        if ([inputText isEqual:@""]) {
            LiSendKeyboardEvent(0x08, KEY_ACTION_DOWN, toolbarMods);
            usleep(50 * 1000);
            LiSendKeyboardEvent(0x08, KEY_ACTION_UP, toolbarMods);
        } else {
            // Character 0 will be our known sentinel value
            
            // Check if any characters exist which can't be represented in a basic key event
            for (int i = 1; i < [inputText length]; i++) {
                struct KeyEvent event = [KeyboardSupport translateKeyEvent:[inputText characterAtIndex:i] withModifierFlags:0];
                if (event.keycode == 0) {
                    // We found an unknown key, so send the entire string as UTF-8
                    const char* utf8String = [inputText UTF8String];
                    
                    // Skip the first character which is our sentinel
                    LiSendUtf8TextEvent(utf8String + 1, (int)strlen(utf8String) - 1);
                    return;
                }
            }
            
            // We didn't find any unknown characters, so send them all as basic key events
            for (int i = 1; i < [inputText length]; i++) {
                struct KeyEvent event = [KeyboardSupport translateKeyEvent:[inputText characterAtIndex:i] withModifierFlags:0];
                assert(event.keycode != 0);
                [self sendLowLevelEvent:event];
            }
        }
    });
    
    // Reset text field back to known state
    textField.text = @"0";
    
    // Move the insertion point back to the end of the text box
    UITextRange *textRange = [textField textRangeFromPosition:textField.endOfDocument toPosition:textField.endOfDocument];
    [textField setSelectedTextRange:textRange];
}

- (void)specialCharPressed:(UIKeyCommand *)cmd {
    struct KeyEvent event = [KeyboardSupport translateKeyEvent:0x20 withModifierFlags:[cmd modifierFlags]];
    event.keycode = [[dictCodes valueForKey:[cmd input]] intValue];
    [self sendLowLevelEvent:event];
}

- (void)keyPressed:(UIKeyCommand *)cmd {
    struct KeyEvent event = [KeyboardSupport translateKeyEvent:[[cmd input] characterAtIndex:0] withModifierFlags:[cmd modifierFlags]];
    [self sendLowLevelEvent:event];
}

- (void)sendLowLevelEvent:(struct KeyEvent)event {
#if !TARGET_OS_TV
    char toolbarMods = [self activeToolbarModifierFlags];
#else
    char toolbarMods = 0;
#endif
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        char combinedModifier = event.modifier | toolbarMods;
        // When we want to send a modified key (like uppercase letters) we need to send the
        // modifier ("shift") seperately from the key itself.
        if (event.modifier != 0) {
            LiSendKeyboardEvent(event.modifierKeycode, KEY_ACTION_DOWN, combinedModifier);
        }
        // Let the host know these are not (necessarily) normalized to US English scancodes
        LiSendKeyboardEvent2(event.keycode, KEY_ACTION_DOWN, combinedModifier, SS_KBE_FLAG_NON_NORMALIZED);
        usleep(50 * 1000);
        LiSendKeyboardEvent2(event.keycode, KEY_ACTION_UP, combinedModifier, SS_KBE_FLAG_NON_NORMALIZED);
        if (event.modifier != 0) {
            LiSendKeyboardEvent(event.modifierKeycode, KEY_ACTION_UP, toolbarMods);
        }
    });
}

- (BOOL)canBecomeFirstResponder {
    return YES;
}

- (NSArray<UIKeyCommand *> *)keyCommands
{
    NSString *charset = @"qwertyuiopasdfghjklzxcvbnm1234567890\t§[]\\'\"/.,`<>-´ç+`¡'º;ñ= ";
    
    NSMutableArray<UIKeyCommand *> * commands = [NSMutableArray<UIKeyCommand *> array];
    dictCodes = [[NSDictionary alloc] initWithObjectsAndKeys: [NSNumber numberWithInt: 0x0d], @"\r", [NSNumber numberWithInt: 0x08], @"\b", [NSNumber numberWithInt: 0x1b], UIKeyInputEscape, [NSNumber numberWithInt: 0x28], UIKeyInputDownArrow, [NSNumber numberWithInt: 0x26], UIKeyInputUpArrow, [NSNumber numberWithInt: 0x25], UIKeyInputLeftArrow, [NSNumber numberWithInt: 0x27], UIKeyInputRightArrow, nil];
    
    [charset enumerateSubstringsInRange:NSMakeRange(0, charset.length)
                                options:NSStringEnumerationByComposedCharacterSequences
                             usingBlock:^(NSString *substring, NSRange substringRange, NSRange enclosingRange, BOOL *stop) {
                                 [commands addObject:[UIKeyCommand keyCommandWithInput:substring modifierFlags:0 action:@selector(keyPressed:)]];
                                 [commands addObject:[UIKeyCommand keyCommandWithInput:substring modifierFlags:UIKeyModifierShift action:@selector(keyPressed:)]];
                                 [commands addObject:[UIKeyCommand keyCommandWithInput:substring modifierFlags:UIKeyModifierControl action:@selector(keyPressed:)]];
                                 [commands addObject:[UIKeyCommand keyCommandWithInput:substring modifierFlags:UIKeyModifierAlternate action:@selector(keyPressed:)]];
                             }];
    
    for (NSString *c in [dictCodes keyEnumerator]) {
        [commands addObject:[UIKeyCommand keyCommandWithInput:c
                                                modifierFlags:0
                                                       action:@selector(specialCharPressed:)]];
        [commands addObject:[UIKeyCommand keyCommandWithInput:c
                                                modifierFlags:UIKeyModifierShift
                                                       action:@selector(specialCharPressed:)]];
        [commands addObject:[UIKeyCommand keyCommandWithInput:c
                                                modifierFlags:UIKeyModifierShift | UIKeyModifierAlternate
                                                       action:@selector(specialCharPressed:)]];
        [commands addObject:[UIKeyCommand keyCommandWithInput:c
                                                modifierFlags:UIKeyModifierShift | UIKeyModifierControl
                                                       action:@selector(specialCharPressed:)]];
        [commands addObject:[UIKeyCommand keyCommandWithInput:c
                                                modifierFlags:UIKeyModifierControl
                                                       action:@selector(specialCharPressed:)]];
        [commands addObject:[UIKeyCommand keyCommandWithInput:c
                                                modifierFlags:UIKeyModifierControl | UIKeyModifierAlternate
                                                       action:@selector(specialCharPressed:)]];
        [commands addObject:[UIKeyCommand keyCommandWithInput:c
                                                modifierFlags:UIKeyModifierAlternate
                                                       action:@selector(specialCharPressed:)]];
    }
    
    return commands;
}

#if !TARGET_OS_TV
- (BOOL)isMultipleTouchEnabled {
    return YES;
}
#endif

@end
