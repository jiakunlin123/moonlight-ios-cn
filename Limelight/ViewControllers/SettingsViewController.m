//
//  SettingsViewController.m
//  Moonlight
//
//  Created by Diego Waxemberg on 10/27/14.
//  Copyright (c) 2014 Moonlight Stream. All rights reserved.
//

#import "SettingsViewController.h"
#import "TemporarySettings.h"
#import "DataManager.h"
#import "Utils.h"

#import <VideoToolbox/VideoToolbox.h>
#import <AVFoundation/AVFoundation.h>

enum {
    RESOLUTION_TABLE_SIZE = 7,
    RESOLUTION_TABLE_SAFE_AREA_INDEX = 4,
    RESOLUTION_TABLE_FULL_INDEX = 5,
    RESOLUTION_TABLE_CUSTOM_INDEX = RESOLUTION_TABLE_SIZE - 1,
};

@implementation SettingsViewController {
    NSInteger _bitrate;
    NSInteger _lastSelectedResolutionIndex;
    BOOL _safeAreaPadded;
    CGSize _resolutionTable[RESOLUTION_TABLE_SIZE];
    CGSize _lastWindowSize;
    UIEdgeInsets _lastWindowSafeAreaInsets;
    CGFloat _lastWindowNativeScale;
    UILabel *_mouseSensitivityLabel;
    UILabel *_mouseSensitivityValueLabel;
    UISlider *_mouseSensitivitySlider;
    UILabel *_scrollSensitivityLabel;
    UILabel *_scrollSensitivityValueLabel;
    UISlider *_scrollSensitivitySlider;
    UILabel *_settingsHeaderLabel;
    UILabel *_versionBadgeLabel;
    UILabel *_appearanceLabel;
    UISegmentedControl *_appearanceSelector;
    UILabel *_displayLabel;
    UISegmentedControl *_displaySelector;
    UILabel *_keyboardModeLabel;
    UISegmentedControl *_keyboardModeSelector;
    UISwitch *_numpadSwitch;
    UISwitch *_threeFingerKbSwitch;
    UISwitch *_hdrSwitch;
    UISwitch *_hostMuteSwitch;
    UISwitch *_statsOverlaySwitch;
    UILabel *_floatingKbScaleLabel;
    UILabel *_floatingKbScaleValueLabel;
    UISlider *_floatingKbScaleSlider;
    UILabel *_qualityPresetLabel;
    UISegmentedControl *_qualityPresetSelector;
    UILabel *_bitrateValueLabel;
    NSMutableArray<UIView *> *_groupedCards;
    NSMutableArray<UIView *> *_separators;
    CGFloat _contentBottomY;
}

@dynamic overrideUserInterfaceStyle;

static NSString* bitrateFormat = @"码率: %.1f Mbps";
static const int bitrateTable[] = {
    500,
    1000,
    1500,
    2000,
    2500,
    3000,
    4000,
    5000,
    6000,
    7000,
    8000,
    9000,
    10000,
    12000,
    15000,
    18000,
    20000,
    30000,
    40000,
    50000,
    60000,
    70000,
    80000,
    100000,
    120000,
    150000,
};

-(int)getSliderValueForBitrate:(NSInteger)bitrate {
    int i;
    
    for (i = 0; i < (sizeof(bitrateTable) / sizeof(*bitrateTable)); i++) {
        if (bitrate <= bitrateTable[i]) {
            return i;
        }
    }
    
    // Return the last entry in the table
    return i - 1;
}

- (UIWindow *)activeWindow {
    UIWindow *window = self.view.window ?: ((AppDelegate *)[UIApplication sharedApplication].delegate).window;
    if (window == nil) {
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                UIWindowScene *windowScene = (UIWindowScene*)scene;
                window = windowScene.keyWindow ?: windowScene.windows.firstObject;
                if (window != nil) {
                    break;
                }
            }
        }
    }
    return window;
}

// The safe area and full screen resolutions depend on the display we're
// shown on, which can change while we're alive (like when an iPhone Duo is
// folded or unfolded), so we recompute them whenever our window metrics change.
- (BOOL)updateDisplayResolutions {
    UIWindow *window = [self activeWindow];
    if (window == nil) {
        return NO;
    }

    CGSize windowSize = window.bounds.size;
    UIEdgeInsets safeInsets = window.safeAreaInsets;
    CGFloat nativeScale = (window.windowScene.screen ?: window.screen).nativeScale;
    if (CGSizeEqualToSize(windowSize, _lastWindowSize) &&
        UIEdgeInsetsEqualToEdgeInsets(safeInsets, _lastWindowSafeAreaInsets) &&
        nativeScale == _lastWindowNativeScale) {
        return NO;
    }

    _lastWindowSize = windowSize;
    _lastWindowSafeAreaInsets = safeInsets;
    _lastWindowNativeScale = nativeScale;

    _resolutionTable[RESOLUTION_TABLE_SAFE_AREA_INDEX] = [Utils getDisplayResolutionForWindow:window safeArea:YES];
    _resolutionTable[RESOLUTION_TABLE_FULL_INDEX] = [Utils getDisplayResolutionForWindow:window safeArea:NO];
    return YES;
}

- (void)refreshDisplayResolutions {
    NSInteger selectedResolution = [self.resolutionSelector selectedSegmentIndex];
    BOOL lastSegmentSelected = selectedResolution + 1 == [self.resolutionSelector numberOfSegments];
    if ([self updateDisplayResolutions] && !lastSegmentSelected &&
        (selectedResolution == RESOLUTION_TABLE_SAFE_AREA_INDEX || selectedResolution == RESOLUTION_TABLE_FULL_INDEX)) {
        [self updateResolutionDisplayViewText];
    }
}

// This view is rooted at a ScrollView. To make it scrollable,
// we'll update content size here.
-(void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self refreshDisplayResolutions];

    CGFloat highestViewY = _contentBottomY;
    for (UIView* view in self.scrollView.subviews) {
        if (view.tag == 7001 ||
            [view isKindOfClass:[UILabel class]] ||
            [view isKindOfClass:[UISegmentedControl class]] ||
            [view isKindOfClass:[UISlider class]]) {
            CGFloat currentViewY = view.frame.origin.y + view.frame.size.height;
            if (currentViewY > highestViewY) {
                highestViewY = currentViewY;
            }
        }
    }
    
    self.scrollView.contentSize = CGSizeMake(MAX(self.scrollView.contentSize.width, self.scrollView.bounds.size.width),
                                             highestViewY + 56);
}

// Adjust the subviews for the safe area on the iPhone X.
- (void)viewSafeAreaInsetsDidChange {
    [super viewSafeAreaInsetsDidChange];
    
    // HACK: The official safe area is much too large for our purposes
    // so we'll just use the presence of any safe area to indicate we should
    // pad by 20. The safe area can change many times (like when an iPhone Duo
    // is folded or unfolded), so only pad once and remove it when not needed.
    BOOL needsPadding = self.view.safeAreaInsets.left >= 20 || self.view.safeAreaInsets.right >= 20;
    if (needsPadding != _safeAreaPadded) {
        for (UIView* view in self.view.subviews) {
            view.frame = CGRectOffset(view.frame, needsPadding ? 20 : -20, 0);
        }
        _safeAreaPadded = needsPadding;
    }

    [self refreshDisplayResolutions];
}

- (BOOL)isCustomResolution:(CGSize)res {
    if (res.width <= 0 || res.height <= 0) {
        return NO;
    }

    // Only compare against the fixed resolutions, since a custom resolution
    // can match the display-dependent ones on some displays but not others
    for (int i = 0; i < RESOLUTION_TABLE_SAFE_AREA_INDEX; i++) {
        if (res.width == _resolutionTable[i].width && res.height == _resolutionTable[i].height) {
            return NO;
        }
    }
    
    return YES;
}

// Older versions saved the safe area and full screen resolutions as the size of
// the display they were chosen on, computed from the window size and UI scale.
- (BOOL)isLegacyDisplayResolution:(CGSize)res safeArea:(BOOL)safeArea {
    UIWindow *window = [self activeWindow];
    CGFloat width = window.frame.size.width;
    if (safeArea) {
        width -= window.safeAreaInsets.left + window.safeAreaInsets.right;
    }
    return window != nil &&
        (NSInteger)res.width == (NSInteger)(width * window.screen.scale) &&
        (NSInteger)res.height == (NSInteger)(window.frame.size.height * window.screen.scale);
}

- (void)viewDidLoad {
    [super viewDidLoad];

    // Support Follow System / Light / Dark dynamically
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleUnspecified;
    self.view.backgroundColor = [Utils nnCanvasBackgroundColor];
    self.scrollView.backgroundColor = [Utils nnCanvasBackgroundColor];
    [self registerForTraitChanges:@[[UITraitUserInterfaceStyle class]] withAction:@selector(refreshSettingsThemeColors)];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshSettingsThemeColors) name:NNThemeDidChangeNotification object:nil];
    
    DataManager* dataMan = [[DataManager alloc] init];
    TemporarySettings* currentSettings = [dataMan getSettings];
    
    // Ensure we pick a bitrate that falls exactly onto a slider notch
    _bitrate = bitrateTable[[self getSliderValueForBitrate:[currentSettings.bitrate intValue]]];

    self.resolutionDisplayView.layer.cornerRadius = 10;
    self.resolutionDisplayView.clipsToBounds = YES;
    UITapGestureRecognizer *resolutionDisplayViewTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(resolutionDisplayViewTapped:)];
    [self.resolutionDisplayView addGestureRecognizer:resolutionDisplayViewTap];
    
    _resolutionTable[0] = CGSizeMake(640, 360);
    _resolutionTable[1] = CGSizeMake(1280, 720);
    _resolutionTable[2] = CGSizeMake(1920, 1080);
    _resolutionTable[3] = CGSizeMake(3840, 2160);
    [self updateDisplayResolutions]; // safe area and full screen

    CGSize savedRes = CGSizeMake([currentSettings.width integerValue], [currentSettings.height integerValue]);

    // Treat display sizes saved by older versions as the display-matching options
    // they were chosen from, so they're saved as such and follow the display
    BOOL legacyFull = (currentSettings.resolutionMode == RESOLUTION_MODE_FIXED) && [self isCustomResolution:savedRes] && [self isLegacyDisplayResolution:savedRes safeArea:NO];
    BOOL legacySafeArea = (currentSettings.resolutionMode == RESOLUTION_MODE_FIXED) && [self isCustomResolution:savedRes] && !legacyFull && [self isLegacyDisplayResolution:savedRes safeArea:YES];

    // Don't populate the custom entry unless we have a custom resolution
    if (currentSettings.resolutionMode == RESOLUTION_MODE_FIXED && [self isCustomResolution:savedRes] && !legacyFull && !legacySafeArea) {
        _resolutionTable[RESOLUTION_TABLE_CUSTOM_INDEX] = savedRes;
    }
    else {
        _resolutionTable[RESOLUTION_TABLE_CUSTOM_INDEX] = CGSizeMake(0, 0);
    }
    
    NSInteger framerate;
    switch ([currentSettings.framerate integerValue]) {
        case 30:
            framerate = 0;
            break;
        default:
        case 60:
            framerate = 1;
            break;
        case 120:
            framerate = 2;
            break;
    }

    NSInteger resolution = 1;
    if (currentSettings.resolutionMode == RESOLUTION_MODE_SAFE_AREA || legacySafeArea) {
        resolution = RESOLUTION_TABLE_SAFE_AREA_INDEX;
    }
    else if (currentSettings.resolutionMode == RESOLUTION_MODE_FULL || legacyFull) {
        resolution = RESOLUTION_TABLE_FULL_INDEX;
    }
    else if ([self isCustomResolution:_resolutionTable[RESOLUTION_TABLE_CUSTOM_INDEX]]) {
        resolution = RESOLUTION_TABLE_CUSTOM_INDEX;
    }
    else {
        for (int i = 0; i < RESOLUTION_TABLE_SAFE_AREA_INDEX; i++) {
            if ((int) _resolutionTable[i].height == [currentSettings.height intValue]
                && (int) _resolutionTable[i].width == [currentSettings.width intValue]) {
                resolution = i;
                break;
            }
        }
    }

    // Only show the 120 FPS option if we have a > 60-ish Hz display
    UIWindow *window = [self activeWindow];
    UIScreen *screen = window.windowScene.screen ?: window.screen ?: [UIScreen mainScreen];
    if (screen.maximumFramesPerSecond <= 62) {
        [self.framerateSelector removeSegmentAtIndex:2 animated:NO];
        if (framerate >= 2) {
            framerate = 1;
        }
    }

    // Disable codec selector segments for unsupported codecs
    if (!VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1)) {
        [self.codecSelector removeSegmentAtIndex:2 animated:NO];
    }
    if (!VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC)) {
        [self.codecSelector removeSegmentAtIndex:1 animated:NO];

        // Only enable the 4K option for "recent" devices. We'll judge that by whether
        // they support HEVC decoding (A9 or later).
        [self.resolutionSelector setEnabled:NO forSegmentAtIndex:3];
    }
    switch (currentSettings.preferredCodec) {
        case CODEC_PREF_AUTO:
            [self.codecSelector setSelectedSegmentIndex:self.codecSelector.numberOfSegments - 1];
            break;
            
        case CODEC_PREF_AV1:
            [self.codecSelector setSelectedSegmentIndex:2];
            break;
            
        case CODEC_PREF_HEVC:
            [self.codecSelector setSelectedSegmentIndex:1];
            break;
            
        case CODEC_PREF_H264:
            [self.codecSelector setSelectedSegmentIndex:0];
            break;
    }
    
    if (!VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC) || !(AVPlayer.availableHDRModes & AVPlayerHDRModeHDR10)) {
        [self.hdrSelector removeAllSegments];
        [self.hdrSelector insertSegmentWithTitle:@"当前设备不支持" atIndex:0 animated:NO];
        [self.hdrSelector setEnabled:NO];
    }
    else {
        [self.hdrSelector setSelectedSegmentIndex:currentSettings.enableHdr ? 1 : 0];
    }
    
    [self.videoScalingSelector setSelectedSegmentIndex:currentSettings.videoScalingMode];
    [self.touchModeSelector setSelectedSegmentIndex:currentSettings.absoluteTouchMode ? 1 : 0];
    [self.touchModeSelector addTarget:self action:@selector(touchModeChanged) forControlEvents:UIControlEventValueChanged];
    [self.statsOverlaySelector setSelectedSegmentIndex:currentSettings.statsOverlay ? 1 : 0];
    [self.framePacingSelector setSelectedSegmentIndex:currentSettings.useFramePacing ? 1 : 0];
    // Renamed to "被控端静音": 0 = 关闭 (playAudioOnPC=YES), 1 = 开启 (playAudioOnPC=NO)
    [self.audioOnPCSelector removeAllSegments];
    [self.audioOnPCSelector insertSegmentWithTitle:@"关闭" atIndex:0 animated:NO];
    [self.audioOnPCSelector insertSegmentWithTitle:@"开启" atIndex:1 animated:NO];
    [self.audioOnPCSelector setSelectedSegmentIndex:currentSettings.playAudioOnPC ? 0 : 1];
    _lastSelectedResolutionIndex = resolution;
    [self.resolutionSelector setSelectedSegmentIndex:resolution];
    [self.resolutionSelector addTarget:self action:@selector(newResolutionChosen) forControlEvents:UIControlEventValueChanged];
    [self.framerateSelector setSelectedSegmentIndex:framerate];
    [self.framerateSelector addTarget:self action:@selector(updateBitrate) forControlEvents:UIControlEventValueChanged];
    [self.bitrateSlider setMinimumValue:0];
    [self.bitrateSlider setMaximumValue:(sizeof(bitrateTable) / sizeof(*bitrateTable)) - 1];
    [self.bitrateSlider setValue:[self getSliderValueForBitrate:_bitrate] animated:YES];
    [self.bitrateSlider addTarget:self action:@selector(bitrateSliderMoved) forControlEvents:UIControlEventValueChanged];
    [self updateBitrateText];
    [self updateResolutionDisplayViewText];
    [self applyProStudioThemeAndSensitivityControls];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self syncFromLatestPreferences];
}

- (void)syncFromLatestPreferences {
    TemporarySettings *currentSettings = [[[DataManager alloc] init] getSettings];
    _appearanceSelector.selectedSegmentIndex = [Utils appearanceMode];
    _displaySelector.selectedSegmentIndex = [Utils selectedDisplayIndex];
    _keyboardModeSelector.selectedSegmentIndex = [Utils keyboardMode];
    _numpadSwitch.on = [Utils floatingKeyboardShowNumpad];
    _threeFingerKbSwitch.on = [Utils threeFingerKeyboardToggleEnabled];
    _floatingKbScaleSlider.value = [Utils floatingKeyboardScale];

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    float mouseSens = [defaults floatForKey:@"MLMouseSensitivity"];
    if (mouseSens < 0.5f || mouseSens > 3.0f) mouseSens = 1.0f;
    float scrollSens = [defaults floatForKey:@"MLScrollSensitivity"];
    if (scrollSens < 0.5f || scrollSens > 3.0f) scrollSens = 1.0f;
    _mouseSensitivitySlider.value = mouseSens;
    _scrollSensitivitySlider.value = scrollSens;

    [self.touchModeSelector setSelectedSegmentIndex:currentSettings.absoluteTouchMode ? 1 : 0];
    _hostMuteSwitch.on = !currentSettings.playAudioOnPC;
    _statsOverlaySwitch.on = currentSettings.statsOverlay;
    if (_hdrSwitch.enabled) {
        _hdrSwitch.on = currentSettings.enableHdr;
    }
    _bitrate = bitrateTable[[self getSliderValueForBitrate:[currentSettings.bitrate intValue]]];
    [self.bitrateSlider setValue:[self getSliderValueForBitrate:_bitrate] animated:NO];
    [self updateBitrateText];
    [self updateSensitivityLabels];
    [self refreshSettingsThemeColors];
}

- (void)styleControlsRecursivelyInView:(UIView *)container
                             appleBlue:(UIColor *)appleBlue
                           primaryText:(UIColor *)primaryText
                         secondaryText:(UIColor *)secondaryText
                                 segBg:(UIColor *)segBg
                                 light:(BOOL)light {
    for (UIView *sub in container.subviews) {
        if (sub.tag == 7001) {
            sub.backgroundColor = [Utils nnGroupedCardBackgroundColor];
            sub.layer.borderColor = [Utils nnCardBorderColor].CGColor;
            sub.layer.shadowOpacity = light ? 0.06f : 0.24f;
            [self styleControlsRecursivelyInView:sub appleBlue:appleBlue primaryText:primaryText secondaryText:secondaryText segBg:segBg light:light];
        } else if (sub.tag == 7002) {
            sub.backgroundColor = [Utils nnSeparatorColor];
        } else if ([sub isKindOfClass:[UISegmentedControl class]]) {
            UISegmentedControl *seg = (UISegmentedControl *)sub;
            seg.selectedSegmentTintColor = light ? [UIColor whiteColor] : [UIColor colorWithWhite:0.34 alpha:0.95];
            seg.backgroundColor = segBg;
            [seg setTitleTextAttributes:@{NSForegroundColorAttributeName: primaryText, NSFontAttributeName: [UIFont systemFontOfSize:12.5f weight:UIFontWeightMedium]} forState:UIControlStateNormal];
            [seg setTitleTextAttributes:@{NSForegroundColorAttributeName: primaryText, NSFontAttributeName: [UIFont systemFontOfSize:12.5f weight:UIFontWeightSemibold]} forState:UIControlStateSelected];
        } else if ([sub isKindOfClass:[UISlider class]]) {
            [Utils styleIOSSlider:(UISlider *)sub];
        } else if ([sub isKindOfClass:[UISwitch class]]) {
            [Utils styleIOSSwitch:(UISwitch *)sub];
        } else if ([sub isKindOfClass:[UILabel class]]) {
            UILabel *lb = (UILabel *)sub;
            if (lb == _versionBadgeLabel || lb.tag == 7003) {
                lb.textColor = secondaryText;
            } else if (lb == _mouseSensitivityValueLabel || lb == _scrollSensitivityValueLabel || lb == _floatingKbScaleValueLabel || lb == _bitrateValueLabel) {
                lb.textColor = appleBlue;
            } else {
                lb.textColor = primaryText;
            }
        }
    }
}

- (void)refreshSettingsThemeColors {
    self.view.backgroundColor = [Utils nnCanvasBackgroundColor];
    self.scrollView.backgroundColor = [Utils nnCanvasBackgroundColor];

    UIColor *appleBlue = [Utils nnAccentBlueColor];
    UIColor *primaryText = [Utils nnPrimaryTextColor];
    UIColor *secondaryText = [Utils nnSecondaryTextColor];
    UIColor *segBg = [Utils nnSegmentBackgroundColor];
    BOOL light = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleLight);

    [self styleControlsRecursivelyInView:self.scrollView
                               appleBlue:appleBlue
                             primaryText:primaryText
                           secondaryText:secondaryText
                                   segBg:segBg
                                   light:light];

    self.resolutionDisplayView.backgroundColor = light ? [UIColor colorWithWhite:0.0 alpha:0.045] : [UIColor colorWithWhite:1.0 alpha:0.07];
    self.resolutionDisplayView.layer.borderWidth = 0.5f;
    self.resolutionDisplayView.layer.borderColor = [Utils nnCardBorderColor].CGColor;
    for (UIView *sv in self.resolutionDisplayView.subviews) {
        if ([sv isKindOfClass:[UILabel class]]) {
            ((UILabel *)sv).textColor = primaryText;
        }
    }
}

- (UILabel *)createSectionHeader:(NSString *)title atX:(CGFloat)x y:(CGFloat)y width:(CGFloat)w {
    UILabel *lb = [[UILabel alloc] initWithFrame:CGRectMake(x + 6, y, w - 12, 18)];
    lb.text = title;
    lb.font = [UIFont systemFontOfSize:12.0f weight:UIFontWeightSemibold];
    lb.tag = 7003;
    [self.scrollView addSubview:lb];
    return lb;
}

- (UIView *)createGroupedCardAtX:(CGFloat)x y:(CGFloat)y width:(CGFloat)w {
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(x, y, w, 10)];
    card.tag = 7001;
    card.layer.cornerRadius = 14.0f;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 0.5f;
    card.layer.shadowColor = [UIColor blackColor].CGColor;
    card.layer.shadowOffset = CGSizeMake(0, 3);
    card.layer.shadowRadius = 10.0f;
    [self.scrollView addSubview:card];
    [_groupedCards addObject:card];
    return card;
}

- (void)addSeparatorInCard:(UIView *)card atY:(CGFloat)y {
    UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(14.0f, y, card.bounds.size.width - 14.0f, 0.5f)];
    sep.tag = 7002;
    [card addSubview:sep];
    [_separators addObject:sep];
}

- (CGFloat)addSegmentRowToCard:(UIView *)card title:(NSString *)title control:(UISegmentedControl *)seg atY:(CGFloat)y {
    CGFloat innerW = card.bounds.size.width - 28.0f;
    UILabel *lb = [[UILabel alloc] initWithFrame:CGRectMake(14.0f, y + 10.0f, innerW, 20.0f)];
    lb.text = title;
    lb.font = [UIFont systemFontOfSize:14.0f weight:UIFontWeightMedium];
    [card addSubview:lb];

    seg.frame = CGRectMake(14.0f, y + 34.0f, innerW, 30.0f);
    [card addSubview:seg];
    return y + 74.0f;
}

- (CGFloat)addSwitchRowToCard:(UIView *)card title:(NSString *)title isOn:(BOOL)isOn action:(SEL)action outSwitch:(UISwitch * __strong *)outSw atY:(CGFloat)y {
    CGFloat rowH = 46.0f;
    CGFloat cardW = card.bounds.size.width;
    UILabel *lb = [[UILabel alloc] initWithFrame:CGRectMake(14.0f, y, cardW - 84.0f, rowH)];
    lb.text = title;
    lb.font = [UIFont systemFontOfSize:14.0f weight:UIFontWeightRegular];
    [card addSubview:lb];

    UISwitch *sw = [[UISwitch alloc] init];
    sw.on = isOn;
    [Utils styleIOSSwitch:sw];
    sw.center = CGPointMake(cardW - 14.0f - sw.bounds.size.width / 2.0f, y + rowH / 2.0f);
    if (action != NULL) {
        [sw addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    }
    [card addSubview:sw];
    if (outSw) *outSw = sw;
    return y + rowH;
}

- (CGFloat)addSliderRowToCard:(UIView *)card title:(NSString *)title slider:(UISlider *)slider valueLabel:(UILabel * __strong *)outValLabel atY:(CGFloat)y {
    CGFloat innerW = card.bounds.size.width - 28.0f;
    UILabel *lb = [[UILabel alloc] initWithFrame:CGRectMake(14.0f, y + 10.0f, innerW - 76.0f, 20.0f)];
    lb.text = title;
    lb.font = [UIFont systemFontOfSize:14.0f weight:UIFontWeightMedium];
    [card addSubview:lb];

    UILabel *valLb = [[UILabel alloc] initWithFrame:CGRectMake(14.0f + innerW - 76.0f, y + 10.0f, 76.0f, 20.0f)];
    valLb.font = [UIFont monospacedDigitSystemFontOfSize:14.0f weight:UIFontWeightSemibold];
    valLb.textAlignment = NSTextAlignmentRight;
    [card addSubview:valLb];
    if (outValLabel) *outValLabel = valLb;

    slider.frame = CGRectMake(14.0f, y + 32.0f, innerW, 28.0f);
    [Utils styleIOSSlider:slider];
    [card addSubview:slider];
    return y + 66.0f;
}

- (void)applyProStudioThemeAndSensitivityControls {
    CGFloat baseX = 14.0f;
    CGFloat controlWidth = self.bitrateSlider.frame.size.width;
    if (controlWidth <= 180) {
        controlWidth = 284.0f;
    }

    _groupedCards = [NSMutableArray array];
    _separators = [NSMutableArray array];

    // Clear legacy Storyboard subviews (removes Optimize Game / Multi-Controller / Swap ABXY / On-Screen Controls cleanly)
    for (UIView *sub in [self.scrollView.subviews copy]) {
        [sub removeFromSuperview];
    }

    TemporarySettings *currentSettings = [[[DataManager alloc] init] getSettings];
    CGFloat y = 18.0f;

    // Header row: "连接设置" + "NN远程 v1.0.2"
    _settingsHeaderLabel = [[UILabel alloc] initWithFrame:CGRectMake(baseX + 4, y, controlWidth - 110, 28)];
    _settingsHeaderLabel.text = @"连接设置";
    _settingsHeaderLabel.font = [UIFont systemFontOfSize:22.0f weight:UIFontWeightBold];
    [self.scrollView addSubview:_settingsHeaderLabel];

    NSString *ver = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"1.0.2";
    _versionBadgeLabel = [[UILabel alloc] initWithFrame:CGRectMake(baseX + controlWidth - 110, y + 5, 106, 20)];
    _versionBadgeLabel.text = [NSString stringWithFormat:@"NN远程 v%@", ver];
    _versionBadgeLabel.font = [UIFont monospacedDigitSystemFontOfSize:12.0f weight:UIFontWeightMedium];
    _versionBadgeLabel.textAlignment = NSTextAlignmentRight;
    [self.scrollView addSubview:_versionBadgeLabel];
    y += 40.0f;

    // ===== Group 1: 外观与显示 =====
    [self createSectionHeader:@"外观与显示" atX:baseX y:y width:controlWidth];
    y += 22.0f;
    UIView *card1 = [self createGroupedCardAtX:baseX y:y width:controlWidth];
    CGFloat cy = 0;

    _appearanceSelector = [[UISegmentedControl alloc] initWithItems:@[@"跟随系统", @"浅色", @"深色"]];
    _appearanceSelector.selectedSegmentIndex = [Utils appearanceMode];
    [_appearanceSelector addTarget:self action:@selector(appearanceModeChanged:) forControlEvents:UIControlEventValueChanged];
    cy = [self addSegmentRowToCard:card1 title:@"外观模式" control:_appearanceSelector atY:cy];
    [self addSeparatorInCard:card1 atY:cy];

    _displaySelector = [[UISegmentedControl alloc] initWithItems:@[@"主屏 (1)", @"副屏 (2)"]];
    _displaySelector.selectedSegmentIndex = [Utils selectedDisplayIndex];
    [_displaySelector addTarget:self action:@selector(displaySelectorChanged:) forControlEvents:UIControlEventValueChanged];
    cy = [self addSegmentRowToCard:card1 title:@"默认显示器" control:_displaySelector atY:cy];

    card1.frame = CGRectMake(baseX, y, controlWidth, cy);
    y += cy + 16.0f;

    // ===== Group 2: 触控与键盘 =====
    [self createSectionHeader:@"触控与键盘" atX:baseX y:y width:controlWidth];
    y += 22.0f;
    UIView *card2 = [self createGroupedCardAtX:baseX y:y width:controlWidth];
    cy = 0;

    cy = [self addSegmentRowToCard:card2 title:@"触控模式" control:self.touchModeSelector atY:cy];
    [self addSeparatorInCard:card2 atY:cy];

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    float mouseSens = [defaults floatForKey:@"MLMouseSensitivity"];
    if (mouseSens < 0.5f || mouseSens > 3.0f) mouseSens = 1.0f;
    float scrollSens = [defaults floatForKey:@"MLScrollSensitivity"];
    if (scrollSens < 0.5f || scrollSens > 3.0f) scrollSens = 1.0f;

    _mouseSensitivitySlider = [[UISlider alloc] init];
    _mouseSensitivitySlider.minimumValue = 0.5f;
    _mouseSensitivitySlider.maximumValue = 3.0f;
    _mouseSensitivitySlider.value = mouseSens;
    [_mouseSensitivitySlider addTarget:self action:@selector(mouseSensitivityChanged:) forControlEvents:UIControlEventValueChanged];
    cy = [self addSliderRowToCard:card2 title:@"鼠标灵敏度" slider:_mouseSensitivitySlider valueLabel:&_mouseSensitivityValueLabel atY:cy];
    [self addSeparatorInCard:card2 atY:cy];

    _scrollSensitivitySlider = [[UISlider alloc] init];
    _scrollSensitivitySlider.minimumValue = 0.5f;
    _scrollSensitivitySlider.maximumValue = 3.0f;
    _scrollSensitivitySlider.value = scrollSens;
    [_scrollSensitivitySlider addTarget:self action:@selector(scrollSensitivityChanged:) forControlEvents:UIControlEventValueChanged];
    cy = [self addSliderRowToCard:card2 title:@"滚动灵敏度" slider:_scrollSensitivitySlider valueLabel:&_scrollSensitivityValueLabel atY:cy];
    [self addSeparatorInCard:card2 atY:cy];

    _keyboardModeSelector = [[UISegmentedControl alloc] initWithItems:@[@"系统键盘", @"悬浮全键盘"]];
    _keyboardModeSelector.selectedSegmentIndex = [Utils keyboardMode];
    [_keyboardModeSelector addTarget:self action:@selector(keyboardModeChanged:) forControlEvents:UIControlEventValueChanged];
    cy = [self addSegmentRowToCard:card2 title:@"键盘方案" control:_keyboardModeSelector atY:cy];
    [self addSeparatorInCard:card2 atY:cy];

    cy = [self addSwitchRowToCard:card2 title:@"显示小数字键盘" isOn:[Utils floatingKeyboardShowNumpad] action:@selector(numpadSwitchChanged:) outSwitch:&_numpadSwitch atY:cy];
    [self addSeparatorInCard:card2 atY:cy];

    cy = [self addSwitchRowToCard:card2 title:@"三指轻点呼出键盘" isOn:[Utils threeFingerKeyboardToggleEnabled] action:@selector(threeFingerKbSwitchChanged:) outSwitch:&_threeFingerKbSwitch atY:cy];
    [self addSeparatorInCard:card2 atY:cy];

    _floatingKbScaleSlider = [[UISlider alloc] init];
    _floatingKbScaleSlider.minimumValue = 0.7f;
    _floatingKbScaleSlider.maximumValue = 1.3f;
    _floatingKbScaleSlider.value = [Utils floatingKeyboardScale];
    [_floatingKbScaleSlider addTarget:self action:@selector(floatingKbScaleChanged:) forControlEvents:UIControlEventValueChanged];
    cy = [self addSliderRowToCard:card2 title:@"悬浮键盘大小" slider:_floatingKbScaleSlider valueLabel:&_floatingKbScaleValueLabel atY:cy];

    card2.frame = CGRectMake(baseX, y, controlWidth, cy);
    y += cy + 16.0f;

    // ===== Group 3: 画质与声音 =====
    [self createSectionHeader:@"画质与声音" atX:baseX y:y width:controlWidth];
    y += 22.0f;
    UIView *card3 = [self createGroupedCardAtX:baseX y:y width:controlWidth];
    cy = 0;

    _qualityPresetSelector = [[UISegmentedControl alloc] initWithItems:@[@"流畅 720p", @"高清 1080p", @"原画 全屏"]];
    _qualityPresetSelector.selectedSegmentIndex = UISegmentedControlNoSegment;
    [_qualityPresetSelector addTarget:self action:@selector(qualityPresetChanged:) forControlEvents:UIControlEventValueChanged];
    cy = [self addSegmentRowToCard:card3 title:@"画质快捷预设" control:_qualityPresetSelector atY:cy];
    [self addSeparatorInCard:card3 atY:cy];

    cy = [self addSegmentRowToCard:card3 title:@"分辨率" control:self.resolutionSelector atY:cy];
    self.resolutionDisplayView.frame = CGRectMake(14.0f, cy - 4.0f, controlWidth - 28.0f, 32.0f);
    [card3 addSubview:self.resolutionDisplayView];
    cy += 38.0f;
    [self addSeparatorInCard:card3 atY:cy];

    cy = [self addSegmentRowToCard:card3 title:@"帧率" control:self.framerateSelector atY:cy];
    [self addSeparatorInCard:card3 atY:cy];

    cy = [self addSliderRowToCard:card3 title:@"视频码率" slider:self.bitrateSlider valueLabel:&_bitrateValueLabel atY:cy];
    [self addSeparatorInCard:card3 atY:cy];

    cy = [self addSegmentRowToCard:card3 title:@"视频缩放" control:self.videoScalingSelector atY:cy];
    [self addSeparatorInCard:card3 atY:cy];

    cy = [self addSegmentRowToCard:card3 title:@"首选编解码器" control:self.codecSelector atY:cy];
    [self addSeparatorInCard:card3 atY:cy];

    cy = [self addSegmentRowToCard:card3 title:@"帧率控制偏好" control:self.framePacingSelector atY:cy];
    [self addSeparatorInCard:card3 atY:cy];

    BOOL hdrSupported = VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC) && ((AVPlayer.availableHDRModes & AVPlayerHDRModeHDR10) != 0);
    cy = [self addSwitchRowToCard:card3 title:(hdrSupported ? @"HDR 高动态范围" : @"HDR（当前设备不支持）") isOn:(hdrSupported && currentSettings.enableHdr) action:NULL outSwitch:&_hdrSwitch atY:cy];
    _hdrSwitch.enabled = hdrSupported;
    [self addSeparatorInCard:card3 atY:cy];

    cy = [self addSwitchRowToCard:card3 title:@"被控端静音（电脑不发声）" isOn:(!currentSettings.playAudioOnPC) action:NULL outSwitch:&_hostMuteSwitch atY:cy];
    [self addSeparatorInCard:card3 atY:cy];

    cy = [self addSwitchRowToCard:card3 title:@"性能统计悬浮窗" isOn:currentSettings.statsOverlay action:NULL outSwitch:&_statsOverlaySwitch atY:cy];

    card3.frame = CGRectMake(baseX, y, controlWidth, cy);
    _contentBottomY = y + cy;

    [self updateBitrateText];
    [self updateResolutionDisplayViewText];
    [self updateSensitivityLabels];
    [self refreshSettingsThemeColors];
}

- (void)numpadSwitchChanged:(UISwitch *)sender {
    [Utils setFloatingKeyboardShowNumpad:sender.isOn];
}

- (void)threeFingerKbSwitchChanged:(UISwitch *)sender {
    [Utils setThreeFingerKeyboardToggleEnabled:sender.isOn];
}

- (void)qualityPresetChanged:(UISegmentedControl *)sender {
    if (sender.selectedSegmentIndex == 0) {
        [self.resolutionSelector setSelectedSegmentIndex:1]; // 720p
        _bitrate = 10000;
    } else if (sender.selectedSegmentIndex == 1) {
        [self.resolutionSelector setSelectedSegmentIndex:2]; // 1080p
        _bitrate = 20000;
    } else if (sender.selectedSegmentIndex == 2) {
        [self.resolutionSelector setSelectedSegmentIndex:RESOLUTION_TABLE_FULL_INDEX]; // Full
        _bitrate = 40000;
    }
    _lastSelectedResolutionIndex = [self.resolutionSelector selectedSegmentIndex];
    [self.bitrateSlider setValue:[self getSliderValueForBitrate:_bitrate] animated:YES];
    [self updateBitrateText];
    [self updateResolutionDisplayViewText];
}

- (void)appearanceModeChanged:(UISegmentedControl *)sender {
    [Utils setAppearanceMode:sender.selectedSegmentIndex];
}

- (void)displaySelectorChanged:(UISegmentedControl *)sender {
    [Utils setSelectedDisplayIndex:sender.selectedSegmentIndex];
}

- (void)keyboardModeChanged:(UISegmentedControl *)sender {
    [Utils setKeyboardMode:sender.selectedSegmentIndex];
}

- (void)floatingKbScaleChanged:(UISlider *)sender {
    float val = roundf(sender.value * 20.0f) / 20.0f;
    [Utils setFloatingKeyboardScale:val];
    [self updateSensitivityLabels];
}

- (void)updateSensitivityLabels {
    float mouseSens = roundf(_mouseSensitivitySlider.value * 10.0f) / 10.0f;
    float scrollSens = roundf(_scrollSensitivitySlider.value * 10.0f) / 10.0f;
    float kbScale = roundf(_floatingKbScaleSlider.value * 20.0f) / 20.0f;
    _mouseSensitivityValueLabel.text = [NSString stringWithFormat:@"%.1fx", mouseSens];
    _scrollSensitivityValueLabel.text = [NSString stringWithFormat:@"%.1fx", scrollSens];
    _floatingKbScaleValueLabel.text = [NSString stringWithFormat:@"%d%%", (int)roundf(kbScale * 100.0f)];
}

- (void)mouseSensitivityChanged:(UISlider *)sender {
    float val = roundf(sender.value * 10.0f) / 10.0f;
    [[NSUserDefaults standardUserDefaults] setFloat:val forKey:@"MLMouseSensitivity"];
    [self updateSensitivityLabels];
}

- (void)scrollSensitivityChanged:(UISlider *)sender {
    float val = roundf(sender.value * 10.0f) / 10.0f;
    [[NSUserDefaults standardUserDefaults] setFloat:val forKey:@"MLScrollSensitivity"];
    [self updateSensitivityLabels];
}

- (void) touchModeChanged {
    // Disable on-screen controls in absolute touch mode
    [self.onscreenControlSelector setEnabled:[self.touchModeSelector selectedSegmentIndex] == 0];
}

- (void) updateBitrate {
    NSInteger fps = [self getChosenFrameRate];
    NSInteger width = [self getChosenStreamWidth];
    NSInteger height = [self getChosenStreamHeight];
    NSInteger defaultBitrate;
    
    // This logic is shamelessly stolen from Moonlight Qt:
    // https://github.com/moonlight-stream/moonlight-qt/blob/master/app/settings/streamingpreferences.cpp
    
    // Don't scale bitrate linearly beyond 60 FPS. It's definitely not a linear
    // bitrate increase for frame rate once we get to values that high.
    float frameRateFactor = (fps <= 60 ? fps : (sqrtf(fps / 60.f) * 60.f)) / 30.f;

    // TODO: Collect some empirical data to see if these defaults make sense.
    // We're just using the values that the Shield used, as we have for years.
    struct {
        NSInteger pixels;
        int factor;
    } resTable[] = {
        { 640 * 360, 1 },
        { 854 * 480, 2 },
        { 1280 * 720, 5 },
        { 1920 * 1080, 10 },
        { 2560 * 1440, 20 },
        { 3840 * 2160, 40 },
        { -1, -1 }
    };

    // Calculate the resolution factor by linear interpolation of the resolution table
    float resolutionFactor;
    NSInteger pixels = width * height;
    for (int i = 0;; i++) {
        if (pixels == resTable[i].pixels) {
            // We can bail immediately for exact matches
            resolutionFactor = resTable[i].factor;
            break;
        }
        else if (pixels < resTable[i].pixels) {
            if (i == 0) {
                // Never go below the lowest resolution entry
                resolutionFactor = resTable[i].factor;
            }
            else {
                // Interpolate between the entry greater than the chosen resolution (i) and the entry less than the chosen resolution (i-1)
                resolutionFactor = ((float)(pixels - resTable[i-1].pixels) / (resTable[i].pixels - resTable[i-1].pixels)) * (resTable[i].factor - resTable[i-1].factor) + resTable[i-1].factor;
            }
            break;
        }
        else if (resTable[i].pixels == -1) {
            // Never go above the highest resolution entry
            resolutionFactor = resTable[i-1].factor;
            break;
        }
    }

    defaultBitrate = round(resolutionFactor * frameRateFactor) * 1000;
    _bitrate = MIN(defaultBitrate, 100000);
    [self.bitrateSlider setValue:[self getSliderValueForBitrate:_bitrate] animated:YES];
    
    [self updateBitrateText];
}

- (void) newResolutionChosen {
    BOOL lastSegmentSelected = [self.resolutionSelector selectedSegmentIndex] + 1 == [self.resolutionSelector numberOfSegments];
    if (lastSegmentSelected) {
        [self promptCustomResolutionDialog];
    }
    else {
        [self updateBitrate];
        [self updateResolutionDisplayViewText];
        _lastSelectedResolutionIndex = [self.resolutionSelector selectedSegmentIndex];
    }
}

- (void) promptCustomResolutionDialog {
    UIAlertController *alertController = [UIAlertController alertControllerWithTitle:@"输入自定义分辨率" message:nil preferredStyle:UIAlertControllerStyleAlert];

    [alertController addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.placeholder = @"视频宽度";
        textField.clearButtonMode = UITextFieldViewModeWhileEditing;
        textField.keyboardType = UIKeyboardTypeNumberPad;
        
        if (self->_resolutionTable[RESOLUTION_TABLE_CUSTOM_INDEX].width == 0) {
            textField.text = @"";
        }
        else {
            textField.text = [NSString stringWithFormat:@"%d", (int) self->_resolutionTable[RESOLUTION_TABLE_CUSTOM_INDEX].width];
        }
    }];

    [alertController addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.placeholder = @"视频高度";
        textField.clearButtonMode = UITextFieldViewModeWhileEditing;
        textField.keyboardType = UIKeyboardTypeNumberPad;
        
        if (self->_resolutionTable[RESOLUTION_TABLE_CUSTOM_INDEX].height == 0) {
            textField.text = @"";
        }
        else {
            textField.text = [NSString stringWithFormat:@"%d", (int) self->_resolutionTable[RESOLUTION_TABLE_CUSTOM_INDEX].height];
        }
    }];

    [alertController addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSArray * textfields = alertController.textFields;
        UITextField *widthField = textfields[0];
        UITextField *heightField = textfields[1];
        
        long width = [widthField.text integerValue];
        long height = [heightField.text integerValue];
        if (width <= 0 || height <= 0) {
            // Restore the previous selection
            [self.resolutionSelector setSelectedSegmentIndex:self->_lastSelectedResolutionIndex];
            return;
        }
        
        // H.264 maximum
        int maxResolutionDimension = 4096;
        if (VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC)) {
            // HEVC maximum
            maxResolutionDimension = 8192;
        }
        
        // Cap to maximum valid dimensions
        width = MIN(width, maxResolutionDimension);
        height = MIN(height, maxResolutionDimension);
        
        // Cap to minimum valid dimensions
        width = MAX(width, 256);
        height = MAX(height, 256);

        // Video encoders require even dimensions
        width &= ~1;
        height &= ~1;

        self->_resolutionTable[RESOLUTION_TABLE_CUSTOM_INDEX] = CGSizeMake(width, height);
        [self updateBitrate];
        [self updateResolutionDisplayViewText];
        self->_lastSelectedResolutionIndex = [self.resolutionSelector selectedSegmentIndex];
        
        UIAlertController *alertController = [UIAlertController alertControllerWithTitle:@"已选择自定义分辨率" message: @"自定义分辨率可能不会自动更改主机屏幕分辨率，如有需要请在主机上手动调整。\n\n若客户端或主机不支持该分辨率，可能导致串流失败。" preferredStyle:UIAlertControllerStyleAlert];
        [alertController addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alertController animated:YES completion:nil];
    }]];

    [alertController addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
        // Restore the previous selection
        [self.resolutionSelector setSelectedSegmentIndex:self->_lastSelectedResolutionIndex];
    }]];

    [self presentViewController:alertController animated:YES completion:nil];
}

- (void)resolutionDisplayViewTapped:(UITapGestureRecognizer *)sender {
    NSURL *url = [NSURL URLWithString:@"https://moonlight-stream.org/custom-resolution"];
    if ([[UIApplication sharedApplication] canOpenURL:url]) {
        [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
    }
}

- (void) updateResolutionDisplayViewText {
    NSInteger width = [self getChosenStreamWidth];
    NSInteger height = [self getChosenStreamHeight];
    CGFloat viewFrameWidth = self.resolutionDisplayView.frame.size.width;
    CGFloat viewFrameHeight = self.resolutionDisplayView.frame.size.height;
    CGFloat padding = 10;
    CGFloat fontSize = [UIFont smallSystemFontSize];
    
    for (UIView *subview in self.resolutionDisplayView.subviews) {
        [subview removeFromSuperview];
    }
    UILabel *label1 = [[UILabel alloc] init];
    label1.text = @"目标分辨率: ";
    label1.font = [UIFont systemFontOfSize:fontSize];
    [label1 sizeToFit];
    label1.frame = CGRectMake(padding, (viewFrameHeight - label1.frame.size.height) / 2, label1.frame.size.width, label1.frame.size.height);

    UILabel *label2 = [[UILabel alloc] init];
    label2.text = [NSString stringWithFormat:@"%ld x %ld", (long)width, (long)height];
    [label2 sizeToFit];
    label2.frame = CGRectMake(viewFrameWidth - label2.frame.size.width - padding, (viewFrameHeight - label2.frame.size.height) / 2, label2.frame.size.width, label2.frame.size.height);

    [self.resolutionDisplayView addSubview:label1];
    [self.resolutionDisplayView addSubview:label2];
}

- (void) bitrateSliderMoved {
    assert(self.bitrateSlider.value < (sizeof(bitrateTable) / sizeof(*bitrateTable)));
    _bitrate = bitrateTable[(int)self.bitrateSlider.value];
    [self updateBitrateText];
}

- (void) updateBitrateText {
    // Display bitrate in Mbps
    NSString *mbpsText = [NSString stringWithFormat:@"%.1f Mbps", _bitrate / 1000.];
    [self.bitrateLabel setText:[NSString stringWithFormat:bitrateFormat, _bitrate / 1000.]];
    _bitrateValueLabel.text = mbpsText;
}

- (NSInteger) getChosenFrameRate {
    switch ([self.framerateSelector selectedSegmentIndex]) {
        case 0:
            return 30;
        case 1:
            return 60;
        case 2:
            return 120;
        default:
            abort();
    }
}

- (uint32_t) getChosenCodecPreference {
    // Auto is always the last segment
    if (self.codecSelector.selectedSegmentIndex == self.codecSelector.numberOfSegments - 1) {
        return CODEC_PREF_AUTO;
    }
    else {
        switch (self.codecSelector.selectedSegmentIndex) {
            case 0:
                return CODEC_PREF_H264;
                
            case 1:
                return CODEC_PREF_HEVC;
                
            case 2:
                return CODEC_PREF_AV1;
                
            default:
                abort();
        }
    }
}

- (NSInteger) getChosenStreamHeight {
    // because the 4k resolution can be removed
    BOOL lastSegmentSelected = [self.resolutionSelector selectedSegmentIndex] + 1 == [self.resolutionSelector numberOfSegments];
    if (lastSegmentSelected) {
        return _resolutionTable[RESOLUTION_TABLE_CUSTOM_INDEX].height;
    }

    return _resolutionTable[[self.resolutionSelector selectedSegmentIndex]].height;
}

- (NSInteger) getChosenStreamWidth {
    // because the 4k resolution can be removed
    BOOL lastSegmentSelected = [self.resolutionSelector selectedSegmentIndex] + 1 == [self.resolutionSelector numberOfSegments];
    if (lastSegmentSelected) {
        return _resolutionTable[RESOLUTION_TABLE_CUSTOM_INDEX].width;
    }

    return _resolutionTable[[self.resolutionSelector selectedSegmentIndex]].width;
}

- (void) saveSettings {
    DataManager* dataMan = [[DataManager alloc] init];
    NSInteger framerate = [self getChosenFrameRate];
    NSInteger height = [self getChosenStreamHeight];
    NSInteger width = [self getChosenStreamWidth];

    // Track whether the user chose a dynamic display-matching mode so it follows
    // whichever display the stream starts on without overwriting width/height
    ResolutionMode resolutionMode = RESOLUTION_MODE_FIXED;
    NSInteger selectedResolution = [self.resolutionSelector selectedSegmentIndex];
    BOOL lastSegmentSelected = selectedResolution + 1 == [self.resolutionSelector numberOfSegments];
    if (!lastSegmentSelected && selectedResolution == RESOLUTION_TABLE_SAFE_AREA_INDEX) {
        resolutionMode = RESOLUTION_MODE_SAFE_AREA;
    }
    else if (!lastSegmentSelected && selectedResolution == RESOLUTION_TABLE_FULL_INDEX) {
        resolutionMode = RESOLUTION_MODE_FULL;
    }

    NSInteger onscreenControls = 0; // OnScreenControlsLevelOff
    BOOL optimizeGames = NO;
    BOOL multiController = NO;
    BOOL swapABXYButtons = NO;
    // "被控端静音": ON = 静音 (playAudioOnPC = NO), OFF = 发声 (playAudioOnPC = YES)
    BOOL audioOnPC = (_hostMuteSwitch != nil) ? (!_hostMuteSwitch.isOn) : ([self.audioOnPCSelector selectedSegmentIndex] == 0);
    uint32_t preferredCodec = [self getChosenCodecPreference];
    BOOL useFramePacing = [self.framePacingSelector selectedSegmentIndex] == 1;
    BOOL absoluteTouchMode = [self.touchModeSelector selectedSegmentIndex] == 1;
    BOOL statsOverlay = (_statsOverlaySwitch != nil) ? _statsOverlaySwitch.isOn : ([self.statsOverlaySelector selectedSegmentIndex] == 1);
    BOOL enableHdr = (_hdrSwitch != nil) ? (_hdrSwitch.enabled && _hdrSwitch.isOn) : ([self.hdrSelector selectedSegmentIndex] == 1);
    uint32_t videoScalingMode = (uint32_t)[self.videoScalingSelector selectedSegmentIndex];
    [dataMan saveSettingsWithBitrate:_bitrate
                           framerate:framerate
                              height:height
                               width:width
                      resolutionMode:resolutionMode
                         audioConfig:2 // Stereo
                    onscreenControls:onscreenControls
                       optimizeGames:optimizeGames
                     multiController:multiController
                     swapABXYButtons:swapABXYButtons
                           audioOnPC:audioOnPC
                      preferredCodec:preferredCodec
                      useFramePacing:useFramePacing
                           enableHdr:enableHdr
                   absoluteTouchMode:absoluteTouchMode
                        statsOverlay:statsOverlay
                    videoScalingMode:videoScalingMode];
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    // Dispose of any resources that can be recreated.
}


#pragma mark - Navigation

- (void)prepareForSegue:(UIStoryboardSegue *)segue sender:(id)sender {
}


@end
