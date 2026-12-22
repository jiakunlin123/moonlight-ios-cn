//
//  StreamFrameViewController.m
//  Moonlight
//
//  Created by Diego Waxemberg on 1/18/14.
//  Copyright (c) 2015 Moonlight Stream. All rights reserved.
//

#import "StreamFrameViewController.h"
#import "MainFrameViewController.h"
#import "VideoDecoderRenderer.h"
#import "StreamManager.h"
#import "ControllerSupport.h"
#import "DataManager.h"
#import "Utils.h"
#import "TemporaryApp.h"
#import "HttpManager.h"
#import "HttpRequest.h"
#import "HttpResponse.h"
#import "ConnectionHelper.h"
#import "ServerInfoResponse.h"
#import "AppListResponse.h"

#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <Limelight.h>

#if TARGET_OS_TV
#import <AVFoundation/AVDisplayCriteria.h>
#import <AVKit/AVDisplayManager.h>
#import <AVKit/UIWindow.h>
#endif

@interface AVDisplayCriteria()
@property(readonly) int videoDynamicRange;
@property(readonly, nonatomic) float refreshRate;
- (id)initWithRefreshRate:(float)arg1 videoDynamicRange:(int)arg2;
@end

#if !TARGET_OS_TV
// How far a swipe from the left edge must go to end the stream. Taps and short
// drags near the edge (like on a dock at the side of the host's desktop) stay
// well under this, while a deliberate swipe easily covers it.
static const CGFloat MIN_EXIT_SWIPE_DISTANCE = 100;
#endif

@implementation StreamFrameViewController {
    ControllerSupport *_controllerSupport;
    StreamManager *_streamMan;
    TemporarySettings *_settings;
    NSTimer *_inactivityTimer;
    NSTimer *_statsUpdateTimer;
    UITapGestureRecognizer *_menuTapGestureRecognizer;
    UITapGestureRecognizer *_menuDoubleTapGestureRecognizer;
    UITapGestureRecognizer *_playPauseTapGestureRecognizer;
    UITextView *_overlayView;
    UILabel *_stageLabel;
    UILabel *_tipLabel;
    UIActivityIndicatorView *_spinner;
    StreamView *_streamView;
    UIScrollView *_scrollView;
    BOOL _userIsInteracting;
    CGSize _keyboardSize;
    UIBackgroundTaskIdentifier _bgTask;
    BOOL _isBackgrounded;
    BOOL _needsReconnectOnForeground;
    BOOL _isUserExiting;
    BOOL _isSwitchingDisplay;
    BOOL _displaySwitchWaitingHostReload;
    BOOL _initialLaunchReloadConsumed;
    NSInteger _displaySwitchGeneration;
    NSOperationQueue *_streamOpQueue;
    
#if !TARGET_OS_TV
    UIScreenEdgePanGestureRecognizer *_exitSwipeRecognizer;
    UIButton *_quickSettingsFab;
    CGPoint _fabDragStart;
    UIView *_quickDrawerDimView;
    UIView *_quickDrawerPanel;
    UIVisualEffectView *_quickDrawerBlur;
    UIScrollView *_quickDrawerScroll;
    UILabel *_drawerMouseValLabel;
    UILabel *_drawerScrollValLabel;
    UILabel *_drawerKbScaleValLabel;
    UILabel *_drawerBitrateValLabel;
    UISegmentedControl *_drawerDisplaySeg;
    UISegmentedControl *_drawerTouchSeg;
    UISegmentedControl *_drawerKbModeSeg;
    UISwitch *_drawerNumpadSwitch;
    UISwitch *_drawerThreeFingerKbSwitch;
    UISegmentedControl *_drawerThemeSeg;
    UISegmentedControl *_drawerQualitySeg;
    UISegmentedControl *_drawerResSeg;
    UISegmentedControl *_drawerFpsSeg;
    UISlider *_drawerBitrateSlider;
    UISlider *_drawerMouseSlider;
    UISlider *_drawerScrollSlider;
    UISlider *_drawerKbScaleSlider;
    UISegmentedControl *_drawerScalingSeg;
    UISwitch *_drawerHostMuteSwitch;
    UISwitch *_drawerStatsSwitch;
#endif
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    
#if !TARGET_OS_TV
    [[self revealViewController] setPrimaryViewController:self];
#endif
}

#if TARGET_OS_TV
- (void)controllerPauseButtonPressed:(id)sender { }
- (void)controllerPauseButtonDoublePressed:(id)sender {
    Log(LOG_I, @"Menu double-pressed -- backing out of stream");
    [self returnToMainFrame];
}
- (void)controllerPlayPauseButtonPressed:(id)sender {
    Log(LOG_I, @"Play/Pause button pressed -- backing out of stream");
    [self returnToMainFrame];
}
#endif


- (void)viewDidLoad
{
    [super viewDidLoad];
    
    [self.navigationController setNavigationBarHidden:YES animated:YES];
    
    [UIApplication sharedApplication].idleTimerDisabled = YES;
    
    _settings = [[[DataManager alloc] init] getSettings];
    _bgTask = UIBackgroundTaskInvalid;
    _isBackgrounded = NO;
    _needsReconnectOnForeground = NO;
    _isUserExiting = NO;
    
    _stageLabel = [[UILabel alloc] init];
    [_stageLabel setUserInteractionEnabled:NO];
    [_stageLabel setText:[NSString stringWithFormat:@"正在启动 %@...", self.streamConfig.appName]];
    [_stageLabel sizeToFit];
    _stageLabel.textAlignment = NSTextAlignmentCenter;
    _stageLabel.textColor = [UIColor whiteColor];
    _stageLabel.center = CGPointMake(self.view.frame.size.width / 2, self.view.frame.size.height / 2);
    
    _spinner = [[UIActivityIndicatorView alloc] init];
    [_spinner setUserInteractionEnabled:NO];
#if TARGET_OS_TV
    [_spinner setActivityIndicatorViewStyle:UIActivityIndicatorViewStyleLarge];
#else
    [_spinner setActivityIndicatorViewStyle:UIActivityIndicatorViewStyleMedium];
#endif
    [_spinner setColor:[UIColor whiteColor]];
    [_spinner sizeToFit];
    [_spinner startAnimating];
    _spinner.center = CGPointMake(self.view.frame.size.width / 2, self.view.frame.size.height / 2 - _stageLabel.frame.size.height - _spinner.frame.size.height);
    
    _controllerSupport = [[ControllerSupport alloc] initWithConfig:self.streamConfig delegate:self];
    _inactivityTimer = nil;
    
    _streamView = [[StreamView alloc] initWithFrame:self.view.frame];
    [_streamView setupStreamView:_controllerSupport interactionDelegate:self config:self.streamConfig];
    
#if TARGET_OS_TV
    if (!_menuTapGestureRecognizer || !_menuDoubleTapGestureRecognizer || !_playPauseTapGestureRecognizer) {
        _menuTapGestureRecognizer = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(controllerPauseButtonPressed:)];
        _menuTapGestureRecognizer.allowedPressTypes = @[@(UIPressTypeMenu)];

        _playPauseTapGestureRecognizer = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(controllerPlayPauseButtonPressed:)];
        _playPauseTapGestureRecognizer.allowedPressTypes = @[@(UIPressTypePlayPause)];
        
        _menuDoubleTapGestureRecognizer = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(controllerPauseButtonDoublePressed:)];
        _menuDoubleTapGestureRecognizer.numberOfTapsRequired = 2;
        [_menuTapGestureRecognizer requireGestureRecognizerToFail:_menuDoubleTapGestureRecognizer];
        _menuDoubleTapGestureRecognizer.allowedPressTypes = @[@(UIPressTypeMenu)];
    }
    
    [self.view addGestureRecognizer:_menuTapGestureRecognizer];
    [self.view addGestureRecognizer:_menuDoubleTapGestureRecognizer];
    [self.view addGestureRecognizer:_playPauseTapGestureRecognizer];

#else
    _exitSwipeRecognizer = [[UIScreenEdgePanGestureRecognizer alloc] initWithTarget:self action:@selector(edgeSwiped:)];
    _exitSwipeRecognizer.edges = UIRectEdgeLeft;
    
    // Only a finger can swipe to end the stream, so dragging a mouse
    // along the edge of the screen won't end it
    _exitSwipeRecognizer.allowedTouchTypes = @[@(UITouchTypeDirect)];
    
    _exitSwipeRecognizer.delaysTouchesBegan = NO;
    _exitSwipeRecognizer.delaysTouchesEnded = NO;
    
    [self.view addGestureRecognizer:_exitSwipeRecognizer];
#endif
    
    _tipLabel = [[UILabel alloc] init];
    [_tipLabel setUserInteractionEnabled:NO];
    
#if TARGET_OS_TV
    [_tipLabel setText:@"提示：按 Apple TV 遥控器的播放/暂停键断开连接"];
#else
    [_tipLabel setText:@"提示：从屏幕左侧边缘向右滑动可断开连接"];
#endif
    
    [_tipLabel sizeToFit];
    _tipLabel.textColor = [UIColor whiteColor];
    _tipLabel.textAlignment = NSTextAlignmentCenter;
    _tipLabel.center = CGPointMake(self.view.frame.size.width / 2, self.view.frame.size.height * 0.9);
    
    [self startStreamSessionWithReconnecting:NO];
    
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applicationWillResignActive:)
                                                 name:UIApplicationWillResignActiveNotification
                                               object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(applicationDidBecomeActive:)
                                                 name: UIApplicationDidBecomeActiveNotification
                                               object: nil];
    
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(applicationDidEnterBackground:)
                                                 name: UIApplicationDidEnterBackgroundNotification
                                               object: nil];

#if 0
    // FIXME: This doesn't work reliably on iPad for some reason. Showing and hiding the keyboard
    // several times in a row will not correctly restore the state of the UIScrollView.
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(keyboardWillShow:)
                                                 name: UIKeyboardWillShowNotification
                                               object: nil];
    
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(keyboardWillHide:)
                                                 name: UIKeyboardWillHideNotification
                                               object: nil];
#endif
    
    // Add StreamView directly in both relative and absolute modes so 2-finger tap/scroll
    // gestures reach AbsoluteTouchHandler instead of being intercepted by UIScrollView.
    [self.view addSubview:_streamView];
    
    [self.view addSubview:_stageLabel];
    [self.view addSubview:_spinner];
    [self.view addSubview:_tipLabel];

#if !TARGET_OS_TV
    [self setupInStreamQuickSettingsUI];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshQuickDrawerTheme) name:NNThemeDidChangeNotification object:nil];
#endif
}

#if !TARGET_OS_TV
- (void)setupInStreamQuickSettingsUI {
    CGFloat fabSize = 36.0f;
    _quickSettingsFab = [UIButton buttonWithType:UIButtonTypeSystem];
    _quickSettingsFab.frame = CGRectMake(self.view.bounds.size.width - fabSize - 14.0f, 52.0f, fabSize, fabSize);
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightMedium];
    [_quickSettingsFab setImage:[UIImage systemImageNamed:@"gearshape.fill" withConfiguration:cfg] forState:UIControlStateNormal];
    _quickSettingsFab.tintColor = [UIColor whiteColor];
    _quickSettingsFab.backgroundColor = [UIColor colorWithRed:0.10 green:0.11 blue:0.13 alpha:0.65];
    _quickSettingsFab.layer.cornerRadius = fabSize / 2.0f;
    _quickSettingsFab.layer.borderWidth = 0.6f;
    _quickSettingsFab.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.25].CGColor;
    _quickSettingsFab.alpha = 0.40f;
    [_quickSettingsFab addTarget:self action:@selector(openQuickSettingsDrawer) forControlEvents:UIControlEventTouchUpInside];

    UIPanGestureRecognizer *fabPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleFabDrag:)];
    [_quickSettingsFab addGestureRecognizer:fabPan];
    [self.view addSubview:_quickSettingsFab];

    // Dimming backdrop
    _quickDrawerDimView = [[UIView alloc] initWithFrame:self.view.bounds];
    _quickDrawerDimView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.32];
    _quickDrawerDimView.alpha = 0.0f;
    _quickDrawerDimView.hidden = YES;
    UITapGestureRecognizer *dismissTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(closeQuickSettingsDrawer)];
    [_quickDrawerDimView addGestureRecognizer:dismissTap];
    [self.view addSubview:_quickDrawerDimView];

    // Slide-over Liquid Glass panel on right
    CGFloat drawerW = 316.0f;
    _quickDrawerPanel = [[UIView alloc] initWithFrame:CGRectMake(self.view.bounds.size.width, 0, drawerW, self.view.bounds.size.height)];
    _quickDrawerPanel.hidden = YES;
    _quickDrawerPanel.layer.cornerRadius = 22.0f;
    _quickDrawerPanel.layer.cornerCurve = kCACornerCurveContinuous;
    _quickDrawerPanel.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMinXMaxYCorner;
    _quickDrawerPanel.clipsToBounds = YES;
    _quickDrawerPanel.layer.borderWidth = 0.7f;
    [self.view addSubview:_quickDrawerPanel];

    _quickDrawerBlur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark]];
    _quickDrawerBlur.frame = _quickDrawerPanel.bounds;
    _quickDrawerBlur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_quickDrawerPanel addSubview:_quickDrawerBlur];

    _quickDrawerScroll = [[UIScrollView alloc] initWithFrame:_quickDrawerPanel.bounds];
    _quickDrawerScroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _quickDrawerScroll.showsVerticalScrollIndicator = NO;
    [_quickDrawerPanel addSubview:_quickDrawerScroll];

    [self populateQuickDrawerControls];
    [self refreshQuickDrawerTheme];
}

- (UIView *)createDrawerCardAtX:(CGFloat)x y:(CGFloat)y width:(CGFloat)w {
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(x, y, w, 10)];
    card.tag = 7001;
    card.layer.cornerRadius = 13.0f;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 0.5f;
    [_quickDrawerScroll addSubview:card];
    return card;
}

- (void)addDrawerSepToCard:(UIView *)card atY:(CGFloat)y {
    UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(12.0f, y, card.bounds.size.width - 12.0f, 0.5f)];
    sep.tag = 7002;
    [card addSubview:sep];
}

- (CGFloat)addDrawerSegRowToCard:(UIView *)card title:(NSString *)title seg:(UISegmentedControl *)seg atY:(CGFloat)y {
    CGFloat innerW = card.bounds.size.width - 24.0f;
    UILabel *lb = [[UILabel alloc] initWithFrame:CGRectMake(12.0f, y + 9.0f, innerW, 18.0f)];
    lb.text = title;
    lb.font = [UIFont systemFontOfSize:13.0f weight:UIFontWeightMedium];
    [card addSubview:lb];
    seg.frame = CGRectMake(12.0f, y + 31.0f, innerW, 28.0f);
    [card addSubview:seg];
    return y + 68.0f;
}

- (CGFloat)addDrawerSwitchRowToCard:(UIView *)card title:(NSString *)title isOn:(BOOL)isOn action:(SEL)action outSwitch:(UISwitch * __strong *)outSw atY:(CGFloat)y {
    CGFloat rowH = 44.0f;
    CGFloat cardW = card.bounds.size.width;
    UILabel *lb = [[UILabel alloc] initWithFrame:CGRectMake(12.0f, y, cardW - 78.0f, rowH)];
    lb.text = title;
    lb.font = [UIFont systemFontOfSize:13.0f weight:UIFontWeightRegular];
    [card addSubview:lb];

    UISwitch *sw = [[UISwitch alloc] init];
    sw.on = isOn;
    [Utils styleIOSSwitch:sw];
    sw.center = CGPointMake(cardW - 12.0f - sw.bounds.size.width / 2.0f, y + rowH / 2.0f);
    if (action != NULL) {
        [sw addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    }
    [card addSubview:sw];
    if (outSw) *outSw = sw;
    return y + rowH;
}

- (CGFloat)addDrawerSliderRowToCard:(UIView *)card title:(NSString *)title valueText:(NSString *)valText slider:(UISlider *)slider outValLabel:(UILabel * __strong *)outLb atY:(CGFloat)y {
    CGFloat innerW = card.bounds.size.width - 24.0f;
    UILabel *lb = [[UILabel alloc] initWithFrame:CGRectMake(12.0f, y + 9.0f, innerW - 72.0f, 18.0f)];
    lb.text = title;
    lb.font = [UIFont systemFontOfSize:13.0f weight:UIFontWeightMedium];
    [card addSubview:lb];

    UILabel *valLb = [[UILabel alloc] initWithFrame:CGRectMake(12.0f + innerW - 72.0f, y + 9.0f, 72.0f, 18.0f)];
    valLb.text = valText;
    valLb.font = [UIFont monospacedDigitSystemFontOfSize:13.0f weight:UIFontWeightSemibold];
    valLb.textAlignment = NSTextAlignmentRight;
    valLb.tag = 8888;
    [card addSubview:valLb];
    if (outLb) *outLb = valLb;

    slider.frame = CGRectMake(12.0f, y + 29.0f, innerW, 26.0f);
    [Utils styleIOSSlider:slider];
    [card addSubview:slider];
    return y + 61.0f;
}

- (void)populateQuickDrawerControls {
    CGFloat pad = 16.0f;
    CGFloat w = 316.0f - pad * 2;
    CGFloat y = 22.0f;

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(pad + 2, y, w - 36, 26)];
    title.text = @"连接设置";
    title.font = [UIFont systemFontOfSize:20.0f weight:UIFontWeightBold];
    [_quickDrawerScroll addSubview:title];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(pad + w - 32, y - 2, 32, 30);
    [closeBtn setTitle:@"✕" forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont systemFontOfSize:17.0f weight:UIFontWeightSemibold];
    [closeBtn addTarget:self action:@selector(closeQuickSettingsDrawer) forControlEvents:UIControlEventTouchUpInside];
    [_quickDrawerScroll addSubview:closeBtn];

    // Quick action row: Keyboard toggle + Find Cursor
    y += 38;
    CGFloat halfW = (w - 8.0f) / 2.0f;
    UIButton *kbToggleBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    kbToggleBtn.frame = CGRectMake(pad, y, halfW, 35);
    [kbToggleBtn setTitle:@"呼出 / 收起键盘" forState:UIControlStateNormal];
    [kbToggleBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    kbToggleBtn.titleLabel.font = [UIFont systemFontOfSize:13.0f weight:UIFontWeightSemibold];
    kbToggleBtn.backgroundColor = [Utils nnAccentBlueColor];
    kbToggleBtn.layer.cornerRadius = 10.0f;
    kbToggleBtn.tag = 9001;
    [kbToggleBtn addTarget:self action:@selector(drawerToggleKeyboardTapped) forControlEvents:UIControlEventTouchUpInside];
    [_quickDrawerScroll addSubview:kbToggleBtn];

    UIButton *findCursorBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    findCursorBtn.frame = CGRectMake(pad + halfW + 8.0f, y, halfW, 35);
    [findCursorBtn setTitle:@"找回鼠标" forState:UIControlStateNormal];
    [findCursorBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    findCursorBtn.titleLabel.font = [UIFont systemFontOfSize:13.0f weight:UIFontWeightSemibold];
    findCursorBtn.backgroundColor = [UIColor colorWithWhite:0.35 alpha:0.65];
    findCursorBtn.layer.cornerRadius = 10.0f;
    findCursorBtn.tag = 9003;
    [findCursorBtn addTarget:self action:@selector(drawerFindCursorTapped) forControlEvents:UIControlEventTouchUpInside];
    [_quickDrawerScroll addSubview:findCursorBtn];

    // Card 1: 外观与显示器
    y += 46;
    UIView *card1 = [self createDrawerCardAtX:pad y:y width:w];
    CGFloat cy = 0;

    _drawerThemeSeg = [[UISegmentedControl alloc] initWithItems:@[@"跟随系统", @"浅色", @"深色"]];
    _drawerThemeSeg.selectedSegmentIndex = [Utils appearanceMode];
    [_drawerThemeSeg addTarget:self action:@selector(drawerThemeChanged:) forControlEvents:UIControlEventValueChanged];
    cy = [self addDrawerSegRowToCard:card1 title:@"外观模式" seg:_drawerThemeSeg atY:cy];
    [self addDrawerSepToCard:card1 atY:cy];

    _drawerDisplaySeg = [[UISegmentedControl alloc] initWithItems:@[@"主屏 (1)", @"副屏 (2)"]];
    _drawerDisplaySeg.selectedSegmentIndex = [Utils selectedDisplayIndex];
    [_drawerDisplaySeg addTarget:self action:@selector(drawerDisplayChanged:) forControlEvents:UIControlEventValueChanged];
    cy = [self addDrawerSegRowToCard:card1 title:@"切换显示器（不换主副屏）" seg:_drawerDisplaySeg atY:cy];

    card1.frame = CGRectMake(pad, y, w, cy);
    y += cy + 12;

    // Card 2: 触控与键盘
    UIView *card2 = [self createDrawerCardAtX:pad y:y width:w];
    cy = 0;

    _drawerTouchSeg = [[UISegmentedControl alloc] initWithItems:@[@"触控板", @"触摸屏"]];
    _drawerTouchSeg.selectedSegmentIndex = _settings.absoluteTouchMode ? 1 : 0;
    [_drawerTouchSeg addTarget:self action:@selector(drawerTouchModeChanged:) forControlEvents:UIControlEventValueChanged];
    cy = [self addDrawerSegRowToCard:card2 title:@"触控模式" seg:_drawerTouchSeg atY:cy];
    [self addDrawerSepToCard:card2 atY:cy];

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    float mouseSens = [defaults floatForKey:@"MLMouseSensitivity"];
    if (mouseSens < 0.5f || mouseSens > 3.0f) mouseSens = 1.0f;
    float scrollSens = [defaults floatForKey:@"MLScrollSensitivity"];
    if (scrollSens < 0.5f || scrollSens > 3.0f) scrollSens = 1.0f;

    _drawerMouseSlider = [[UISlider alloc] init];
    _drawerMouseSlider.minimumValue = 0.5f;
    _drawerMouseSlider.maximumValue = 3.0f;
    _drawerMouseSlider.value = mouseSens;
    [_drawerMouseSlider addTarget:self action:@selector(drawerMouseSensChanged:) forControlEvents:UIControlEventValueChanged];
    cy = [self addDrawerSliderRowToCard:card2 title:@"鼠标灵敏度" valueText:[NSString stringWithFormat:@"%.1fx", mouseSens] slider:_drawerMouseSlider outValLabel:&_drawerMouseValLabel atY:cy];
    [self addDrawerSepToCard:card2 atY:cy];

    _drawerScrollSlider = [[UISlider alloc] init];
    _drawerScrollSlider.minimumValue = 0.5f;
    _drawerScrollSlider.maximumValue = 3.0f;
    _drawerScrollSlider.value = scrollSens;
    [_drawerScrollSlider addTarget:self action:@selector(drawerScrollSensChanged:) forControlEvents:UIControlEventValueChanged];
    cy = [self addDrawerSliderRowToCard:card2 title:@"滚动灵敏度" valueText:[NSString stringWithFormat:@"%.1fx", scrollSens] slider:_drawerScrollSlider outValLabel:&_drawerScrollValLabel atY:cy];
    [self addDrawerSepToCard:card2 atY:cy];

    _drawerKbModeSeg = [[UISegmentedControl alloc] initWithItems:@[@"系统键盘", @"悬浮全键盘"]];
    _drawerKbModeSeg.selectedSegmentIndex = [Utils keyboardMode];
    [_drawerKbModeSeg addTarget:self action:@selector(drawerKbModeChanged:) forControlEvents:UIControlEventValueChanged];
    cy = [self addDrawerSegRowToCard:card2 title:@"键盘方案" seg:_drawerKbModeSeg atY:cy];
    [self addDrawerSepToCard:card2 atY:cy];

    cy = [self addDrawerSwitchRowToCard:card2 title:@"显示小数字键盘" isOn:[Utils floatingKeyboardShowNumpad] action:@selector(drawerNumpadSwitchChanged:) outSwitch:&_drawerNumpadSwitch atY:cy];
    [self addDrawerSepToCard:card2 atY:cy];

    cy = [self addDrawerSwitchRowToCard:card2 title:@"三指轻点呼出键盘" isOn:[Utils threeFingerKeyboardToggleEnabled] action:@selector(drawerThreeFingerKbSwitchChanged:) outSwitch:&_drawerThreeFingerKbSwitch atY:cy];
    [self addDrawerSepToCard:card2 atY:cy];

    float kbScale = [Utils floatingKeyboardScale];
    _drawerKbScaleSlider = [[UISlider alloc] init];
    _drawerKbScaleSlider.minimumValue = 0.7f;
    _drawerKbScaleSlider.maximumValue = 1.3f;
    _drawerKbScaleSlider.value = kbScale;
    [_drawerKbScaleSlider addTarget:self action:@selector(drawerKbScaleChanged:) forControlEvents:UIControlEventValueChanged];
    cy = [self addDrawerSliderRowToCard:card2 title:@"悬浮键盘大小" valueText:[NSString stringWithFormat:@"%d%%", (int)roundf(kbScale * 100.0f)] slider:_drawerKbScaleSlider outValLabel:&_drawerKbScaleValLabel atY:cy];

    card2.frame = CGRectMake(pad, y, w, cy);
    y += cy + 12;

    // Card 3: 画质与声音
    UIView *card3 = [self createDrawerCardAtX:pad y:y width:w];
    cy = 0;

    _drawerQualitySeg = [[UISegmentedControl alloc] initWithItems:@[@"流畅 720p", @"高清 1080p", @"原画 全屏"]];
    _drawerQualitySeg.selectedSegmentIndex = UISegmentedControlNoSegment;
    [_drawerQualitySeg addTarget:self action:@selector(drawerQualityPresetChanged:) forControlEvents:UIControlEventValueChanged];
    cy = [self addDrawerSegRowToCard:card3 title:@"画质快捷预设" seg:_drawerQualitySeg atY:cy];
    [self addDrawerSepToCard:card3 atY:cy];

    _drawerResSeg = [[UISegmentedControl alloc] initWithItems:@[@"720p", @"1080p", @"4K", @"全屏"]];
    cy = [self addDrawerSegRowToCard:card3 title:@"分辨率" seg:_drawerResSeg atY:cy];
    [self addDrawerSepToCard:card3 atY:cy];

    _drawerFpsSeg = [[UISegmentedControl alloc] initWithItems:@[@"30 FPS", @"60 FPS", @"120 FPS"]];
    cy = [self addDrawerSegRowToCard:card3 title:@"帧率" seg:_drawerFpsSeg atY:cy];
    [self addDrawerSepToCard:card3 atY:cy];

    float mbps = MAX(2.0f, MIN(100.0f, self.streamConfig.bitRate / 1000.0f));
    _drawerBitrateSlider = [[UISlider alloc] init];
    _drawerBitrateSlider.minimumValue = 2.0f;
    _drawerBitrateSlider.maximumValue = 100.0f;
    _drawerBitrateSlider.value = mbps;
    [_drawerBitrateSlider addTarget:self action:@selector(drawerBitrateChanged:) forControlEvents:UIControlEventValueChanged];
    cy = [self addDrawerSliderRowToCard:card3 title:@"视频码率" valueText:[NSString stringWithFormat:@"%.0f Mbps", mbps] slider:_drawerBitrateSlider outValLabel:&_drawerBitrateValLabel atY:cy];
    [self addDrawerSepToCard:card3 atY:cy];

    _drawerScalingSeg = [[UISegmentedControl alloc] initWithItems:@[@"适应", @"填充", @"拉伸"]];
    _drawerScalingSeg.selectedSegmentIndex = _settings.videoScalingMode;
    cy = [self addDrawerSegRowToCard:card3 title:@"视频缩放" seg:_drawerScalingSeg atY:cy];
    [self addDrawerSepToCard:card3 atY:cy];

    cy = [self addDrawerSwitchRowToCard:card3 title:@"被控端静音（电脑不发声）" isOn:(!self.streamConfig.playAudioOnPC) action:NULL outSwitch:&_drawerHostMuteSwitch atY:cy];
    [self addDrawerSepToCard:card3 atY:cy];

    UIButton *applyStreamBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    applyStreamBtn.frame = CGRectMake(12.0f, cy + 10.0f, w - 24.0f, 36.0f);
    [applyStreamBtn setTitle:@"应用画质 / 静音并重连" forState:UIControlStateNormal];
    [applyStreamBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    applyStreamBtn.titleLabel.font = [UIFont systemFontOfSize:13.5f weight:UIFontWeightSemibold];
    applyStreamBtn.backgroundColor = [Utils nnAccentBlueColor];
    applyStreamBtn.layer.cornerRadius = 10.0f;
    applyStreamBtn.tag = 9001;
    [applyStreamBtn addTarget:self action:@selector(drawerApplyStreamParamsTapped) forControlEvents:UIControlEventTouchUpInside];
    [card3 addSubview:applyStreamBtn];
    cy += 56.0f;

    card3.frame = CGRectMake(pad, y, w, cy);
    y += cy + 12;

    // Card 4: 统计悬浮窗
    UIView *card4 = [self createDrawerCardAtX:pad y:y width:w];
    cy = [self addDrawerSwitchRowToCard:card4 title:@"性能统计悬浮窗" isOn:(_statsUpdateTimer != nil || _settings.statsOverlay) action:@selector(drawerStatsSwitchChanged:) outSwitch:&_drawerStatsSwitch atY:0];
    card4.frame = CGRectMake(pad, y, w, cy);
    y += cy + 16;

    // Disconnect button
    UIButton *exitBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    exitBtn.frame = CGRectMake(pad, y, w, 38);
    [exitBtn setTitle:@"断开并返回主机列表" forState:UIControlStateNormal];
    [exitBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    exitBtn.titleLabel.font = [UIFont systemFontOfSize:14.0f weight:UIFontWeightSemibold];
    exitBtn.backgroundColor = [UIColor colorWithRed:0.90 green:0.24 blue:0.22 alpha:0.92];
    exitBtn.layer.cornerRadius = 11.0f;
    exitBtn.tag = 9002;
    [exitBtn addTarget:self action:@selector(drawerExitTapped) forControlEvents:UIControlEventTouchUpInside];
    [_quickDrawerScroll addSubview:exitBtn];

    _quickDrawerScroll.contentSize = CGSizeMake(316.0f, y + 66.0f);
}

- (void)styleDrawerViewsRecursively:(UIView *)container blue:(UIColor *)blue primary:(UIColor *)primary segBg:(UIColor *)segBg light:(BOOL)light {
    for (UIView *sub in container.subviews) {
        if (sub.tag == 7001) {
            sub.backgroundColor = [Utils nnGroupedCardBackgroundColor];
            sub.layer.borderColor = [Utils nnCardBorderColor].CGColor;
            [self styleDrawerViewsRecursively:sub blue:blue primary:primary segBg:segBg light:light];
        } else if (sub.tag == 7002) {
            sub.backgroundColor = [Utils nnSeparatorColor];
        } else if ([sub isKindOfClass:[UILabel class]]) {
            ((UILabel *)sub).textColor = (sub.tag == 8888) ? blue : primary;
        } else if ([sub isKindOfClass:[UISegmentedControl class]]) {
            UISegmentedControl *seg = (UISegmentedControl *)sub;
            seg.selectedSegmentTintColor = light ? [UIColor whiteColor] : [UIColor colorWithWhite:0.34 alpha:0.95];
            seg.backgroundColor = segBg;
            [seg setTitleTextAttributes:@{NSForegroundColorAttributeName: primary, NSFontAttributeName: [UIFont systemFontOfSize:12.0f weight:UIFontWeightMedium]} forState:UIControlStateNormal];
            [seg setTitleTextAttributes:@{NSForegroundColorAttributeName: primary, NSFontAttributeName: [UIFont systemFontOfSize:12.0f weight:UIFontWeightSemibold]} forState:UIControlStateSelected];
        } else if ([sub isKindOfClass:[UISlider class]]) {
            [Utils styleIOSSlider:(UISlider *)sub];
        } else if ([sub isKindOfClass:[UISwitch class]]) {
            [Utils styleIOSSwitch:(UISwitch *)sub];
        } else if ([sub isKindOfClass:[UIButton class]] && sub.tag == 9001) {
            sub.backgroundColor = blue;
        }
    }
}

- (void)refreshQuickDrawerTheme {
    BOOL light = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleLight);
    _quickDrawerBlur.effect = [UIBlurEffect effectWithStyle:(light ? UIBlurEffectStyleSystemChromeMaterialLight : UIBlurEffectStyleSystemChromeMaterialDark)];
    _quickDrawerPanel.layer.borderColor = [Utils nnCardBorderColor].CGColor;
    UIColor *blue = [Utils nnAccentBlueColor];
    UIColor *primary = [Utils nnPrimaryTextColor];
    UIColor *segBg = [Utils nnSegmentBackgroundColor];

    [self styleDrawerViewsRecursively:_quickDrawerScroll blue:blue primary:primary segBg:segBg light:light];
}

- (void)handleFabDrag:(UIPanGestureRecognizer *)pan {
    if (pan.state == UIGestureRecognizerStateBegan) {
        _fabDragStart = _quickSettingsFab.center;
        _quickSettingsFab.alpha = 0.85f;
    } else if (pan.state == UIGestureRecognizerStateChanged) {
        CGPoint t = [pan translationInView:self.view];
        CGFloat cx = MAX(26, MIN(self.view.bounds.size.width - 26, _fabDragStart.x + t.x));
        CGFloat cy = MAX(42, MIN(self.view.bounds.size.height - 42, _fabDragStart.y + t.y));
        _quickSettingsFab.center = CGPointMake(cx, cy);
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        CGFloat targetX = (_quickSettingsFab.center.x < self.view.bounds.size.width / 2.0f)
            ? 28.0f
            : (self.view.bounds.size.width - 28.0f);
        [UIView animateWithDuration:0.22 animations:^{
            self->_quickSettingsFab.center = CGPointMake(targetX, self->_quickSettingsFab.center.y);
            self->_quickSettingsFab.alpha = 0.40f;
        }];
    }
}

- (void)openQuickSettingsDrawer {
    [self refreshQuickDrawerTheme];
    _drawerDisplaySeg.selectedSegmentIndex = [Utils selectedDisplayIndex];
    _drawerTouchSeg.selectedSegmentIndex = _settings.absoluteTouchMode ? 1 : 0;
    _drawerKbModeSeg.selectedSegmentIndex = [Utils keyboardMode];
    _drawerNumpadSwitch.on = [Utils floatingKeyboardShowNumpad];
    _drawerThreeFingerKbSwitch.on = [Utils threeFingerKeyboardToggleEnabled];
    _drawerThemeSeg.selectedSegmentIndex = [Utils appearanceMode];
    _drawerStatsSwitch.on = (_statsUpdateTimer != nil);
    _drawerHostMuteSwitch.on = !self.streamConfig.playAudioOnPC;
    _drawerScalingSeg.selectedSegmentIndex = _settings.videoScalingMode;
    float kbScale = [Utils floatingKeyboardScale];
    _drawerKbScaleSlider.value = kbScale;
    _drawerKbScaleValLabel.text = [NSString stringWithFormat:@"%d%%", (int)roundf(kbScale * 100.0f)];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    float mouseSens = [defaults floatForKey:@"MLMouseSensitivity"];
    if (mouseSens < 0.5f || mouseSens > 3.0f) mouseSens = 1.0f;
    float scrollSens = [defaults floatForKey:@"MLScrollSensitivity"];
    if (scrollSens < 0.5f || scrollSens > 3.0f) scrollSens = 1.0f;
    _drawerMouseSlider.value = mouseSens;
    _drawerMouseValLabel.text = [NSString stringWithFormat:@"%.1fx", mouseSens];
    _drawerScrollSlider.value = scrollSens;
    _drawerScrollValLabel.text = [NSString stringWithFormat:@"%.1fx", scrollSens];
    if (_settings.resolutionMode == RESOLUTION_MODE_FULL || _settings.resolutionMode == RESOLUTION_MODE_SAFE_AREA) {
        _drawerResSeg.selectedSegmentIndex = 3;
    } else if (self.streamConfig.height <= 720) {
        _drawerResSeg.selectedSegmentIndex = 0;
    } else if (self.streamConfig.height <= 1080) {
        _drawerResSeg.selectedSegmentIndex = 1;
    } else {
        _drawerResSeg.selectedSegmentIndex = 2;
    }
    if (self.streamConfig.frameRate <= 30) _drawerFpsSeg.selectedSegmentIndex = 0;
    else if (self.streamConfig.frameRate <= 60) _drawerFpsSeg.selectedSegmentIndex = 1;
    else _drawerFpsSeg.selectedSegmentIndex = 2;
    float mbps = MAX(2.0f, MIN(100.0f, self.streamConfig.bitRate / 1000.0f));
    _drawerBitrateSlider.value = mbps;
    _drawerBitrateValLabel.text = [NSString stringWithFormat:@"%.0f Mbps", mbps];

    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;
    CGFloat drawerW = 316.0f;
    _quickDrawerDimView.frame = self.view.bounds;
    _quickDrawerPanel.frame = CGRectMake(w, 0, drawerW, h);
    _quickDrawerDimView.hidden = NO;
    _quickDrawerPanel.hidden = NO;
    [self.view bringSubviewToFront:_quickDrawerDimView];
    [self.view bringSubviewToFront:_quickDrawerPanel];

    [UIView animateWithDuration:0.24 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self->_quickDrawerDimView.alpha = 1.0f;
        self->_quickDrawerPanel.frame = CGRectMake(w - drawerW, 0, drawerW, h);
    } completion:nil];
}

- (void)closeQuickSettingsDrawer {
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;
    CGFloat drawerW = 316.0f;
    [UIView animateWithDuration:0.20 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
        self->_quickDrawerDimView.alpha = 0.0f;
        self->_quickDrawerPanel.frame = CGRectMake(w, 0, drawerW, h);
    } completion:^(BOOL finished) {
        self->_quickDrawerDimView.hidden = YES;
        self->_quickDrawerPanel.hidden = YES;
    }];
}

- (void)drawerDisplayChanged:(UISegmentedControl *)sender {
    NSInteger idx = sender.selectedSegmentIndex;
    [Utils setSelectedDisplayIndex:idx];
    [self closeQuickSettingsDrawer];

    if (self.activeHost == nil) {
        return;
    }

    _displaySwitchGeneration++;
    NSInteger gen = _displaySwitchGeneration;
    _isSwitchingDisplay = YES;
    _displaySwitchWaitingHostReload = NO;
    [_statsUpdateTimer invalidate];
    _statsUpdateTimer = nil;
    [_streamMan stopStream];

    [_stageLabel setText:[NSString stringWithFormat:@"正在切换至%@...", (idx == 1 ? @"副屏 (2)" : @"主屏 (1)")]];
    [_stageLabel sizeToFit];
    _stageLabel.center = CGPointMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2);
    _stageLabel.hidden = NO;
    [_spinner startAnimating];

    TemporaryHost *host = self.activeHost;
    NSString *targetName = (idx == 1) ? @"Desktop 2" : @"Desktop";
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        HttpManager *hMan = [[HttpManager alloc] initWithHost:host];
        HttpResponse *quitResp = [[HttpResponse alloc] init];
        [hMan executeRequestSynchronously:[HttpRequest requestForResponse:quitResp withUrlRequest:[hMan newQuitAppRequest]]];

        // Resolve targetApp from cached appList or refresh live from Sunshine
        TemporaryApp *targetApp = nil;
        for (TemporaryApp *app in host.appList) {
            if ([app.name caseInsensitiveCompare:targetName] == NSOrderedSame) {
                targetApp = app;
                break;
            }
        }
        if (targetApp == nil) {
            AppListResponse *appResp = [ConnectionHelper getAppListForHost:host];
            if ([appResp isStatusOk]) {
                for (TemporaryApp *app in [appResp getAppList]) {
                    if ([app.name caseInsensitiveCompare:targetName] == NSOrderedSame) {
                        targetApp = app;
                        break;
                    }
                }
            }
        }
        usleep(280 * 1000);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_isUserExiting || gen != self->_displaySwitchGeneration) {
                return;
            }
            if (targetApp == nil) {
                self->_isSwitchingDisplay = NO;
                [self->_spinner stopAnimating];
                self->_stageLabel.hidden = YES;
                UIAlertController *err = [UIAlertController alertControllerWithTitle:@"未找到目标屏幕配置"
                                                                             message:[NSString stringWithFormat:@"主机端未发现 %@，请确认 Sunshine 应用列表。", targetName]
                                                                      preferredStyle:UIAlertControllerStyleAlert];
                [err addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
                [self presentViewController:err animated:YES completion:nil];
                return;
            }
            self.streamConfig.appID = targetApp.id;
            self.streamConfig.appName = targetApp.name;
            self->_displaySwitchWaitingHostReload = YES;
            [self startStreamSessionWithReconnecting:YES];
        });
    });
}

- (void)beginPollingHostAndReconnectForDisplaySwitch {
    if (_isUserExiting) {
        return;
    }
    _displaySwitchWaitingHostReload = NO;
    _initialLaunchReloadConsumed = YES;
    _isSwitchingDisplay = YES;
    NSInteger gen = _displaySwitchGeneration;
    [_streamMan stopStream];

    dispatch_async(dispatch_get_main_queue(), ^{
        [self->_stageLabel setText:@"正在重载主机显示器..."];
        [self->_stageLabel sizeToFit];
        self->_stageLabel.center = CGPointMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2);
        self->_stageLabel.hidden = NO;
        [self->_spinner startAnimating];
    });

    TemporaryHost *host = self.activeHost;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        // Wait for detached reloader to terminate old Sunshine & launch new Sunshine
        usleep(1200 * 1000);
        BOOL hostOnline = NO;
        if (host != nil) {
            HttpManager *hMan = [[HttpManager alloc] initWithHost:host];
            for (int attempt = 0; attempt < 16; attempt++) {
                if (self->_isUserExiting || gen != self->_displaySwitchGeneration) {
                    return;
                }
                ServerInfoResponse *resp = [[ServerInfoResponse alloc] init];
                [hMan executeRequestSynchronously:[HttpRequest requestForResponse:resp withUrlRequest:[hMan newHttpServerInfoRequest]]];
                if ([resp isStatusOk]) {
                    hostOnline = YES;
                    break;
                }
                usleep(700 * 1000);
            }
        } else {
            usleep(1600 * 1000);
            hostOnline = YES;
        }

        if (self->_isUserExiting || gen != self->_displaySwitchGeneration) {
            return;
        }
        if (hostOnline) {
            // Brief grace period so Sunshine finishes initializing VideoToolbox & RTSP listeners
            usleep(350 * 1000);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (self->_isUserExiting || gen != self->_displaySwitchGeneration) {
                    return;
                }
                [self->_stageLabel setText:@"正在连接新显示器..."];
                [self->_stageLabel sizeToFit];
                self->_stageLabel.center = CGPointMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2);
                self->_isSwitchingDisplay = NO;
                [self startStreamSessionWithReconnecting:YES];
            });
        } else {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (self->_isUserExiting || gen != self->_displaySwitchGeneration) {
                    return;
                }
                self->_isSwitchingDisplay = NO;
                [self->_spinner stopAnimating];
                UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"切换显示器超时"
                                                                               message:@"主机端 Sunshine 重载时间较长，是否继续重试连接？"
                                                                        preferredStyle:UIAlertControllerStyleAlert];
                [alert addAction:[UIAlertAction actionWithTitle:@"重试连接" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
                    [self startStreamSessionWithReconnecting:YES];
                }]];
                [alert addAction:[UIAlertAction actionWithTitle:@"返回主机列表" style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
                    [self returnToMainFrame];
                }]];
                [self presentViewController:alert animated:YES completion:nil];
            });
        }
    });
}

- (void)drawerFindCursorTapped {
    [self closeQuickSettingsDrawer];
    [_streamView nudgeCursorAwake:YES];
}

- (void)drawerNumpadSwitchChanged:(UISwitch *)sender {
    [_streamView setFloatingKeyboardShowNumpad:sender.isOn];
}

- (void)drawerThreeFingerKbSwitchChanged:(UISwitch *)sender {
    [Utils setThreeFingerKeyboardToggleEnabled:sender.isOn];
}

- (void)drawerQualityPresetChanged:(UISegmentedControl *)sender {
    if (sender.selectedSegmentIndex == 0) {
        _drawerResSeg.selectedSegmentIndex = 0; // 720p
        _drawerBitrateSlider.value = 10.0f;
    } else if (sender.selectedSegmentIndex == 1) {
        _drawerResSeg.selectedSegmentIndex = 1; // 1080p
        _drawerBitrateSlider.value = 20.0f;
    } else if (sender.selectedSegmentIndex == 2) {
        _drawerResSeg.selectedSegmentIndex = 3; // Full
        _drawerBitrateSlider.value = 40.0f;
    }
    _drawerBitrateValLabel.text = [NSString stringWithFormat:@"%.0f Mbps", _drawerBitrateSlider.value];
}

- (void)drawerBitrateChanged:(UISlider *)sender {
    float mbps = roundf(sender.value);
    _drawerBitrateValLabel.text = [NSString stringWithFormat:@"%.0f Mbps", mbps];
}

- (void)drawerApplyStreamParamsTapped {
    [self closeQuickSettingsDrawer];

    NSInteger fps = 60;
    if (_drawerFpsSeg.selectedSegmentIndex == 0) fps = 30;
    else if (_drawerFpsSeg.selectedSegmentIndex == 2) fps = 120;
    UIScreen *screen = self.view.window.windowScene.screen ?: [UIScreen mainScreen];
    if (fps > screen.maximumFramesPerSecond) {
        fps = (NSInteger)screen.maximumFramesPerSecond;
    }

    NSInteger width = 1920, height = 1080;
    ResolutionMode resMode = RESOLUTION_MODE_FIXED;
    if (_drawerResSeg.selectedSegmentIndex == 0) {
        width = 1280; height = 720;
    } else if (_drawerResSeg.selectedSegmentIndex == 1) {
        width = 1920; height = 1080;
    } else if (_drawerResSeg.selectedSegmentIndex == 2) {
        width = 3840; height = 2160;
    } else {
        resMode = RESOLUTION_MODE_FULL;
        CGSize fullRes = [Utils getDisplayResolutionForWindow:self.view.window safeArea:NO];
        width = (NSInteger)fullRes.width;
        height = (NSInteger)fullRes.height;
    }

    NSInteger bitrateKbps = (NSInteger)roundf(_drawerBitrateSlider.value) * 1000;
    BOOL playAudioOnPC = !_drawerHostMuteSwitch.isOn; // ON = 被控端静音 -> playAudioOnPC = NO
    uint32_t scalingMode = (uint32_t)_drawerScalingSeg.selectedSegmentIndex;

    // Persist unified settings
    _settings.width = @(width);
    _settings.height = @(height);
    _settings.resolutionMode = resMode;
    _settings.framerate = @(fps);
    _settings.bitrate = @(bitrateKbps);
    _settings.playAudioOnPC = playAudioOnPC;
    _settings.videoScalingMode = scalingMode;

    DataManager *dataMan = [[DataManager alloc] init];
    [dataMan saveSettingsWithBitrate:bitrateKbps
                           framerate:fps
                              height:height
                               width:width
                      resolutionMode:resMode
                         audioConfig:[_settings.audioConfig integerValue]
                    onscreenControls:0
                       optimizeGames:NO
                     multiController:NO
                     swapABXYButtons:NO
                           audioOnPC:playAudioOnPC
                      preferredCodec:_settings.preferredCodec
                      useFramePacing:_settings.useFramePacing
                           enableHdr:_settings.enableHdr
                   absoluteTouchMode:_settings.absoluteTouchMode
                        statsOverlay:_settings.statsOverlay
                    videoScalingMode:scalingMode];

    // Apply to live StreamConfiguration and seamlessly reconnect
    self.streamConfig.width = (int)width;
    self.streamConfig.height = (int)height;
    self.streamConfig.frameRate = (int)fps;
    self.streamConfig.bitRate = (int)bitrateKbps;
    self.streamConfig.playAudioOnPC = playAudioOnPC;

    _isSwitchingDisplay = YES;
    _displaySwitchWaitingHostReload = NO;
    [_statsUpdateTimer invalidate];
    _statsUpdateTimer = nil;
    [_streamMan stopStream];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self->_isSwitchingDisplay = NO;
        if (!self->_isUserExiting) {
            [self startStreamSessionWithReconnecting:YES];
        }
    });
}

- (void)drawerTouchModeChanged:(UISegmentedControl *)sender {
    BOOL absolute = (sender.selectedSegmentIndex == 1);
    _settings.absoluteTouchMode = absolute;
    [_streamView setAbsoluteTouchModeEnabled:absolute];
    DataManager *dataMan = [[DataManager alloc] init];
    [dataMan saveSettingsWithBitrate:[_settings.bitrate integerValue]
                           framerate:[_settings.framerate integerValue]
                              height:[_settings.height integerValue]
                               width:[_settings.width integerValue]
                      resolutionMode:_settings.resolutionMode
                         audioConfig:[_settings.audioConfig integerValue]
                    onscreenControls:[_settings.onscreenControls integerValue]
                       optimizeGames:_settings.optimizeGames
                     multiController:_settings.multiController
                     swapABXYButtons:_settings.swapABXYButtons
                           audioOnPC:_settings.playAudioOnPC
                      preferredCodec:_settings.preferredCodec
                      useFramePacing:_settings.useFramePacing
                           enableHdr:_settings.enableHdr
                   absoluteTouchMode:absolute
                        statsOverlay:_settings.statsOverlay
                    videoScalingMode:_settings.videoScalingMode];
}

- (void)drawerMouseSensChanged:(UISlider *)sender {
    float val = roundf(sender.value * 10.0f) / 10.0f;
    [[NSUserDefaults standardUserDefaults] setFloat:val forKey:@"MLMouseSensitivity"];
    _drawerMouseValLabel.text = [NSString stringWithFormat:@"%.1fx", val];
}

- (void)drawerScrollSensChanged:(UISlider *)sender {
    float val = roundf(sender.value * 10.0f) / 10.0f;
    [[NSUserDefaults standardUserDefaults] setFloat:val forKey:@"MLScrollSensitivity"];
    _drawerScrollValLabel.text = [NSString stringWithFormat:@"%.1fx", val];
}

- (void)drawerKbModeChanged:(UISegmentedControl *)sender {
    [Utils setKeyboardMode:sender.selectedSegmentIndex];
    [_streamView applyKeyboardModeFromPreferences];
}

- (void)drawerToggleKeyboardTapped {
    [self closeQuickSettingsDrawer];
    [_streamView toggleKeyboardVisibility];
}

- (void)drawerKbScaleChanged:(UISlider *)sender {
    float val = roundf(sender.value * 20.0f) / 20.0f;
    _drawerKbScaleValLabel.text = [NSString stringWithFormat:@"%d%%", (int)roundf(val * 100.0f)];
    [_streamView updateFloatingKeyboardScale:val];
}

- (void)drawerThemeChanged:(UISegmentedControl *)sender {
    [Utils setAppearanceMode:sender.selectedSegmentIndex];
    [self refreshQuickDrawerTheme];
}

- (void)drawerStatsSwitchChanged:(UISwitch *)sender {
    BOOL enable = sender.isOn;
    _settings.statsOverlay = enable;
    if (enable) {
        if (_statsUpdateTimer == nil) {
            _statsUpdateTimer = [NSTimer scheduledTimerWithTimeInterval:1.0f
                                                                 target:self
                                                               selector:@selector(updateStatsOverlay)
                                                               userInfo:nil
                                                                repeats:YES];
        }
    } else {
        [_statsUpdateTimer invalidate];
        _statsUpdateTimer = nil;
        [self updateOverlayText:nil];
    }
}

- (void)drawerExitTapped {
    [self closeQuickSettingsDrawer];
    [self returnToMainFrame];
}
#endif

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];

    // Our view can change size mid-stream (rotation, iPad multitasking, or
    // folding and unfolding a foldable like iPhone Duo), so keep the stream
    // filling it. The StreamView will adapt the video and on-screen controls.
    CGRect bounds = self.view.bounds;
    if (_scrollView != nil) {
        if (!CGRectEqualToRect(_scrollView.frame, bounds)) {
            [_scrollView setZoomScale:1.0f animated:NO];
            _scrollView.frame = bounds;
            _streamView.frame = bounds;
            _scrollView.contentSize = bounds.size;
        }
    }
    else if (!CGRectEqualToRect(_streamView.frame, bounds)) {
        _streamView.frame = bounds;
    }

    _stageLabel.center = CGPointMake(bounds.size.width / 2, bounds.size.height / 2);
    _spinner.center = CGPointMake(bounds.size.width / 2, bounds.size.height / 2 - _stageLabel.frame.size.height - _spinner.frame.size.height);
    _tipLabel.center = CGPointMake(bounds.size.width / 2, bounds.size.height * 0.9);
    if (_overlayView != nil) {
        _overlayView.center = CGPointMake(bounds.size.width / 2, _overlayView.frame.size.height / 2);
    }
#if !TARGET_OS_TV
    if (_quickSettingsFab != nil) {
        CGFloat cx = (_quickSettingsFab.center.x < bounds.size.width / 2.0f) ? 28.0f : (bounds.size.width - 28.0f);
        CGFloat cy = MAX(42.0f, MIN(bounds.size.height - 42.0f, _quickSettingsFab.center.y));
        _quickSettingsFab.center = CGPointMake(cx, cy);
        [self.view bringSubviewToFront:_quickSettingsFab];
    }
    if (_quickDrawerDimView != nil && !_quickDrawerDimView.hidden) {
        _quickDrawerDimView.frame = bounds;
        _quickDrawerPanel.frame = CGRectMake(bounds.size.width - 316.0f, 0, 316.0f, bounds.size.height);
        [self.view bringSubviewToFront:_quickDrawerDimView];
        [self.view bringSubviewToFront:_quickDrawerPanel];
    }
#endif
}

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView {
    return _streamView;
}

- (void)startStreamSessionWithReconnecting:(BOOL)reconnecting {
    [UIApplication sharedApplication].idleTimerDisabled = YES;
    [_stageLabel setText:[NSString stringWithFormat:(reconnecting ? @"正在重新连接 %@..." : @"正在启动 %@..."), self.streamConfig.appName]];
    [_stageLabel sizeToFit];
    _stageLabel.center = CGPointMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2);
    _stageLabel.hidden = NO;
    _tipLabel.hidden = NO;
    [_spinner startAnimating];
    
    _streamMan = [[StreamManager alloc] initWithConfig:self.streamConfig
                                            renderView:_streamView
                                   connectionCallbacks:self];
    _streamOpQueue = [[NSOperationQueue alloc] init];
    [_streamOpQueue addOperation:_streamMan];
}

- (void)endKeepAliveBackgroundTask {
    if (_bgTask != UIBackgroundTaskInvalid) {
        UIBackgroundTaskIdentifier task = _bgTask;
        _bgTask = UIBackgroundTaskInvalid;
        [[UIApplication sharedApplication] endBackgroundTask:task];
    }
}

- (void)willMoveToParentViewController:(UIViewController *)parent {
    // Only cleanup when we're being destroyed
    if (parent == nil) {
        _isUserExiting = YES;
        [self endKeepAliveBackgroundTask];
        [_controllerSupport cleanup];
        [UIApplication sharedApplication].idleTimerDisabled = NO;
        [_streamMan stopStream];
        if (_inactivityTimer != nil) {
            [_inactivityTimer invalidate];
            _inactivityTimer = nil;
        }
        [[NSNotificationCenter defaultCenter] removeObserver:self];
    }
}

#if 0
- (void)keyboardWillShow:(NSNotification *)notification {
    _keyboardSize = [[[notification userInfo] objectForKey:UIKeyboardFrameBeginUserInfoKey] CGRectValue].size;

    [UIView animateWithDuration:0.3 animations:^{
        CGRect frame = self->_scrollView.frame;
        frame.size.height -= self->_keyboardSize.height;
        self->_scrollView.frame = frame;
    }];
}

-(void)keyboardWillHide:(NSNotification *)notification {
    // NOTE: UIKeyboardFrameEndUserInfoKey returns a different keyboard size
    // than UIKeyboardFrameBeginUserInfoKey, so it's unsuitable for use here
    // to undo the changes made by keyboardWillShow.
    
    [UIView animateWithDuration:0.3 animations:^{
        CGRect frame = self->_scrollView.frame;
        frame.size.height += self->_keyboardSize.height;
        self->_scrollView.frame = frame;
    }];
}
#endif

- (void)updateStatsOverlay {
    NSString* overlayText = [self->_streamMan getStatsOverlayText];
    
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateOverlayText:overlayText];
    });
}

- (void)updateOverlayText:(NSString*)text {
    if (_overlayView == nil) {
        _overlayView = [[UITextView alloc] init];
#if !TARGET_OS_TV
        [_overlayView setEditable:NO];
#endif
        [_overlayView setUserInteractionEnabled:NO];
        [_overlayView setSelectable:NO];
        [_overlayView setScrollEnabled:NO];
        
        // HACK: If not using stats overlay, center the text
        if (_statsUpdateTimer == nil) {
            [_overlayView setTextAlignment:NSTextAlignmentCenter];
        }
        
        [_overlayView setTextColor:[UIColor lightGrayColor]];
        [_overlayView setBackgroundColor:[UIColor blackColor]];
#if TARGET_OS_TV
        [_overlayView setFont:[UIFont systemFontOfSize:24]];
#else
        [_overlayView setFont:[UIFont systemFontOfSize:12]];
#endif
        [_overlayView setAlpha:0.5];
        [self.view addSubview:_overlayView];
    }
    
    if (text != nil) {
        // We set our bounds to the maximum width in order to work around a bug where
        // sizeToFit interacts badly with the UITextView's line breaks, causing the
        // width to get smaller and smaller each time as more line breaks are inserted.
        [_overlayView setBounds:CGRectMake(self.view.frame.origin.x,
                                           _overlayView.frame.origin.y,
                                           self.view.frame.size.width,
                                           _overlayView.frame.size.height)];
        [_overlayView setText:text];
        [_overlayView sizeToFit];
        [_overlayView setCenter:CGPointMake(self.view.frame.size.width / 2, _overlayView.frame.size.height / 2)];
        [_overlayView setHidden:NO];
    }
    else {
        [_overlayView setHidden:YES];
    }
}

- (void) returnToMainFrame {
    _isUserExiting = YES;
    [self endKeepAliveBackgroundTask];
    // Reset display mode back to default
    [self updatePreferredDisplayMode:NO];
    
    [_statsUpdateTimer invalidate];
    _statsUpdateTimer = nil;
    
    [self.navigationController popToRootViewControllerAnimated:YES];
}

// This will fire if the user opens control center or gets a low battery message
- (void)applicationWillResignActive:(NSNotification *)notification {
    if (_inactivityTimer != nil) {
        [_inactivityTimer invalidate];
    }
    
#if !TARGET_OS_TV
    // Keep stream alive longer during multitasking/control center (5 minutes)
    Log(LOG_I, @"Starting inactivity termination timer");
    _inactivityTimer = [NSTimer scheduledTimerWithTimeInterval:300
                                                      target:self
                                                    selector:@selector(inactiveTimerExpired:)
                                                    userInfo:nil
                                                     repeats:NO];
#endif
}

- (void)inactiveTimerExpired:(NSTimer*)timer {
    Log(LOG_I, @"Terminating stream after inactivity");

    [self returnToMainFrame];
    
    _inactivityTimer = nil;
}

- (void)applicationDidBecomeActive:(NSNotification *)notification {
    _isBackgrounded = NO;
    [self endKeepAliveBackgroundTask];

    // Stop the background timer, since we're foregrounded again
    if (_inactivityTimer != nil) {
        Log(LOG_I, @"Stopping inactivity timer after becoming active again");
        [_inactivityTimer invalidate];
        _inactivityTimer = nil;
    }

    if (_needsReconnectOnForeground && !_isUserExiting) {
        Log(LOG_I, @"Reconnecting stream after returning from background");
        _needsReconnectOnForeground = NO;
        [self startStreamSessionWithReconnecting:YES];
    }
    else if (!_isUserExiting) {
        // Nudge mouse slightly so macOS redraws the cursor after returning to foreground
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!self->_isBackgrounded && !self->_isUserExiting) {
#if !TARGET_OS_TV
                [self->_streamView nudgeCursorAwake:NO];
#endif
            }
        });
    }
}

// This fires when the home button is pressed
- (void)applicationDidEnterBackground:(UIApplication *)application {
    _isBackgrounded = YES;

    if (_inactivityTimer != nil) {
        [_inactivityTimer invalidate];
        _inactivityTimer = nil;
    }

#if TARGET_OS_TV
    [self returnToMainFrame];
#else
    if (_isUserExiting) {
        return;
    }

    // Request iOS background execution time so quick app switches stay connected.
    // If iOS is about to suspend us, cleanly pause the stream and auto-reconnect on return.
    [self endKeepAliveBackgroundTask];
    Log(LOG_I, @"Keeping stream alive in background while iOS permits");
    __weak typeof(self) weakSelf = self;
    _bgTask = [[UIApplication sharedApplication] beginBackgroundTaskWithName:@"MoonlightStreamKeepAlive" expirationHandler:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            StreamFrameViewController *strongSelf = weakSelf;
            if (strongSelf == nil) {
                return;
            }
            if (strongSelf->_isBackgrounded && !strongSelf->_isUserExiting) {
                Log(LOG_I, @"Background keep-alive expired; pausing stream for auto-reconnect");
                strongSelf->_needsReconnectOnForeground = YES;
                [strongSelf->_statsUpdateTimer invalidate];
                strongSelf->_statsUpdateTimer = nil;
                [strongSelf->_streamMan stopStream];
            }
            [strongSelf endKeepAliveBackgroundTask];
        });
    }];
#endif
}

#if !TARGET_OS_TV
- (void)edgeSwiped:(UIScreenEdgePanGestureRecognizer*)gesture {
    // Wait for a deliberate swipe, so a tap or short drag near the edge of
    // the screen (like on a dock at the side of the host's desktop) doesn't
    // end the stream
    if (gesture.state != UIGestureRecognizerStateEnded ||
        [gesture translationInView:self.view].x < MIN_EXIT_SWIPE_DISTANCE) {
        return;
    }
    
    Log(LOG_I, @"User swiped to end stream");
    
    [self returnToMainFrame];
}
#endif

- (void) connectionStarted {
    Log(LOG_I, @"Connection started");
    _isSwitchingDisplay = NO;
    _displaySwitchWaitingHostReload = NO;
    _initialLaunchReloadConsumed = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        // Leave the spinner spinning until it's obscured by
        // the first frame of video.
        self->_stageLabel.hidden = YES;
        self->_tipLabel.hidden = YES;
        
        [self->_streamView showOnScreenControls];
        
        [self->_controllerSupport connectionEstablished];

        // Nudge cursor once on connect so macOS shows the pointer immediately
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!self->_isBackgrounded && !self->_isUserExiting) {
#if !TARGET_OS_TV
                [self->_streamView nudgeCursorAwake:NO];
#endif
            }
        });
        
        if (self->_settings.statsOverlay) {
            self->_statsUpdateTimer = [NSTimer scheduledTimerWithTimeInterval:1.0f
                                                                       target:self
                                                                     selector:@selector(updateStatsOverlay)
                                                                     userInfo:nil
                                                                      repeats:YES];
        }
    });
}

- (void)connectionTerminated:(int)errorCode {
    Log(LOG_I, @"Connection terminated: %d", errorCode);

    if (_isSwitchingDisplay) {
        if (_displaySwitchWaitingHostReload) {
            Log(LOG_I, @"Display switch triggered Sunshine reload (connectionTerminated); polling host");
            [self beginPollingHostAndReconnectForDisplaySwitch];
        }
        return;
    }

    if ((_isBackgrounded || _needsReconnectOnForeground) && !_isUserExiting) {
        Log(LOG_I, @"Stream dropped while backgrounded; will auto-reconnect on foreground");
        _needsReconnectOnForeground = YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            [self->_statsUpdateTimer invalidate];
            self->_statsUpdateTimer = nil;
        });
        [_streamMan stopStream];
        return;
    }
    
    unsigned int portFlags = LiGetPortFlagsFromTerminationErrorCode(errorCode);
    unsigned int portTestResults = LiTestClientConnectivity(CONN_TEST_SERVER, 443, portFlags);
    
    dispatch_async(dispatch_get_main_queue(), ^{
        // Allow the display to go to sleep now
        [UIApplication sharedApplication].idleTimerDisabled = NO;
        
        NSString* title;
        NSString* message;
        
        if (portTestResults != ML_TEST_RESULT_INCONCLUSIVE && portTestResults != 0) {
            title = @"连接错误";
            message = @"当前网络拦截了 NN远程，在此网络下可能无法串流。";
        }
        else {
            switch (errorCode) {
                case ML_ERROR_GRACEFUL_TERMINATION:
                    [self returnToMainFrame];
                    return;
                    
                case ML_ERROR_NO_VIDEO_TRAFFIC:
                    title = @"连接错误";
                    message = @"未收到主机传来的视频画面。";
                    if (portFlags != 0) {
                        char failingPorts[256];
                        LiStringifyPortFlags(portFlags, "\n", failingPorts, sizeof(failingPorts));
                        message = [message stringByAppendingString:[NSString stringWithFormat:@"\n\n请检查防火墙和端口转发规则：\n%s", failingPorts]];
                    }
                    break;
                    
                case ML_ERROR_NO_VIDEO_FRAME:
                    title = @"连接错误";
                    message = @"当前网络不稳定，请降低码率或更换更快的网络。";
                    break;
                    
                case ML_ERROR_UNEXPECTED_EARLY_TERMINATION:
                case ML_ERROR_PROTECTED_CONTENT:
                    title = @"连接错误";
                    message = @"主机启动串流时出错。\n\n请确认主机上未打开受版权保护的内容，或尝试重启主机。";
                    break;
                    
                case ML_ERROR_FRAME_CONVERSION:
                    title = @"连接错误";
                    message = @"主机报告视频编码错误。\n\n请尝试关闭 HDR、更改串流分辨率或修改主机显示器分辨率。";
                    break;
                    
                default:
                {
                    NSString* errorString;
                    if (abs(errorCode) > 1000) {
                        // We'll assume large errors are hex values
                        errorString = [NSString stringWithFormat:@"%08X", (uint32_t)errorCode];
                    }
                    else {
                        // Smaller values will just be printed as decimal (probably errno.h values)
                        errorString = [NSString stringWithFormat:@"%d", errorCode];
                    }
                    
                    title = @"连接已断开";
                    message = [NSString stringWithFormat: @"串流连接已中断\n\n错误码: %@", errorString];
                    break;
                }
            }
        }
        
        UIAlertController* conTermAlert = [UIAlertController alertControllerWithTitle:title
                                                                              message:message
                                                                       preferredStyle:UIAlertControllerStyleAlert];
        [Utils addHelpOptionToDialog:conTermAlert];
        [conTermAlert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action){
            [self returnToMainFrame];
        }]];
        [self presentViewController:conTermAlert animated:YES completion:nil];
    });

    [_streamMan stopStream];
}

- (void) stageStarting:(const char*)stageName {
    Log(LOG_I, @"Starting %s", stageName);
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString* lowerCase = [NSString stringWithFormat:@"正在进行: %s...", stageName];
        [self->_stageLabel setText:lowerCase];
        [self->_stageLabel sizeToFit];
        self->_stageLabel.center = CGPointMake(self.view.frame.size.width / 2, self->_stageLabel.center.y);
    });
}

- (void) stageComplete:(const char*)stageName {
}

- (void) stageFailed:(const char*)stageName withError:(int)errorCode portTestFlags:(int)portTestFlags {
    Log(LOG_I, @"Stage %s failed: %d", stageName, errorCode);

    if (_isSwitchingDisplay) {
        if (_displaySwitchWaitingHostReload) {
            Log(LOG_I, @"Display switch triggered Sunshine reload (stageFailed); polling host");
            [self beginPollingHostAndReconnectForDisplaySwitch];
        }
        return;
    }

    if ((_isBackgrounded || _needsReconnectOnForeground) && !_isUserExiting) {
        _needsReconnectOnForeground = YES;
        [_streamMan stopStream];
        return;
    }
    
    unsigned int portTestResults = LiTestClientConnectivity(CONN_TEST_SERVER, 443, portTestFlags);

    dispatch_async(dispatch_get_main_queue(), ^{
        // Allow the display to go to sleep now
        [UIApplication sharedApplication].idleTimerDisabled = NO;
        
        NSString* message = [NSString stringWithFormat:@"%s 失败（错误码 %d）", stageName, errorCode];
        if (portTestFlags != 0) {
            char failingPorts[256];
            LiStringifyPortFlags(portTestFlags, "\n", failingPorts, sizeof(failingPorts));
            message = [message stringByAppendingString:[NSString stringWithFormat:@"\n\n请检查防火墙和端口转发规则：\n%s", failingPorts]];
        }
        if (portTestResults != ML_TEST_RESULT_INCONCLUSIVE && portTestResults != 0) {
            message = [message stringByAppendingString:@"\n\n当前网络拦截了 NN远程，在此网络下可能无法串流。"];
        }
        
        UIAlertController* alert = [UIAlertController alertControllerWithTitle:@"连接失败"
                                                                       message:message
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [Utils addHelpOptionToDialog:alert];
        [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action){
            [self returnToMainFrame];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
    });
    
    [_streamMan stopStream];
}

- (void) launchFailed:(NSString*)message {
    Log(LOG_I, @"Launch failed: %@", message);

    if (_isSwitchingDisplay) {
        if (_displaySwitchWaitingHostReload) {
            [self beginPollingHostAndReconnectForDisplaySwitch];
        }
        return;
    }
    if (!_initialLaunchReloadConsumed && !_isUserExiting &&
        ([self.streamConfig.appName caseInsensitiveCompare:@"Desktop"] == NSOrderedSame ||
         [self.streamConfig.appName caseInsensitiveCompare:@"Desktop 2"] == NSOrderedSame)) {
        // First launch when Sunshine switched output_name from previous display: auto-poll and reconnect once
        [self beginPollingHostAndReconnectForDisplaySwitch];
        return;
    }
    
    dispatch_async(dispatch_get_main_queue(), ^{
        // Allow the display to go to sleep now
        [UIApplication sharedApplication].idleTimerDisabled = NO;
        
        UIAlertController* alert = [UIAlertController alertControllerWithTitle:@"连接错误"
                                                                       message:message
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [Utils addHelpOptionToDialog:alert];
        [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action){
            [self returnToMainFrame];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
    });
}

- (void)rumble:(unsigned short)controllerNumber lowFreqMotor:(unsigned short)lowFreqMotor highFreqMotor:(unsigned short)highFreqMotor {
    Log(LOG_I, @"Rumble on gamepad %d: %04x %04x", controllerNumber, lowFreqMotor, highFreqMotor);
    
    [_controllerSupport rumble:controllerNumber lowFreqMotor:lowFreqMotor highFreqMotor:highFreqMotor];
}

- (void) rumbleTriggers:(uint16_t)controllerNumber leftTrigger:(uint16_t)leftTrigger rightTrigger:(uint16_t)rightTrigger {
    Log(LOG_I, @"Trigger rumble on gamepad %d: %04x %04x", controllerNumber, leftTrigger, rightTrigger);
    
    [_controllerSupport rumbleTriggers:controllerNumber leftTrigger:leftTrigger rightTrigger:rightTrigger];
}

- (void) setMotionEventState:(uint16_t)controllerNumber motionType:(uint8_t)motionType reportRateHz:(uint16_t)reportRateHz {
    Log(LOG_I, @"Set motion state on gamepad %d: %02x %u Hz", controllerNumber, motionType, reportRateHz);
    
    [_controllerSupport setMotionEventState:controllerNumber motionType:motionType reportRateHz:reportRateHz];
}

- (void) setControllerLed:(uint16_t)controllerNumber r:(uint8_t)r g:(uint8_t)g b:(uint8_t)b {
    Log(LOG_I, @"Set controller LED on gamepad %d: l%02x%02x%02x", controllerNumber, r, g, b);
    
    [_controllerSupport setControllerLed:controllerNumber r:r g:g b:b];
}

- (void)connectionStatusUpdate:(int)status {
    Log(LOG_W, @"Connection status update: %d", status);

    // The stats overlay takes precedence over these warnings
    if (_statsUpdateTimer != nil) {
        return;
    }
    
    dispatch_async(dispatch_get_main_queue(), ^{
        switch (status) {
            case CONN_STATUS_OKAY:
                [self updateOverlayText:nil];
                break;
                
            case CONN_STATUS_POOR:
                if (self->_streamConfig.bitRate > 5000) {
                    [self updateOverlayText:@"与电脑的连接较慢\n请尝试调低码率"];
                }
                else {
                    [self updateOverlayText:@"与电脑的连接较差"];
                }
                break;
        }
    });
}

- (void) updatePreferredDisplayMode:(BOOL)streamActive {
#if TARGET_OS_TV
    UIWindow* window = self.view.window;
    if (window == nil) {
        window = [[[UIApplication sharedApplication] delegate] window];
    }
    if (window == nil) {
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                window = ((UIWindowScene*)scene).windows.firstObject;
                if (window != nil) {
                    break;
                }
            }
        }
    }
    AVDisplayManager* displayManager = [window avDisplayManager];
    
    // This logic comes from Kodi and MrMC
    if (streamActive) {
        int dynamicRange;
        
        if (LiGetCurrentHostDisplayHdrMode()) {
            dynamicRange = 2; // HDR10
        }
        else {
            dynamicRange = 0; // SDR
        }
        
        AVDisplayCriteria* displayCriteria = [[AVDisplayCriteria alloc] initWithRefreshRate:[_settings.framerate floatValue]
                                                                          videoDynamicRange:dynamicRange];
        displayManager.preferredDisplayCriteria = displayCriteria;
    }
    else {
        // Switch back to the default display mode
        displayManager.preferredDisplayCriteria = nil;
    }
#endif
}

- (void) setHdrMode:(bool)enabled {
    Log(LOG_I, @"HDR is now: %s", enabled ? "active" : "inactive");
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updatePreferredDisplayMode:YES];
    });
}

- (void) videoContentShown {
    [_spinner stopAnimating];
    [self.view setBackgroundColor:[UIColor blackColor]];
}

- (void)didReceiveMemoryWarning
{
    [super didReceiveMemoryWarning];
    // Dispose of any resources that can be recreated.
}

- (void)gamepadPresenceChanged {
#if !TARGET_OS_TV
    [self setNeedsUpdateOfHomeIndicatorAutoHidden];
#endif
}

- (void)mousePresenceChanged {
#if !TARGET_OS_TV
    [self setNeedsUpdateOfPrefersPointerLocked];
#endif
}

- (void) streamExitRequested {
    Log(LOG_I, @"Gamepad combo requested stream exit");
    
    [self returnToMainFrame];
}

- (void)userInteractionBegan {
    // Disable hiding home bar when user is interacting.
    // iOS will force it to be shown anyway, but it will
    // also discard our edges deferring system gestures unless
    // we willingly give up home bar hiding preference.
    _userIsInteracting = YES;
#if !TARGET_OS_TV
    [self setNeedsUpdateOfHomeIndicatorAutoHidden];
#endif
}

- (void)userInteractionEnded {
    // Enable home bar hiding again if conditions allow
    _userIsInteracting = NO;
#if !TARGET_OS_TV
    [self setNeedsUpdateOfHomeIndicatorAutoHidden];
#endif
}

#if !TARGET_OS_TV
// Require a confirmation when streaming to activate a system gesture
- (UIRectEdge)preferredScreenEdgesDeferringSystemGestures {
    return UIRectEdgeAll;
}

- (BOOL)prefersHomeIndicatorAutoHidden {
    if ([_controllerSupport getConnectedGamepadCount] > 0 &&
        [_streamView getCurrentOscState] == OnScreenControlsLevelOff &&
        _userIsInteracting == NO) {
        // Autohide the home bar when a gamepad is connected
        // and the on-screen controls are disabled. We can't
        // do this all the time because any touch on the display
        // will cause the home indicator to reappear, and our
        // preferredScreenEdgesDeferringSystemGestures will also
        // be suppressed (leading to possible errant exits of the
        // stream).
        return YES;
    }
    
    return NO;
}

#if defined(__IPHONE_27_1) && __IPHONE_OS_VERSION_MAX_ALLOWED >= __IPHONE_27_1
- (UIVerticalBarBehavior)preferredVerticalBarBehavior API_AVAILABLE(ios(27.1)) {
    // The stream is fullscreen video, so keep the vertical bar on
    // displays like the inner display of iPhone Duo out of the way
    return UIVerticalBarBehaviorDisabled;
}
#endif

- (BOOL)prefersPointerLocked {
    // Pointer lock breaks the UIKit mouse APIs, which is a problem because
    // GCMouse is horribly broken on iOS 14.0 for certain mice. Only lock
    // the cursor if there is a GCMouse present.
    return [GCMouse mice].count > 0;
}
#endif

@end
