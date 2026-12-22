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
    UIVisualEffectView *_blurView;
    UIView *_headerBar;
    UILabel *_titleLabel;
    UILabel *_scaleLabel;
    UIButton *_minusBtn;
    UIButton *_plusBtn;
    UIButton *_numpadToggleBtn;
    UIButton *_switchBtn;
    UIButton *_closeBtn;
    UIView *_numpadContainer;
    NSMutableSet<NSNumber *> *_heldModifiers;
    NSMutableArray<UIButton *> *_modifierButtons;
    NSMutableArray<UIButton *> *_normalButtons;
    float _currentScale;
    BOOL _showNumpad;
    CGPoint _dragStartCenter;
}

static const CGFloat kFullKbWidth = 792.0f;
static const CGFloat kCompactKbWidth = 614.0f;
static const CGFloat kBaseKbHeight = 264.0f;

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

    self.layer.cornerRadius = 18.0f;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.clipsToBounds = YES;
    self.layer.borderWidth = 0.8f;

    _blurView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark]];
    _blurView.frame = self.bounds;
    _blurView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:_blurView];

    // Header bar (draggable)
    _headerBar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kFullKbWidth, 34)];
    [self addSubview:_headerBar];

    UIPanGestureRecognizer *dragPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleHeaderDrag:)];
    [_headerBar addGestureRecognizer:dragPan];

    UIView *grip = [[UIView alloc] initWithFrame:CGRectMake(14, 15, 28, 4)];
    grip.layer.cornerRadius = 2.0f;
    grip.backgroundColor = [UIColor colorWithWhite:0.55 alpha:0.6];
    [_headerBar addSubview:grip];

    _titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(50, 7, 136, 20)];
    _titleLabel.text = @"Mac 悬浮键盘";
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
    [self layoutForNumpadVisibility];
    [self refreshTheme];
    return self;
}

- (void)layoutForNumpadVisibility {
    CGFloat w = [self activeBaseWidth];
    self.bounds = CGRectMake(0, 0, w, kBaseKbHeight);
    _headerBar.frame = CGRectMake(0, 0, w, 34);
    _blurView.frame = self.bounds;
    _numpadContainer.hidden = !_showNumpad;

    [_numpadToggleBtn setTitle:(_showNumpad ? @"收起小键盘" : @"显示小键盘") forState:UIControlStateNormal];

    // Right-aligned header controls cleanly fit both 614pt and 792pt widths
    _closeBtn.frame = CGRectMake(w - 58, 5, 48, 24);
    _switchBtn.frame = CGRectMake(w - 134, 5, 70, 24);
    _numpadToggleBtn.frame = CGRectMake(w - 218, 5, 78, 24);
    _plusBtn.frame = CGRectMake(w - 256, 5, 32, 24);
    _scaleLabel.frame = CGRectMake(w - 300, 7, 42, 20);
    _minusBtn.frame = CGRectMake(w - 334, 5, 32, 24);
}

- (UIButton *)createHeaderPill:(NSString *)title frame:(CGRect)frame action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = frame;
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:11.5f weight:UIFontWeightMedium];
    b.layer.cornerRadius = 6.0f;
    b.backgroundColor = [UIColor colorWithWhite:0.5 alpha:0.20];
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)buildKeys {
    CGFloat pad = 8.0f;
    CGFloat gap = 4.0f;
    CGFloat rowY = 38.0f;
    CGFloat rowH = 40.0f;
    CGFloat unit = 38.0f; // 1u width; 14.5u = ~605pt for main area

    // Main macOS keyboard (5 rows)
    NSArray<NSArray<NSDictionary *> *> *mainRows = @[
        @[
            @{@"t":@"Esc",@"c":@(0x1B),@"w":@(1.1)}, @{@"t":@"1",@"c":@(0x31),@"w":@(1.0)}, @{@"t":@"2",@"c":@(0x32),@"w":@(1.0)},
            @{@"t":@"3",@"c":@(0x33),@"w":@(1.0)}, @{@"t":@"4",@"c":@(0x34),@"w":@(1.0)}, @{@"t":@"5",@"c":@(0x35),@"w":@(1.0)},
            @{@"t":@"6",@"c":@(0x36),@"w":@(1.0)}, @{@"t":@"7",@"c":@(0x37),@"w":@(1.0)}, @{@"t":@"8",@"c":@(0x38),@"w":@(1.0)},
            @{@"t":@"9",@"c":@(0x39),@"w":@(1.0)}, @{@"t":@"0",@"c":@(0x30),@"w":@(1.0)}, @{@"t":@"-",@"c":@(0xBD),@"w":@(1.0)},
            @{@"t":@"=",@"c":@(0xBB),@"w":@(1.0)}, @{@"t":@"⌫",@"c":@(0x08),@"w":@(1.4)}
        ],
        @[
            @{@"t":@"Tab",@"c":@(0x09),@"w":@(1.4)}, @{@"t":@"Q",@"c":@(0x51),@"w":@(1.0)}, @{@"t":@"W",@"c":@(0x57),@"w":@(1.0)},
            @{@"t":@"E",@"c":@(0x45),@"w":@(1.0)}, @{@"t":@"R",@"c":@(0x52),@"w":@(1.0)}, @{@"t":@"T",@"c":@(0x54),@"w":@(1.0)},
            @{@"t":@"Y",@"c":@(0x59),@"w":@(1.0)}, @{@"t":@"U",@"c":@(0x55),@"w":@(1.0)}, @{@"t":@"I",@"c":@(0x49),@"w":@(1.0)},
            @{@"t":@"O",@"c":@(0x4F),@"w":@(1.0)}, @{@"t":@"P",@"c":@(0x50),@"w":@(1.0)}, @{@"t":@"[",@"c":@(0xDB),@"w":@(1.0)},
            @{@"t":@"]",@"c":@(0xDD),@"w":@(1.0)}, @{@"t":@"\\",@"c":@(0xDC),@"w":@(1.1)}
        ],
        @[
            @{@"t":@"中/英",@"c":@(0x14),@"w":@(1.6)}, @{@"t":@"A",@"c":@(0x41),@"w":@(1.0)}, @{@"t":@"S",@"c":@(0x53),@"w":@(1.0)},
            @{@"t":@"D",@"c":@(0x44),@"w":@(1.0)}, @{@"t":@"F",@"c":@(0x46),@"w":@(1.0)}, @{@"t":@"G",@"c":@(0x47),@"w":@(1.0)},
            @{@"t":@"H",@"c":@(0x48),@"w":@(1.0)}, @{@"t":@"J",@"c":@(0x4A),@"w":@(1.0)}, @{@"t":@"K",@"c":@(0x4B),@"w":@(1.0)},
            @{@"t":@"L",@"c":@(0x4C),@"w":@(1.0)}, @{@"t":@";",@"c":@(0xBA),@"w":@(1.0)}, @{@"t":@"'",@"c":@(0xDE),@"w":@(1.0)},
            @{@"t":@"Return",@"c":@(0x0D),@"w":@(1.9)}
        ],
        @[
            @{@"t":@"⇧",@"c":@(0xA0),@"w":@(2.0),@"m":@YES}, @{@"t":@"Z",@"c":@(0x5A),@"w":@(1.0)}, @{@"t":@"X",@"c":@(0x58),@"w":@(1.0)},
            @{@"t":@"C",@"c":@(0x43),@"w":@(1.0)}, @{@"t":@"V",@"c":@(0x56),@"w":@(1.0)}, @{@"t":@"B",@"c":@(0x42),@"w":@(1.0)},
            @{@"t":@"N",@"c":@(0x4E),@"w":@(1.0)}, @{@"t":@"M",@"c":@(0x4D),@"w":@(1.0)}, @{@"t":@",",@"c":@(0xBC),@"w":@(1.0)},
            @{@"t":@".",@"c":@(0xBE),@"w":@(1.0)}, @{@"t":@"/",@"c":@(0xBF),@"w":@(1.0)}, @{@"t":@"↑",@"c":@(0x26),@"w":@(1.0)},
            @{@"t":@"Del",@"c":@(0x2E),@"w":@(1.5)}
        ],
        @[
            @{@"t":@"⌃",@"c":@(0xA2),@"w":@(1.2),@"m":@YES}, @{@"t":@"⌥",@"c":@(0xA4),@"w":@(1.2),@"m":@YES},
            @{@"t":@"⌘",@"c":@(0x5B),@"w":@(1.5),@"m":@YES}, @{@"t":@"Space",@"c":@(0x20),@"w":@(5.6)},
            @{@"t":@"⌘",@"c":@(0x5B),@"w":@(1.4),@"m":@YES}, @{@"t":@"←",@"c":@(0x25),@"w":@(1.2)},
            @{@"t":@"↓",@"c":@(0x28),@"w":@(1.2)}, @{@"t":@"→",@"c":@(0x27),@"w":@(1.2)}
        ]
    ];

    for (NSInteger r = 0; r < mainRows.count; r++) {
        NSArray<NSDictionary *> *row = mainRows[r];
        CGFloat x = pad;
        CGFloat y = rowY + r * (rowH + gap);
        for (NSDictionary *k in row) {
            CGFloat w = [k[@"w"] floatValue] * unit + ([k[@"w"] floatValue] > 1.0f ? ([k[@"w"] floatValue] - 1.0f) * gap : 0);
            BOOL isMod = [k[@"m"] boolValue];
            UIButton *btn = [self createKeyButtonWithTitle:k[@"t"] keyCode:[k[@"c"] integerValue] isModifier:isMod frame:CGRectMake(x, y, w, rowH)];
            [self addSubview:btn];
            x += w + gap;
        }
    }

    // Right side independent Numpad container (collapsible)
    CGFloat numpadX = 620.0f;
    CGFloat npW = 38.0f;
    _numpadContainer = [[UIView alloc] initWithFrame:CGRectMake(numpadX - 10.0f, rowY, kFullKbWidth - (numpadX - 10.0f), kBaseKbHeight - rowY)];
    [self addSubview:_numpadContainer];

    NSArray<NSArray<NSDictionary *> *> *numRows = @[
        @[@{@"t":@"~",@"c":@(0xC0)}, @{@"t":@"/",@"c":@(0x6F)}, @{@"t":@"*",@"c":@(0x6A)}, @{@"t":@"-",@"c":@(0x6D)}],
        @[@{@"t":@"7",@"c":@(0x67)}, @{@"t":@"8",@"c":@(0x68)}, @{@"t":@"9",@"c":@(0x69)}, @{@"t":@"+",@"c":@(0x6B)}],
        @[@{@"t":@"4",@"c":@(0x64)}, @{@"t":@"5",@"c":@(0x65)}, @{@"t":@"6",@"c":@(0x66)}, @{@"t":@"⌫",@"c":@(0x08)}],
        @[@{@"t":@"1",@"c":@(0x61)}, @{@"t":@"2",@"c":@(0x62)}, @{@"t":@"3",@"c":@(0x63)}, @{@"t":@"↵",@"c":@(0x0D)}],
        @[@{@"t":@"0",@"c":@(0x60),@"w":@(2)}, @{@"t":@".",@"c":@(0x6E)}, @{@"t":@"↵",@"c":@(0x0D)}]
    ];

    UIView *div = [[UIView alloc] initWithFrame:CGRectMake(4.0f, 4.0f, 1.0f, 5 * rowH + 4 * gap - 8)];
    div.backgroundColor = [UIColor colorWithWhite:0.5 alpha:0.25];
    [_numpadContainer addSubview:div];

    for (NSInteger r = 0; r < numRows.count; r++) {
        NSArray<NSDictionary *> *row = numRows[r];
        CGFloat x = 10.0f;
        CGFloat y = r * (rowH + gap);
        for (NSDictionary *k in row) {
            NSInteger span = k[@"w"] ? [k[@"w"] integerValue] : 1;
            CGFloat w = span * npW + (span - 1) * gap;
            UIButton *btn = [self createKeyButtonWithTitle:k[@"t"] keyCode:[k[@"c"] integerValue] isModifier:NO frame:CGRectMake(x, y, w, rowH)];
            [_numpadContainer addSubview:btn];
            x += w + gap;
        }
    }
}

- (UIButton *)createKeyButtonWithTitle:(NSString *)title keyCode:(NSInteger)code isModifier:(BOOL)isModifier frame:(CGRect)frame {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.frame = frame;
    [btn setTitle:title forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont systemFontOfSize:(title.length > 2 ? 11.5f : 14.0f) weight:UIFontWeightMedium];
    btn.layer.cornerRadius = 7.0f;
    btn.layer.cornerCurve = kCACornerCurveContinuous;
    btn.layer.borderWidth = 0.5f;
    btn.tag = code;
    objc_setAssociatedObject(btn, "isMod", @(isModifier), OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    if (isModifier) {
        [btn addTarget:self action:@selector(modifierKeyTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_modifierButtons addObject:btn];
    } else {
        [btn addTarget:self action:@selector(normalKeyDown:) forControlEvents:UIControlEventTouchDown];
        [btn addTarget:self action:@selector(normalKeyUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        [_normalButtons addObject:btn];
    }
    return btn;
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

- (void)modifierKeyTapped:(UIButton *)sender {
    short code = (short)sender.tag;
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

- (void)normalKeyDown:(UIButton *)sender {
    sender.alpha = 0.6f;
    short code = (short)sender.tag;
    char mods = [self currentModifierFlags];
    LiSendKeyboardEvent(code, KEY_ACTION_DOWN, mods);
}

- (void)normalKeyUp:(UIButton *)sender {
    sender.alpha = 1.0f;
    short code = (short)sender.tag;
    char mods = [self currentModifierFlags];
    LiSendKeyboardEvent(code, KEY_ACTION_UP, mods);
}

- (void)releaseAllModifiers {
    for (NSNumber *n in [_heldModifiers copy]) {
        LiSendKeyboardEvent([n shortValue], KEY_ACTION_UP, 0);
    }
    [_heldModifiers removeAllObjects];
    [self refreshTheme];
}

- (void)refreshTheme {
    BOOL light = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleLight);
    _blurView.effect = [UIBlurEffect effectWithStyle:(light ? UIBlurEffectStyleSystemChromeMaterialLight : UIBlurEffectStyleSystemChromeMaterialDark)];
    self.layer.borderColor = (light ? [UIColor colorWithWhite:0.0 alpha:0.14] : [UIColor colorWithWhite:1.0 alpha:0.16]).CGColor;
    _titleLabel.textColor = [Utils nnPrimaryTextColor];
    _scaleLabel.textColor = [Utils nnSecondaryTextColor];
    _scaleLabel.text = [NSString stringWithFormat:@"%d%%", (int)roundf(_currentScale * 100.0f)];

    UIColor *keyBg = light ? [UIColor colorWithWhite:1.0 alpha:0.88] : [UIColor colorWithWhite:0.18 alpha:0.92];
    UIColor *keyBorder = light ? [UIColor colorWithWhite:0.0 alpha:0.10] : [UIColor colorWithWhite:1.0 alpha:0.12];
    UIColor *keyText = [Utils nnPrimaryTextColor];
    UIColor *activeBlue = [Utils nnAccentBlueColor];

    for (UIButton *b in _normalButtons) {
        b.backgroundColor = keyBg;
        b.layer.borderColor = keyBorder.CGColor;
        [b setTitleColor:keyText forState:UIControlStateNormal];
    }
    for (UIButton *b in _modifierButtons) {
        BOOL on = [_heldModifiers containsObject:@(b.tag)];
        b.backgroundColor = on ? activeBlue : keyBg;
        b.layer.borderColor = on ? activeBlue.CGColor : keyBorder.CGColor;
        [b setTitleColor:(on ? [UIColor whiteColor] : keyText) forState:UIControlStateNormal];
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
            CGFloat sumX = 0;
            for (UITouch *t in [event allTouches]) {
                sumX += [t locationInView:self].x;
            }
            threeFingerStartX = sumX / 3.0f;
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
    CGFloat barHeight = 40.0f;
    UIInputView *container = [[UIInputView alloc] initWithFrame:CGRectMake(0, 0, self.bounds.size.width, barHeight) inputViewStyle:UIInputViewStyleKeyboard];
    container.allowsSelfSizing = YES;
    container.translatesAutoresizingMaskIntoConstraints = NO;
    [container.heightAnchor constraintEqualToConstant:barHeight].active = YES;
    container.backgroundColor = [UIColor clearColor];

    UIVisualEffectView *blurView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark]];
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
    topBorder.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.15];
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
        @{@"title": @"Esc",  @"code": @(0x1B), @"toggle": @NO,  @"width": @(42)},
        @{@"title": @"Tab",  @"code": @(0x09), @"toggle": @NO,  @"width": @(42)},
        @{@"title": @"⌃",    @"code": @(0xA2), @"toggle": @YES, @"width": @(38)},
        @{@"title": @"⌥",    @"code": @(0xA4), @"toggle": @YES, @"width": @(38)},
        @{@"title": @"⌘",    @"code": @(0x5B), @"toggle": @YES, @"width": @(42)},
        @{@"title": @"⇧",    @"code": @(0xA0), @"toggle": @YES, @"width": @(38)},
        @{@"title": @"Del",  @"code": @(0x2E), @"toggle": @NO,  @"width": @(42)},
        @{@"title": @"←",    @"code": @(0x25), @"toggle": @NO,  @"width": @(36)},
        @{@"title": @"↑",    @"code": @(0x26), @"toggle": @NO,  @"width": @(36)},
        @{@"title": @"↓",    @"code": @(0x28), @"toggle": @NO,  @"width": @(36)},
        @{@"title": @"→",    @"code": @(0x27), @"toggle": @NO,  @"width": @(36)},
    ];

    CGFloat x = 8.0f;
    CGFloat btnHeight = 30.0f;
    CGFloat y = (barHeight - btnHeight) / 2.0f;
    CGFloat spacing = 6.0f;

    for (NSDictionary *item in items) {
        CGFloat w = [item[@"width"] floatValue];
        NSInteger keyCode = [item[@"code"] integerValue];
        BOOL isToggleable = [item[@"toggle"] boolValue];
        BOOL isAccent = [item[@"accent"] boolValue];

        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.frame = CGRectMake(x, y, w, btnHeight);
        [button setTitle:item[@"title"] forState:UIControlStateNormal];
        [button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        button.titleLabel.font = [UIFont systemFontOfSize:13.0f weight:UIFontWeightMedium];
        button.backgroundColor = isAccent
            ? [UIColor colorWithRed:0.24 green:0.25 blue:0.28 alpha:0.95]
            : [UIColor colorWithWhite:0.15 alpha:0.95];
        button.layer.cornerRadius = 7.0f;
        button.layer.borderWidth = 0.5f;
        button.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;
        button.clipsToBounds = YES;

        [button addTarget:self action:@selector(toolbarButtonClicked:) forControlEvents:UIControlEventTouchUpInside];
        objc_setAssociatedObject(button, "keyCode", @(keyCode), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(button, "isToggleable", @(isToggleable), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(button, "isOn", @(NO), OBJC_ASSOCIATION_RETAIN_NONATOMIC);

        [scroll addSubview:button];
        x += w + spacing;
    }

    scroll.contentSize = CGSizeMake(x + 4.0f, barHeight);
    return container;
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
    BOOL isToggleable = [objc_getAssociatedObject(sender, "isToggleable") boolValue];
    BOOL isOn = [objc_getAssociatedObject(sender, "isOn") boolValue];
    if (isToggleable) {
        isOn = !isOn;
        sender.backgroundColor = isOn
            ? [UIColor colorWithRed:0.04 green:0.52 blue:1.0 alpha:1.0]
            : [UIColor colorWithWhite:0.15 alpha:0.95];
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
        CGFloat sumX = 0;
        for (UITouch *t in [event allTouches]) {
            sumX += [t locationInView:self].x;
        }
        CGFloat dx = (sumX / 3.0f) - threeFingerStartX;
        if (fabs(dx) >= 55.0f) {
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
        threeFingerActive = NO;
        threeFingerSwipeTriggered = NO;
        if (!wasSwipe) {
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
