//
//  UIComputerView.m
//  NN远程 (Theme A: Aluminum & Liquid Glass Pro Studio — Light & Dark adaptive)
//

#import "UIComputerView.h"
#import "Utils.h"

@implementation UIComputerView {
    TemporaryHost* _host;
    NSDictionary* _webHost;
    BOOL _isAddCard;
    id<HostCallback> _callback;

    UIView* _cardView;
    UIVisualEffectView* _blurView;
    CAGradientLayer* _sheenLayer;
    CAShapeLayer* _dashedBorderLayer;

    UIView* _statusDot;
    UILabel* _statusLabel;
    UIActivityIndicatorView* _hostSpinner;

    UIImageView* _deviceIconView;
    UILabel* _hostLabel;
    UILabel* _subtitleLabel;

    UIView* _ctaPill;
    UILabel* _ctaLabel;
}

static const float REFRESH_CYCLE = 2.0f;

- (CGSize)cardSizeForCurrentDevice {
#if TARGET_OS_TV
    return CGSizeMake(420, 440);
#else
    if ([UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPad) {
        return CGSizeMake(272, 296);
    } else {
        return CGSizeMake(210, 232);
    }
#endif
}

- (UIImage *)hardwareIconImage {
    UIImage *macMini = [UIImage imageNamed:@"MacMiniIcon"];
    if (macMini != nil) {
        return macMini;
    }
#if !TARGET_OS_TV
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:54 weight:UIImageSymbolWeightLight];
    UIImage *sym = [UIImage systemImageNamed:@"macmini.fill" withConfiguration:cfg]
                ?: [UIImage systemImageNamed:@"desktopcomputer" withConfiguration:cfg];
    if (sym != nil) {
        return [sym imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }
#endif
    return [UIImage imageNamed:@"Computer"];
}

- (BOOL)isLightAppearance {
#if !TARGET_OS_TV
    return self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleLight;
#else
    return NO;
#endif
}

- (void)applyThemeStyling {
    BOOL light = [self isLightAppearance];
    if (_isAddCard) {
        _cardView.backgroundColor = light
            ? [UIColor colorWithWhite:0.0 alpha:0.025]
            : [UIColor colorWithWhite:1.0 alpha:0.035];
        _dashedBorderLayer.strokeColor = light
            ? [UIColor colorWithWhite:0.0 alpha:0.18].CGColor
            : [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
        _deviceIconView.tintColor = light
            ? [UIColor colorWithWhite:0.0 alpha:0.42]
            : [UIColor colorWithWhite:1.0 alpha:0.45];
        _hostLabel.textColor = light
            ? [UIColor colorWithWhite:0.0 alpha:0.55]
            : [UIColor colorWithWhite:1.0 alpha:0.55];
    } else {
#if !TARGET_OS_TV
        _cardView.backgroundColor = [Utils nnCardBackgroundColor];
        _cardView.layer.borderColor = [Utils nnCardBorderColor].CGColor;
        _blurView.effect = [UIBlurEffect effectWithStyle:(light ? UIBlurEffectStyleSystemThinMaterialLight : UIBlurEffectStyleSystemThinMaterialDark)];
        _blurView.alpha = light ? 0.35f : 0.55f;
        _sheenLayer.colors = light
            ? @[(id)[UIColor colorWithWhite:1.0 alpha:0.45].CGColor, (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor]
            : @[(id)[UIColor colorWithWhite:1.0 alpha:0.08].CGColor, (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor];
        self.layer.shadowColor = light
            ? [UIColor colorWithRed:0.06 green:0.09 blue:0.16 alpha:1.0].CGColor
            : [UIColor blackColor].CGColor;
        self.layer.shadowOpacity = light ? 0.11f : 0.42f;
        _hostLabel.textColor = [Utils nnPrimaryTextColor];
        _subtitleLabel.textColor = [Utils nnSecondaryTextColor];
        _hostSpinner.color = [Utils nnSecondaryTextColor];
#endif
    }
    if (_host != nil) {
        [self updateContentsForHost:_host];
    } else if (_webHost != nil) {
        [self updateContentsForWebHost:_webHost];
    }
}

- (instancetype)initBaseCardAsAdd:(BOOL)isAdd {
    self = [super init];
    if (!self) return nil;

    _isAddCard = isAdd;
    CGSize size = [self cardSizeForCurrentDevice];
    self.frame = CGRectMake(0, 0, size.width, size.height);
    self.bounds = CGRectMake(0, 0, size.width, size.height);
    self.backgroundColor = [UIColor clearColor];

    _cardView = [[UIView alloc] initWithFrame:self.bounds];
    _cardView.userInteractionEnabled = NO;
    _cardView.layer.cornerRadius = 24.0f;
    _cardView.layer.cornerCurve = kCACornerCurveContinuous;
    _cardView.clipsToBounds = YES;
    [self addSubview:_cardView];

    if (isAdd) {
        _dashedBorderLayer = [CAShapeLayer layer];
        _dashedBorderLayer.frame = _cardView.bounds;
        _dashedBorderLayer.fillColor = [UIColor clearColor].CGColor;
        _dashedBorderLayer.lineWidth = 1.25f;
        _dashedBorderLayer.lineDashPattern = @[@6, @5];
        _dashedBorderLayer.path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(_cardView.bounds, 1.0, 1.0)
                                                             cornerRadius:24.0f].CGPath;
        [_cardView.layer addSublayer:_dashedBorderLayer];
    } else {
        _cardView.layer.borderWidth = 0.85f;

        _blurView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
        _blurView.frame = _cardView.bounds;
        [_cardView addSubview:_blurView];

        _sheenLayer = [CAGradientLayer layer];
        _sheenLayer.frame = _cardView.bounds;
        _sheenLayer.startPoint = CGPointMake(0.5, 0.0);
        _sheenLayer.endPoint = CGPointMake(0.5, 0.45);
        [_cardView.layer addSublayer:_sheenLayer];

        self.layer.shadowOffset = CGSizeMake(0, 14);
        self.layer.shadowRadius = 24.0f;
        self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:24.0f].CGPath;
    }

    [self addTarget:self action:@selector(hostButtonSelected:) forControlEvents:UIControlEventTouchDown];
    [self addTarget:self action:@selector(hostButtonDeselected:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchCancel | UIControlEventTouchDragExit];

#if !TARGET_OS_TV
    self.pointerInteractionEnabled = YES;
    self.focusEffect = [UIFocusHaloEffect effectWithRoundedRect:CGRectInset(self.bounds, -6.0, -6.0)
                                                  cornerRadius:28.0
                                                         curve:kCACornerCurveContinuous];
    [self registerForTraitChanges:@[[UITraitUserInterfaceStyle class]] withAction:@selector(applyThemeStyling)];
#endif

    return self;
}

- (void)hostButtonSelected:(id)sender {
    [UIView animateWithDuration:0.12 animations:^{
        self->_cardView.transform = CGAffineTransformMakeScale(0.97f, 0.97f);
        self->_cardView.alpha = 0.86f;
    }];
}

- (void)hostButtonDeselected:(id)sender {
    [UIView animateWithDuration:0.18 animations:^{
        self->_cardView.transform = CGAffineTransformIdentity;
        self->_cardView.alpha = 1.0f;
    }];
}

- (id)initForAddWithCallback:(id<HostCallback>)callback {
    self = [self initBaseCardAsAdd:YES];
    if (!self) return nil;
    _callback = callback;

    [self addTarget:self action:@selector(addClicked) forControlEvents:UIControlEventPrimaryActionTriggered];

    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;

    _deviceIconView = [[UIImageView alloc] initWithFrame:CGRectMake((w - 44) / 2.0f, h * 0.37f - 22.0f, 44, 44)];
    _deviceIconView.contentMode = UIViewContentModeScaleAspectFit;
#if !TARGET_OS_TV
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:30 weight:UIImageSymbolWeightLight];
    UIImage *plusSym = [UIImage systemImageNamed:@"macwindow.badge.plus" withConfiguration:cfg]
                    ?: [UIImage systemImageNamed:@"plus.circle" withConfiguration:cfg];
    _deviceIconView.image = [plusSym imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
#else
    _deviceIconView.image = [UIImage imageNamed:@"AddOverlayIcon"];
#endif
    [_cardView addSubview:_deviceIconView];

    _hostLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, CGRectGetMaxY(_deviceIconView.frame) + 14, w - 32, 24)];
    _hostLabel.text = @"+ 手动添加主机";
    _hostLabel.textAlignment = NSTextAlignmentCenter;
    _hostLabel.font = [UIFont systemFontOfSize:15.0f weight:UIFontWeightMedium];
    [_cardView addSubview:_hostLabel];

    [self applyThemeStyling];
    return self;
}

- (id)initWithComputer:(TemporaryHost*)host andCallback:(id<HostCallback>)callback {
    self = [self initBaseCardAsAdd:NO];
    if (!self) return nil;
    _host = host;
    _callback = callback;

    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    BOOL isPad = ([UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPad);

    _statusDot = [[UIView alloc] initWithFrame:CGRectMake(w - 72, 20, 8, 8)];
    _statusDot.layer.cornerRadius = 4.0f;
    [_cardView addSubview:_statusDot];

    _statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(w - 60, 15, 44, 18)];
    _statusLabel.font = [UIFont systemFontOfSize:12.0f weight:UIFontWeightMedium];
    _statusLabel.textAlignment = NSTextAlignmentLeft;
    [_cardView addSubview:_statusLabel];

    _hostSpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _hostSpinner.center = CGPointMake(w - 28, 24);
    _hostSpinner.hidesWhenStopped = YES;
    [_cardView addSubview:_hostSpinner];

    CGFloat iconSize = isPad ? 96.0f : 72.0f;
    CGFloat iconY = isPad ? 42.0f : 32.0f;
    _deviceIconView = [[UIImageView alloc] initWithFrame:CGRectMake((w - iconSize) / 2.0f, iconY, iconSize, iconSize)];
    _deviceIconView.contentMode = UIViewContentModeScaleAspectFit;
    _deviceIconView.image = [self hardwareIconImage];
    [_cardView addSubview:_deviceIconView];

    CGFloat titleY = CGRectGetMaxY(_deviceIconView.frame) + (isPad ? 10.0f : 6.0f);
    _hostLabel = [[UILabel alloc] initWithFrame:CGRectMake(18, titleY, w - 36, 26)];
    _hostLabel.font = [UIFont systemFontOfSize:(isPad ? 20.0f : 17.0f) weight:UIFontWeightSemibold];
    _hostLabel.textAlignment = NSTextAlignmentCenter;
    _hostLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_cardView addSubview:_hostLabel];

    _subtitleLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, CGRectGetMaxY(_hostLabel.frame) + 5, w - 32, 18)];
    _subtitleLabel.font = [UIFont monospacedDigitSystemFontOfSize:12.0f weight:UIFontWeightRegular];
    _subtitleLabel.textAlignment = NSTextAlignmentCenter;
    _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [_cardView addSubview:_subtitleLabel];

    CGFloat ctaHeight = isPad ? 42.0f : 36.0f;
    CGFloat ctaMargin = isPad ? 22.0f : 18.0f;
    _ctaPill = [[UIView alloc] initWithFrame:CGRectMake(ctaMargin, h - ctaHeight - (isPad ? 22.0f : 16.0f), w - ctaMargin * 2, ctaHeight)];
    _ctaPill.layer.cornerRadius = ctaHeight / 2.0f;
    _ctaPill.layer.cornerCurve = kCACornerCurveContinuous;
    [_cardView addSubview:_ctaPill];

    _ctaLabel = [[UILabel alloc] initWithFrame:_ctaPill.bounds];
    _ctaLabel.font = [UIFont systemFontOfSize:(isPad ? 15.0f : 14.0f) weight:UIFontWeightSemibold];
    _ctaLabel.textAlignment = NSTextAlignmentCenter;
    [_ctaPill addSubview:_ctaLabel];

#if !TARGET_OS_TV
    UIContextMenuInteraction* rightClickInteraction = [[UIContextMenuInteraction alloc] initWithDelegate:self];
    [self addInteraction:rightClickInteraction];
#else
    UILongPressGestureRecognizer* longPressRecognizer = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(hostLongClicked:)];
    [self addGestureRecognizer:longPressRecognizer];
#endif

    [self addTarget:self action:@selector(hostClicked) forControlEvents:UIControlEventPrimaryActionTriggered];

    [self applyThemeStyling];
    return self;
}

#if !TARGET_OS_TV
- (UIImage *)nasHardwareIconImage {
    UIImage *nas = [UIImage imageNamed:@"FeiniuNasIcon"];
    if (nas != nil) {
        return nas;
    }
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:52 weight:UIImageSymbolWeightLight];
    UIImage *sym = [UIImage systemImageNamed:@"externaldrive.connected.to.line.below.fill" withConfiguration:cfg]
                ?: [UIImage systemImageNamed:@"server.rack" withConfiguration:cfg];
    return [sym imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

- (id)initWithWebHost:(NSDictionary *)webHost andCallback:(id<HostCallback>)callback {
    self = [self initBaseCardAsAdd:NO];
    if (!self) return nil;
    _webHost = [webHost copy];
    _callback = callback;

    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    BOOL isPad = ([UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPad);

    _statusDot = [[UIView alloc] initWithFrame:CGRectMake(w - 72, 20, 8, 8)];
    _statusDot.layer.cornerRadius = 4.0f;
    [_cardView addSubview:_statusDot];

    _statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(w - 60, 15, 44, 18)];
    _statusLabel.font = [UIFont systemFontOfSize:12.0f weight:UIFontWeightSemibold];
    _statusLabel.textAlignment = NSTextAlignmentLeft;
    [_cardView addSubview:_statusLabel];

    CGFloat iconSize = isPad ? 96.0f : 72.0f;
    CGFloat iconY = isPad ? 42.0f : 32.0f;
    _deviceIconView = [[UIImageView alloc] initWithFrame:CGRectMake((w - iconSize) / 2.0f, iconY, iconSize, iconSize)];
    _deviceIconView.contentMode = UIViewContentModeScaleAspectFit;
    _deviceIconView.image = [self nasHardwareIconImage];
    [_cardView addSubview:_deviceIconView];

    CGFloat titleY = CGRectGetMaxY(_deviceIconView.frame) + (isPad ? 10.0f : 6.0f);
    _hostLabel = [[UILabel alloc] initWithFrame:CGRectMake(18, titleY, w - 36, 26)];
    _hostLabel.font = [UIFont systemFontOfSize:(isPad ? 20.0f : 17.0f) weight:UIFontWeightSemibold];
    _hostLabel.textAlignment = NSTextAlignmentCenter;
    _hostLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_cardView addSubview:_hostLabel];

    _subtitleLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, CGRectGetMaxY(_hostLabel.frame) + 5, w - 32, 18)];
    _subtitleLabel.font = [UIFont monospacedDigitSystemFontOfSize:12.0f weight:UIFontWeightRegular];
    _subtitleLabel.textAlignment = NSTextAlignmentCenter;
    _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [_cardView addSubview:_subtitleLabel];

    CGFloat ctaHeight = isPad ? 42.0f : 36.0f;
    CGFloat ctaMargin = isPad ? 22.0f : 18.0f;
    _ctaPill = [[UIView alloc] initWithFrame:CGRectMake(ctaMargin, h - ctaHeight - (isPad ? 22.0f : 16.0f), w - ctaMargin * 2, ctaHeight)];
    _ctaPill.layer.cornerRadius = ctaHeight / 2.0f;
    _ctaPill.layer.cornerCurve = kCACornerCurveContinuous;
    [_cardView addSubview:_ctaPill];

    _ctaLabel = [[UILabel alloc] initWithFrame:_ctaPill.bounds];
    _ctaLabel.font = [UIFont systemFontOfSize:(isPad ? 15.0f : 14.0f) weight:UIFontWeightSemibold];
    _ctaLabel.textAlignment = NSTextAlignmentCenter;
    [_ctaPill addSubview:_ctaLabel];

    UIContextMenuInteraction* rightClickInteraction = [[UIContextMenuInteraction alloc] initWithDelegate:self];
    [self addInteraction:rightClickInteraction];
    [self addTarget:self action:@selector(webHostClicked) forControlEvents:UIControlEventPrimaryActionTriggered];

    [self applyThemeStyling];
    return self;
}

- (void)updateContentsForWebHost:(NSDictionary *)webHost {
    BOOL light = [self isLightAppearance];
    UIColor *fnBlue = light
        ? [UIColor colorWithRed:0.09 green:0.46 blue:0.96 alpha:1.0]
        : [UIColor colorWithRed:0.16 green:0.54 blue:1.0 alpha:1.0];

    _hostLabel.text = [webHost[@"name"] length] > 0 ? webHost[@"name"] : @"飞牛 NAS";
    NSString *urlStr = webHost[@"url"] ?: @"";
    NSURL *u = [NSURL URLWithString:urlStr];
    NSString *hostPart = u.host ?: urlStr;
    if (u.port != nil) {
        hostPart = [NSString stringWithFormat:@"%@:%@", hostPart, u.port];
    }
    _subtitleLabel.text = [NSString stringWithFormat:@"Web 端 · %@", hostPart];

    _statusDot.hidden = NO;
    _statusLabel.hidden = NO;
    _statusDot.backgroundColor = fnBlue;
    _statusLabel.text = @"fnOS";
    _statusLabel.textColor = fnBlue;

    CGFloat w = self.bounds.size.width;
    [_statusLabel sizeToFit];
    CGFloat labelW = _statusLabel.frame.size.width;
    _statusLabel.frame = CGRectMake(w - 20 - labelW, 17, labelW, 16);
    _statusDot.frame = CGRectMake(CGRectGetMinX(_statusLabel.frame) - 13, 21, 8, 8);

    _ctaPill.backgroundColor = fnBlue;
    _ctaLabel.text = @"打开飞牛 Web";
    _ctaLabel.textColor = [UIColor whiteColor];
    _deviceIconView.alpha = 1.0f;
}

- (void)webHostClicked {
    if ([_callback respondsToSelector:@selector(webHostClicked:view:)]) {
        [_callback webHostClicked:_webHost view:self];
    }
}
#endif

- (void)didMoveToSuperview {
    if (self.superview != nil && _host != nil) {
        [self applyThemeStyling];
        [self updateLoop];
    }
}

- (NSString *)formattedAddressSubtitleForHost:(TemporaryHost *)host {
    NSString *addr = host.activeAddress ?: host.localAddress ?: host.address ?: host.externalAddress;
    if (addr.length == 0) {
        return @"长按可管理主机";
    }
    if ([addr hasPrefix:@"100."]) {
        return [NSString stringWithFormat:@"Tailscale · %@", addr];
    }
    if ([addr hasPrefix:@"10."] || [addr hasPrefix:@"192.168."] || [addr hasPrefix:@"172."]) {
        return [NSString stringWithFormat:@"局域网直连 · %@", addr];
    }
    return addr;
}

- (void)updateContentsForHost:(TemporaryHost*)host {
    _hostLabel.text = _host.name;
    _subtitleLabel.text = [self formattedAddressSubtitleForHost:host];

    CGFloat w = self.bounds.size.width;
    BOOL light = [self isLightAppearance];
#if !TARGET_OS_TV
    UIColor *appleBlue = [Utils nnAccentBlueColor];
#else
    UIColor *appleBlue = [UIColor colorWithRed:0.04 green:0.52 blue:1.0 alpha:1.0];
#endif
    UIColor *onlineGreen = light
        ? [UIColor colorWithRed:0.15 green:0.68 blue:0.28 alpha:1.0]
        : [UIColor colorWithRed:0.19 green:0.82 blue:0.35 alpha:1.0];
    UIColor *amber = [UIColor colorWithRed:0.95 green:0.58 blue:0.05 alpha:1.0];
    UIColor *mutedPillBg = light ? [UIColor colorWithWhite:0.0 alpha:0.06] : [UIColor colorWithWhite:1.0 alpha:0.10];
    UIColor *mutedText = light ? [UIColor colorWithWhite:0.0 alpha:0.48] : [UIColor colorWithWhite:1.0 alpha:0.50];

    if (host.state == StateOnline) {
        [_hostSpinner stopAnimating];
        _statusDot.hidden = NO;
        _statusLabel.hidden = NO;

        if (host.pairState == PairStateUnpaired) {
            _statusDot.backgroundColor = amber;
            _statusLabel.text = @"待配对";
            _statusLabel.textColor = amber;
            _ctaPill.backgroundColor = light ? [UIColor colorWithWhite:0.0 alpha:0.08] : [UIColor colorWithWhite:1.0 alpha:0.15];
            _ctaLabel.text = @"配对主机";
            _ctaLabel.textColor = light ? [UIColor blackColor] : [UIColor whiteColor];
        } else {
            _statusDot.backgroundColor = onlineGreen;
            _statusLabel.text = @"在线";
            _statusLabel.textColor = onlineGreen;
            _ctaPill.backgroundColor = appleBlue;
            _ctaLabel.text = @"进入远程";
            _ctaLabel.textColor = [UIColor whiteColor];
        }
        _deviceIconView.alpha = 1.0f;
    } else if (host.state == StateOffline) {
        [_hostSpinner stopAnimating];
        _statusDot.hidden = NO;
        _statusLabel.hidden = NO;
        _statusDot.backgroundColor = [UIColor colorWithWhite:0.55 alpha:1.0];
        _statusLabel.text = @"离线";
        _statusLabel.textColor = mutedText;
        _ctaPill.backgroundColor = mutedPillBg;
        _ctaLabel.text = @"主机离线";
        _ctaLabel.textColor = mutedText;
        _deviceIconView.alpha = 0.45f;
    } else {
        [_hostSpinner startAnimating];
        _statusDot.hidden = YES;
        _statusLabel.hidden = YES;
        _ctaPill.backgroundColor = mutedPillBg;
        _ctaLabel.text = @"正在检测...";
        _ctaLabel.textColor = mutedText;
        _deviceIconView.alpha = 0.75f;
    }

    [_statusLabel sizeToFit];
    CGFloat labelW = _statusLabel.frame.size.width;
    _statusLabel.frame = CGRectMake(w - 20 - labelW, 17, labelW, 16);
    _statusDot.frame = CGRectMake(CGRectGetMinX(_statusLabel.frame) - 13, 21, 8, 8);
}

- (void)updateLoop {
    if (self.superview == nil) {
        return;
    }
    [self updateContentsForHost:_host];
    [self performSelector:@selector(updateLoop) withObject:self afterDelay:REFRESH_CYCLE];
}

- (void)hostLongClicked:(UILongPressGestureRecognizer*)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) {
        [_callback hostLongClicked:_host view:self];
    }
}

#if !TARGET_OS_TV
- (UIContextMenuConfiguration *)contextMenuInteraction:(UIContextMenuInteraction *)interaction
                        configurationForMenuAtLocation:(CGPoint)location {
    [self cancelTrackingWithEvent:nil];
    if (_webHost != nil) {
        if ([_callback respondsToSelector:@selector(webHostLongClicked:view:)]) {
            [_callback webHostLongClicked:_webHost view:self];
        }
    } else if (_host != nil) {
        [_callback hostLongClicked:_host view:self];
    }
    return nil;
}
#endif

- (void)hostClicked {
    [_callback hostClicked:_host view:self];
}

- (void)addClicked {
    [_callback addHostClicked];
}

@end
