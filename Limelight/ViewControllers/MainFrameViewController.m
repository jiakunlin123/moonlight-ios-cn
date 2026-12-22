//  MainFrameViewController.m
//  Moonlight
//
//  Created by Diego Waxemberg on 1/17/14.
//  Copyright (c) 2014 Moonlight Stream. All rights reserved.
//

@import ImageIO;
#if !TARGET_OS_TV
@import WebKit;
#endif

#import "MainFrameViewController.h"
#import "CryptoManager.h"
#import "HttpManager.h"
#import "Connection.h"
#import "StreamManager.h"
#import "Utils.h"
#import "UIComputerView.h"
#import "UIAppView.h"
#import "DataManager.h"
#import "TemporarySettings.h"
#import "WakeOnLanManager.h"
#import "AppListResponse.h"
#import "ServerInfoResponse.h"
#import "StreamFrameViewController.h"
#import "LoadingFrameViewController.h"
#import "ComputerScrollView.h"
#import "TemporaryApp.h"
#import "IdManager.h"
#import "ConnectionHelper.h"

#if !TARGET_OS_TV
#import "SettingsViewController.h"
#else
#import <sys/utsname.h>
#endif

#import <VideoToolbox/VideoToolbox.h>

#include <Limelight.h>

#if !TARGET_OS_TV
@interface NNWeakScriptMessageHandler : NSObject <WKScriptMessageHandler>
@property (nonatomic, weak) id<WKScriptMessageHandler> delegate;
- (instancetype)initWithDelegate:(id<WKScriptMessageHandler>)delegate;
@end

@implementation NNWeakScriptMessageHandler
- (instancetype)initWithDelegate:(id<WKScriptMessageHandler>)delegate {
    self = [super init];
    if (self) _delegate = delegate;
    return self;
}
- (void)userContentController:(WKUserContentController *)userContentController didReceiveScriptMessage:(WKScriptMessage *)message {
    [self.delegate userContentController:userContentController didReceiveScriptMessage:message];
}
@end

@interface NNWebHostViewController : UIViewController <WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler>
@property (nonatomic, copy) NSDictionary *webHost;
@end

@implementation NNWebHostViewController {
    WKWebView *_webView;
    UIView *_topBar;
    UIVisualEffectView *_topBarBlur;
    UILabel *_titleLabel;
    UIProgressView *_progressView;
    BOOL _autoFilledCurrentLoad;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [Utils nnCanvasBackgroundColor];

    WKWebViewConfiguration *config = [[WKWebViewConfiguration alloc] init];
    config.websiteDataStore = [WKWebsiteDataStore defaultDataStore];
    config.allowsInlineMediaPlayback = YES;
    config.allowsPictureInPictureMediaPlayback = YES;
    config.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;
    config.defaultWebpagePreferences.preferredContentMode = WKContentModeDesktop;

    WKUserContentController *ucc = [[WKUserContentController alloc] init];
    NNWeakScriptMessageHandler *weakHandler = [[NNWeakScriptMessageHandler alloc] initWithDelegate:self];
    [ucc addScriptMessageHandler:weakHandler name:@"nnSaveCreds"];

    // Capture login credentials on form submit/login click, and expose React/Vue-safe autofill helper
    NSString *js = @"(function(){\n"
    "if(window.__nnHooked) return; window.__nnHooked = true;\n"
    "function isVisible(el){ if(!el) return false; var r = el.getBoundingClientRect(); return r.width > 8 && r.height > 8 && getComputedStyle(el).visibility !== 'hidden'; }\n"
    "function findLoginInputs(){\n"
    "  var pwds = Array.from(document.querySelectorAll('input[type=\"password\"]')).filter(isVisible);\n"
    "  if(!pwds.length) return null;\n"
    "  var pwd = pwds[0];\n"
    "  var scope = pwd.closest('form') || document;\n"
    "  var all = Array.from(scope.querySelectorAll('input')).filter(isVisible);\n"
    "  var user = null;\n"
    "  for(var i=0;i<all.length;i++){\n"
    "    var el = all[i];\n"
    "    if(el === pwd) break;\n"
    "    var t = (el.type||'text').toLowerCase();\n"
    "    if(t==='text'||t==='email'||t==='tel'||t==='search'||t==='') user = el;\n"
    "  }\n"
    "  return {user:user, pwd:pwd};\n"
    "}\n"
    "function setNativeVal(el, val){\n"
    "  if(!el) return;\n"
    "  var setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value').set;\n"
    "  setter.call(el, val);\n"
    "  el.dispatchEvent(new Event('input', {bubbles:true}));\n"
    "  el.dispatchEvent(new Event('change', {bubbles:true}));\n"
    "}\n"
    "function captureNow(){\n"
    "  var f = findLoginInputs();\n"
    "  if(f && f.user && f.pwd && f.user.value && f.pwd.value){\n"
    "    try{ window.webkit.messageHandlers.nnSaveCreds.postMessage({username:f.user.value, password:f.pwd.value}); }catch(e){}\n"
    "  }\n"
    "}\n"
    "document.addEventListener('submit', captureNow, true);\n"
    "document.addEventListener('click', function(e){\n"
    "  var b = e.target && e.target.closest ? e.target.closest('button, [role=\"button\"], input[type=\"submit\"]') : null;\n"
    "  if(b) captureNow();\n"
    "}, true);\n"
    "document.addEventListener('keydown', function(e){ if(e.key === 'Enter') captureNow(); }, true);\n"
    "window.__nnFillCreds = function(u, p){\n"
    "  var f = findLoginInputs();\n"
    "  if(!f || !f.pwd) return false;\n"
    "  if(f.user && u) setNativeVal(f.user, u);\n"
    "  if(p) setNativeVal(f.pwd, p);\n"
    "  return true;\n"
    "};\n"
    "})();";
    WKUserScript *script = [[WKUserScript alloc] initWithSource:js injectionTime:WKUserScriptInjectionTimeAtDocumentEnd forMainFrameOnly:NO];
    [ucc addUserScript:script];
    config.userContentController = ucc;

    // Top bar
    _topBar = [[UIView alloc] initWithFrame:CGRectZero];
    [self.view addSubview:_topBar];

    BOOL light = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleLight);
    _topBarBlur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:(light ? UIBlurEffectStyleSystemChromeMaterialLight : UIBlurEffectStyleSystemChromeMaterialDark)]];
    [_topBar addSubview:_topBarBlur];

    UIButton *closeBtn = [self makeBarButton:@"‹ 返回" action:@selector(closeTapped) bold:YES];
    UIButton *backBtn = [self makeBarButton:@"◀" action:@selector(goBackTapped) bold:NO];
    UIButton *fwdBtn = [self makeBarButton:@"▶" action:@selector(goForwardTapped) bold:NO];
    UIButton *reloadBtn = [self makeBarButton:@"↻" action:@selector(reloadTapped) bold:NO];
    UIButton *credsBtn = [self makeBarButton:@"账号密码" action:@selector(manageCredentialsTapped) bold:NO];
    UIButton *safariBtn = [self makeBarButton:@"Safari" action:@selector(openInSafariTapped) bold:NO];
    closeBtn.tag = 101; backBtn.tag = 102; fwdBtn.tag = 103; reloadBtn.tag = 104; credsBtn.tag = 105; safariBtn.tag = 106;
    for (UIButton *b in @[closeBtn, backBtn, fwdBtn, reloadBtn, credsBtn, safariBtn]) {
        [_topBar addSubview:b];
    }

    _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _titleLabel.text = [self.webHost[@"name"] length] > 0 ? self.webHost[@"name"] : @"飞牛 NAS";
    _titleLabel.font = [UIFont systemFontOfSize:15.5f weight:UIFontWeightSemibold];
    _titleLabel.textColor = [Utils nnPrimaryTextColor];
    _titleLabel.textAlignment = NSTextAlignmentCenter;
    [_topBar addSubview:_titleLabel];

    _progressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleBar];
    _progressView.progressTintColor = [Utils nnAccentBlueColor];
    _progressView.trackTintColor = [UIColor clearColor];
    [_topBar addSubview:_progressView];

    _webView = [[WKWebView alloc] initWithFrame:CGRectZero configuration:config];
    _webView.navigationDelegate = self;
    _webView.UIDelegate = self;
    _webView.allowsBackForwardNavigationGestures = YES;
    _webView.customUserAgent = @"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15";
    [_webView addObserver:self forKeyPath:@"estimatedProgress" options:NSKeyValueObservingOptionNew context:nil];
    [self.view addSubview:_webView];

    NSString *urlStr = self.webHost[@"url"] ?: @"https://nas.linnn123.site";
    NSURL *url = [NSURL URLWithString:urlStr];
    if (url != nil) {
        [_webView loadRequest:[NSURLRequest requestWithURL:url]];
    }
}

- (void)dealloc {
    [_webView removeObserver:self forKeyPath:@"estimatedProgress"];
    [_webView.configuration.userContentController removeScriptMessageHandlerForName:@"nnSaveCreds"];
}

- (UIButton *)makeBarButton:(NSString *)title action:(SEL)action bold:(BOOL)bold {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:(bold ? 15.0f : 13.5f) weight:(bold ? UIFontWeightSemibold : UIFontWeightMedium)];
    [b setTitleColor:[Utils nnPrimaryTextColor] forState:UIControlStateNormal];
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat topInset = self.view.safeAreaInsets.top;
    CGFloat barH = 44.0f + topInset;
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;
    _topBar.frame = CGRectMake(0, 0, w, barH);
    _topBarBlur.frame = _topBar.bounds;

    CGFloat by = topInset + 4.0f;
    [_topBar viewWithTag:101].frame = CGRectMake(12, by, 62, 36);
    [_topBar viewWithTag:102].frame = CGRectMake(78, by, 34, 36);
    [_topBar viewWithTag:103].frame = CGRectMake(114, by, 34, 36);
    [_topBar viewWithTag:104].frame = CGRectMake(150, by, 34, 36);
    [_topBar viewWithTag:106].frame = CGRectMake(w - 66, by, 56, 36);
    [_topBar viewWithTag:105].frame = CGRectMake(w - 144, by, 74, 36);
    _titleLabel.frame = CGRectMake(192, by, MAX(40, w - 344), 36);
    _progressView.frame = CGRectMake(0, barH - 2.0f, w, 2.0f);
    _webView.frame = CGRectMake(0, barH, w, MAX(0, h - barH));
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if ([keyPath isEqualToString:@"estimatedProgress"]) {
        float p = (float)_webView.estimatedProgress;
        _progressView.hidden = (p >= 1.0f);
        [_progressView setProgress:(p >= 1.0f ? 0.0f : p) animated:YES];
    }
}

- (void)userContentController:(WKUserContentController *)userContentController didReceiveScriptMessage:(WKScriptMessage *)message {
    if ([message.name isEqualToString:@"nnSaveCreds"] && [message.body isKindOfClass:[NSDictionary class]]) {
        BOOL remember = (self.webHost[@"rememberCredentials"] == nil) ? YES : [self.webHost[@"rememberCredentials"] boolValue];
        if (!remember) return;
        NSString *u = message.body[@"username"];
        NSString *p = message.body[@"password"];
        NSString *hostId = self.webHost[@"id"];
        if (hostId.length > 0 && u.length > 0 && p.length > 0) {
            [Utils saveCredentialsForWebHostId:hostId username:u password:p];
        }
    }
}

- (void)attemptAutofillSavedCredentialsWithRemainingRetries:(NSInteger)retries {
    NSString *hostId = self.webHost[@"id"];
    NSDictionary *creds = [Utils credentialsForWebHostId:hostId];
    NSString *u = creds[@"username"];
    NSString *p = creds[@"password"];
    if (u.length == 0 || p.length == 0) return;

    NSData *uJson = [NSJSONSerialization dataWithJSONObject:@[u, p] options:0 error:nil];
    if (!uJson) return;
    NSString *arrStr = [[NSString alloc] initWithData:uJson encoding:NSUTF8StringEncoding];
    NSString *call = [NSString stringWithFormat:@"(function(){var a=%@; return window.__nnFillCreds ? window.__nnFillCreds(a[0], a[1]) : false;})();", arrStr];
    __weak typeof(self) weakSelf = self;
    [_webView evaluateJavaScript:call completionHandler:^(id result, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf == nil) return;
        BOOL filled = [result boolValue];
        if (filled) {
            strongSelf->_autoFilledCurrentLoad = YES;
        } else if (retries > 0) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.9 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) s2 = weakSelf;
                if (s2 != nil && !s2->_autoFilledCurrentLoad) {
                    [s2 attemptAutofillSavedCredentialsWithRemainingRetries:(retries - 1)];
                }
            });
        }
    }];
}

- (void)webView:(WKWebView *)webView didStartProvisionalNavigation:(WKNavigation *)navigation {
    _autoFilledCurrentLoad = NO;
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    BOOL remember = (self.webHost[@"rememberCredentials"] == nil) ? YES : [self.webHost[@"rememberCredentials"] boolValue];
    if (remember) {
        // Retry briefly while fnOS Vue/React SPA mounts login fields
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self attemptAutofillSavedCredentialsWithRemainingRetries:3];
        });
    }
}

- (void)webView:(WKWebView *)webView didReceiveAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential * _Nullable))completionHandler {
    if ([challenge.protectionSpace.authenticationMethod isEqualToString:NSURLAuthenticationMethodServerTrust] &&
        challenge.protectionSpace.serverTrust != NULL) {
        // Allow self-signed certificates commonly used on local LAN NAS endpoints (e.g. https://10.0.0.x:5667)
        NSURLCredential *cred = [NSURLCredential credentialForTrust:challenge.protectionSpace.serverTrust];
        completionHandler(NSURLSessionAuthChallengeUseCredential, cred);
    } else {
        completionHandler(NSURLSessionAuthChallengePerformDefaultHandling, nil);
    }
}

- (WKWebView *)webView:(WKWebView *)webView createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration forNavigationAction:(WKNavigationAction *)navigationAction windowFeatures:(WKWindowFeatures *)windowFeatures {
    if (navigationAction.targetFrame == nil && navigationAction.request.URL != nil) {
        [webView loadRequest:navigationAction.request];
    }
    return nil;
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)goBackTapped {
    if ([_webView canGoBack]) [_webView goBack];
}

- (void)goForwardTapped {
    if ([_webView canGoForward]) [_webView goForward];
}

- (void)reloadTapped {
    [_webView reload];
}

- (void)openInSafariTapped {
    NSURL *u = _webView.URL ?: [NSURL URLWithString:self.webHost[@"url"] ?: @""];
    if (u != nil) {
        [[UIApplication sharedApplication] openURL:u options:@{} completionHandler:nil];
    }
}

- (void)manageCredentialsTapped {
    NSString *hostId = self.webHost[@"id"];
    NSDictionary *creds = [Utils credentialsForWebHostId:hostId];
    BOOL hasCreds = ([creds[@"username"] length] > 0 && [creds[@"password"] length] > 0);

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"飞牛 NAS 账号管理"
                                                                   message:(hasCreds ? [NSString stringWithFormat:@"已加密记住账号：%@", creds[@"username"]] : @"尚未保存账号密码，首次在网页登录时将自动记住")
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    if (hasCreds) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"立即填充已记住的账号密码" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
            self->_autoFilledCurrentLoad = NO;
            [self attemptAutofillSavedCredentialsWithRemainingRetries:1];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:(hasCreds ? @"修改保存的账号密码" : @"手动输入并记住账号密码") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        UIAlertController *edit = [UIAlertController alertControllerWithTitle:@"设置记住的账号密码" message:@"凭据将加密保存在本机 iOS 钥匙串中" preferredStyle:UIAlertControllerStyleAlert];
        [edit addTextFieldWithConfigurationHandler:^(UITextField *tf) {
            tf.placeholder = @"飞牛 NAS 账号";
            tf.text = creds[@"username"] ?: @"";
            tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
            tf.autocorrectionType = UITextAutocorrectionTypeNo;
        }];
        [edit addTextFieldWithConfigurationHandler:^(UITextField *tf) {
            tf.placeholder = @"飞牛 NAS 密码";
            tf.text = creds[@"password"] ?: @"";
            tf.secureTextEntry = YES;
        }];
        [edit addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [edit addAction:[UIAlertAction actionWithTitle:@"保存并填充" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
            NSString *u = [edit.textFields[0].text trim];
            NSString *p = edit.textFields[1].text ?: @"";
            if (u.length > 0 && p.length > 0) {
                [Utils saveCredentialsForWebHostId:hostId username:u password:p];
                self->_autoFilledCurrentLoad = NO;
                [self attemptAutofillSavedCredentialsWithRemainingRetries:1];
            }
        }]];
        [self presentViewController:edit animated:YES completion:nil];
    }]];
    if (hasCreds) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"清除已记住的账号密码" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
            [Utils deleteCredentialsForWebHostId:hostId];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = [_topBar viewWithTag:105] ?: _topBar;
    sheet.popoverPresentationController.sourceRect = sheet.popoverPresentationController.sourceView.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

@end
#endif

@implementation MainFrameViewController {
    NSOperationQueue* _opQueue;
    TemporaryHost* _selectedHost;
    BOOL _showHiddenApps;
    NSString* _uniqueId;
    NSData* _clientCert;
    DiscoveryManager* _discMan;
    AppAssetManager* _appManager;
    StreamConfiguration* _streamConfig;
    UIAlertController* _pairAlert;
    LoadingFrameViewController* _loadingFrame;
    UIScrollView* hostScrollView;
    FrontViewPosition currentPosition;
    NSArray* _sortedAppList;
    NSCache* _boxArtCache;
    bool _background;
    BOOL _largeAppTiles;
    BOOL _directStreamPending;
    CAGradientLayer* _studioAmbientLayer;
#if !TARGET_OS_TV
    UIRefreshControl* _hostRefreshControl;
#endif
#if TARGET_OS_TV
    UITapGestureRecognizer* _menuRecognizer;
#endif
}
static NSMutableSet* hostList;

- (void)startPairing:(NSString *)PIN {
    // Needs to be synchronous to ensure the alert is shown before any potential
    // failure callback could be invoked.
    dispatch_sync(dispatch_get_main_queue(), ^{
        self->_pairAlert = [UIAlertController alertControllerWithTitle:@"正在配对"
                                                               message:[NSString stringWithFormat:@"请在主机上输入以下 PIN 码：%@\n\n如果主机运行的是 Sunshine，请打开 Sunshine 网页后台输入此 PIN 码。", PIN]
                                                        preferredStyle:UIAlertControllerStyleAlert];
        [self->_pairAlert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleDestructive handler:^(UIAlertAction* action) {
            self->_pairAlert = nil;
            [self->_discMan startDiscovery];
            [self hideLoadingFrame: ^{
                [self showHostSelectionView];
            }];
        }]];
        [[self activeViewController] presentViewController:self->_pairAlert animated:YES completion:nil];
    });
}

- (void)displayPairingFailureDialog:(NSString *)message {
    UIAlertController* failedDialog = [UIAlertController alertControllerWithTitle:@"配对失败"
                                                                          message:message
                                                                   preferredStyle:UIAlertControllerStyleAlert];
    [Utils addHelpOptionToDialog:failedDialog];
    [failedDialog addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
    
    [_discMan startDiscovery];
    
    [self hideLoadingFrame: ^{
        [self showHostSelectionView];
        [[self activeViewController] presentViewController:failedDialog animated:YES completion:nil];
    }];
}

- (void)pairFailed:(NSString *)message {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_pairAlert != nil) {
            [self->_pairAlert dismissViewControllerAnimated:YES completion:^{
                [self displayPairingFailureDialog:message];
            }];
            self->_pairAlert = nil;
        }
    });
}

- (void)pairSuccessful:(NSData*)serverCert {
    dispatch_async(dispatch_get_main_queue(), ^{
        // Store the cert from pairing with the host
        self->_selectedHost.serverCert = serverCert;
        
        [self->_pairAlert dismissViewControllerAnimated:YES completion:nil];
        self->_pairAlert = nil;
        
        [self->_discMan startDiscovery];
        [self alreadyPaired];
    });
}

- (void)disableUpButton {
#if !TARGET_OS_TV
    [self->_upButton setTitle:@"+ 添加"];
    [self->_upButton setTarget:self];
    [self->_upButton setAction:@selector(addHostClicked)];
    self->_upButton.hidden = NO;
#endif
}

- (void)enableUpButton {
#if !TARGET_OS_TV
    [self->_upButton setTitle:@"主机列表"];
    [self->_upButton setTarget:self];
    [self->_upButton setAction:@selector(showHostSelectionView)];
    self->_upButton.hidden = NO;
#endif
}

- (void)configureNavigationBarAppearance {
    UINavigationBar *navigationBar = self.navigationController.navigationBar;
    navigationBar.translucent = YES;

#if !TARGET_OS_TV
    BOOL light = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleLight);
    navigationBar.overrideUserInterfaceStyle = UIUserInterfaceStyleUnspecified;
    navigationBar.tintColor = [Utils nnPrimaryTextColor];

    UINavigationBarAppearance *appearance = [[UINavigationBarAppearance alloc] init];
    [appearance configureWithDefaultBackground];
    appearance.backgroundEffect = [UIBlurEffect effectWithStyle:(light ? UIBlurEffectStyleSystemChromeMaterialLight : UIBlurEffectStyleSystemChromeMaterialDark)];
    appearance.backgroundColor = light
        ? [UIColor colorWithRed:0.96 green:0.97 blue:0.98 alpha:0.80]
        : [UIColor colorWithRed:0.078 green:0.082 blue:0.094 alpha:0.78];
    appearance.shadowColor = light
        ? [UIColor colorWithWhite:0.0 alpha:0.08]
        : [UIColor colorWithWhite:1.0 alpha:0.09];
    appearance.titleTextAttributes = @{
        NSForegroundColorAttributeName: [Utils nnPrimaryTextColor],
        NSFontAttributeName: [UIFont systemFontOfSize:17.0f weight:UIFontWeightSemibold]
    };

    navigationBar.standardAppearance = appearance;
    navigationBar.compactAppearance = appearance;
    navigationBar.scrollEdgeAppearance = appearance;
    navigationBar.compactScrollEdgeAppearance = appearance;

    self.navigationController.view.backgroundColor = [Utils nnCanvasBackgroundColor];
    self.view.backgroundColor = [Utils nnCanvasBackgroundColor];
    if (_studioAmbientLayer != nil) {
        if (light) {
            _studioAmbientLayer.colors = @[
                (id)[UIColor colorWithRed:0.985 green:0.990 blue:0.998 alpha:1.0].CGColor,
                (id)[UIColor colorWithRed:0.945 green:0.955 blue:0.968 alpha:1.0].CGColor,
                (id)[UIColor colorWithRed:0.915 green:0.928 blue:0.945 alpha:1.0].CGColor
            ];
        } else {
            _studioAmbientLayer.colors = @[
                (id)[UIColor colorWithRed:0.09 green:0.12 blue:0.16 alpha:1.0].CGColor,
                (id)[UIColor colorWithRed:0.078 green:0.082 blue:0.094 alpha:1.0].CGColor,
                (id)[UIColor colorWithRed:0.06 green:0.065 blue:0.075 alpha:1.0].CGColor
            ];
        }
    }
#else
    navigationBar.tintColor = [UIColor whiteColor];
    navigationBar.barTintColor = [UIColor colorWithRed:0.078 green:0.082 blue:0.094 alpha:1.0];
    navigationBar.titleTextAttributes = @{ NSForegroundColorAttributeName: [UIColor whiteColor] };
#endif
}

- (CGRect)hostScrollViewFrame {
    // With a translucent navigation bar, the collection view extends full-screen
    // and its top adjustedContentInset places content y=0 right below the bar.
    UIEdgeInsets safeAreaInsets = self.view.safeAreaInsets;
    CGFloat height = MAX(0, self.view.bounds.size.height - safeAreaInsets.top - safeAreaInsets.bottom);
    return CGRectMake(0, 0, self.view.bounds.size.width, height);
}

- (void)updateTitle {
    if (_selectedHost != nil) {
        self.title = _selectedHost.name;
    }
    else if ([hostList count] == 0 && [Utils savedWebHosts].count == 0) {
        self.title = @"NN远程 · 搜索局域网主机...";
    }
    else {
        self.title = @"NN远程";
    }
}

- (TemporaryApp *)preferredDirectStreamAppForHost:(TemporaryHost *)host {
    NSArray *apps = [[host.appList allObjects] sortedArrayUsingSelector:@selector(compareName:)];
#if !TARGET_OS_TV
    NSInteger displayIdx = [Utils selectedDisplayIndex];
    NSString *targetName = (displayIdx == 1) ? @"Desktop 2" : @"Desktop";
    for (TemporaryApp *app in apps) {
        if ([app.name caseInsensitiveCompare:targetName] == NSOrderedSame) {
            return app;
        }
    }
#endif
    TemporaryApp *runningApp = [self findRunningApp:host];
    if (runningApp != nil) {
        return runningApp;
    }
    for (TemporaryApp *app in apps) {
        if ([app.name caseInsensitiveCompare:@"Desktop"] == NSOrderedSame) {
            return app;
        }
    }
    return apps.firstObject;
}

- (void)launchDirectStreamForHost:(TemporaryHost *)host {
    TemporaryApp *targetApp = [self preferredDirectStreamAppForHost:host];
    if (targetApp == nil) {
        [self updateAppsForHost:host];
        [self hideLoadingFrame:nil];
        return;
    }
    _directStreamPending = NO;
#if !TARGET_OS_TV
    if (currentPosition != FrontViewPositionLeft) {
        [[self revealViewController] revealToggleAnimated:NO];
    }
#endif
    [self prepareToStreamApp:targetApp];
    [self hideLoadingFrame:^{
        [self performSegueWithIdentifier:@"createStreamFrame" sender:nil];
    }];
}

- (void)alreadyPaired {
    BOOL usingCachedAppList = false;
    
    // Capture the host here because it can change once we
    // leave the main thread
    TemporaryHost* host = _selectedHost;
    if (host == nil) {
        [self hideLoadingFrame: nil];
        return;
    }
    
    if ([host.appList count] > 0) {
        usingCachedAppList = true;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (host != self->_selectedHost) {
                [self hideLoadingFrame: nil];
                return;
            }
            if (self->_directStreamPending) {
                [self launchDirectStreamForHost:host];
                return;
            }
            
            [self updateAppsForHost:host];
            [self hideLoadingFrame: nil];
        });
        if (_directStreamPending) {
            return;
        }
    }
    Log(LOG_I, @"Using cached app list: %d", usingCachedAppList);
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        // Exempt this host from discovery while handling the applist query
        [self->_discMan pauseDiscoveryForHost:host];
        
        AppListResponse* appListResp = [ConnectionHelper getAppListForHost:host];
        
        [self->_discMan resumeDiscoveryForHost:host];

        if (![appListResp isStatusOk] || [appListResp getAppList] == nil) {
            Log(LOG_W, @"Failed to get applist: %@", appListResp.statusMessage);
            dispatch_async(dispatch_get_main_queue(), ^{
                self->_directStreamPending = NO;
                if (host != self->_selectedHost) {
                    [self hideLoadingFrame: nil];
                    return;
                }
                
                UIAlertController* applistAlert = [UIAlertController alertControllerWithTitle:@"连接中断"
                                                                                      message:appListResp.statusMessage
                                                                               preferredStyle:UIAlertControllerStyleAlert];
                [Utils addHelpOptionToDialog:applistAlert];
                [applistAlert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
                [self hideLoadingFrame: ^{
                    [self showHostSelectionView];
                    [[self activeViewController] presentViewController:applistAlert animated:YES completion:nil];
                }];
                host.state = StateOffline;
            });
        } else {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self updateApplist:[appListResp getAppList] forHost:host];

                if (host != self->_selectedHost) {
                    [self hideLoadingFrame: nil];
                    return;
                }

                if (self->_directStreamPending) {
                    [self launchDirectStreamForHost:host];
                    return;
                }
                
                [self updateAppsForHost:host];
                [self->_appManager stopRetrieving];
                [self->_appManager retrieveAssetsFromHost:host];
                [self hideLoadingFrame: nil];
            });
        }
    });
}

- (void) updateAppEntry:(TemporaryApp*)app forHost:(TemporaryHost*)host {
    DataManager* database = [[DataManager alloc] init];
    NSMutableSet* newHostAppList = [NSMutableSet setWithSet:host.appList];

    for (TemporaryApp* savedApp in newHostAppList) {
        if ([app.id isEqualToString:savedApp.id]) {
            savedApp.name = app.name;
            savedApp.hdrSupported = app.hdrSupported;
            savedApp.hidden = app.hidden;
            
            host.appList = newHostAppList;

            [database updateAppsForExistingHost:host];
            return;
        }
    }
}
    
- (void) updateApplist:(NSSet*) newList forHost:(TemporaryHost*)host {
    DataManager* database = [[DataManager alloc] init];
    NSMutableSet* newHostAppList = [NSMutableSet setWithSet:host.appList];
    
    for (TemporaryApp* app in newList) {
        BOOL appAlreadyInList = NO;
        for (TemporaryApp* savedApp in newHostAppList) {
            if ([app.id isEqualToString:savedApp.id]) {
                savedApp.name = app.name;
                savedApp.hdrSupported = app.hdrSupported;
                // Don't propagate hidden, because we want the local data to prevail
                appAlreadyInList = YES;
                break;
            }
        }
        if (!appAlreadyInList) {
            app.host = host;
            [newHostAppList addObject:app];
        }
    }
    
    BOOL appWasRemoved;
    do {
        appWasRemoved = NO;
        
        for (TemporaryApp* app in newHostAppList) {
            appWasRemoved = YES;
            for (TemporaryApp* mergedApp in newList) {
                if ([mergedApp.id isEqualToString:app.id]) {
                    appWasRemoved = NO;
                    break;
                }
            }
            if (appWasRemoved) {
                // Removing the app mutates the list we're iterating (which isn't legal).
                // We need to jump out of this loop and restart enumeration.
                
                [newHostAppList removeObject:app];
                
                // It's important to remove the app record from the database
                // since we'll have a constraint violation now that appList
                // doesn't have this app in it.
                [database removeApp:app];
                
                break;
            }
        }
        
        // Keep looping until the list is no longer being mutated
    } while (appWasRemoved);
    
    host.appList = newHostAppList;

    [database updateAppsForExistingHost:host];
    
    // This host may be eligible for a shortcut now that the app list
    // has been populated
    [self updateHostShortcuts];
}

- (void)showHostSelectionView {
#if TARGET_OS_TV
    // Remove the menu button intercept to allow the app to exit
    // when at the host selection view.
    [self.navigationController.view removeGestureRecognizer:_menuRecognizer];
#endif
    
    [_appManager stopRetrieving];
    _showHiddenApps = NO;
    _selectedHost = nil;
    _sortedAppList = nil;
    
    [self updateTitle];
    [self disableUpButton];
    
    [self.collectionView reloadData];
    [self.collectionView setContentOffset:CGPointMake(0, -self.collectionView.adjustedContentInset.top) animated:NO];
    [self.view addSubview:hostScrollView];
}

- (void) receivedAssetForApp:(TemporaryApp*)app {
    // Update the box art cache now so we don't have to do it
    // on the main thread
    [self updateBoxArtCacheForApp:app];
    
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.collectionView reloadData];
    });
}

- (void)displayDnsFailedDialog {
    UIAlertController* alert = [UIAlertController alertControllerWithTitle:@"网络错误"
                                                                   message:@"无法解析主机地址。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [Utils addHelpOptionToDialog:alert];
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
    [[self activeViewController] presentViewController:alert animated:YES completion:nil];
}

- (void) hostClicked:(TemporaryHost *)host view:(UIView *)view {
    // Treat clicks on offline hosts to be long clicks
    // This shows the context menu with wake, delete, etc. rather
    // than just hanging for a while and failing as we would in this
    // code path.
    if (host.state != StateOnline && view != nil) {
        [self hostLongClicked:host view:view];
        return;
    }
    
    Log(LOG_D, @"Clicked host: %@", host.name);
    _selectedHost = host;
    _directStreamPending = (view != nil);
    [self updateTitle];
    [self enableUpButton];
    [self disableNavigation];
    
#if TARGET_OS_TV
    // Intercept the menu key to go back to the host page
    [self.navigationController.view addGestureRecognizer:_menuRecognizer];
#endif
    
    // If we are online, paired, and have a cached app list, skip straight
    // to the app grid without a loading frame. This is the fast path that users
    // should hit most. Check for a valid view because we don't want to hit the fast
    // path after coming back from streaming, since we need to fetch serverinfo too
    // so that our active game data is correct.
    if (host.state == StateOnline && host.pairState == PairStatePaired && host.appList.count > 0 && view != nil) {
        [self alreadyPaired];
        return;
    }
    
    [self showLoadingFrame: ^{
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            // Wait for the PC's status to be known
            while (host.state == StateUnknown) {
                sleep(1);
            }
            
            // Don't bother polling if the server is already offline
            if (host.state == StateOffline) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self hideLoadingFrame:^{
                        [self showHostSelectionView];
                    }];
                });
                return;
            }
            
            HttpManager* hMan = [[HttpManager alloc] initWithHost:host];
            ServerInfoResponse* serverInfoResp = [[ServerInfoResponse alloc] init];
            
            // Exempt this host from discovery while handling the serverinfo request
            [self->_discMan pauseDiscoveryForHost:host];
            [hMan executeRequestSynchronously:[HttpRequest requestForResponse:serverInfoResp withUrlRequest:[hMan newServerInfoRequest:false]
                                                                fallbackError:401 fallbackRequest:[hMan newHttpServerInfoRequest]]];
            [self->_discMan resumeDiscoveryForHost:host];
            
            if (![serverInfoResp isStatusOk]) {
                Log(LOG_W, @"Failed to get server info: %@", serverInfoResp.statusMessage);
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (host != self->_selectedHost) {
                        [self hideLoadingFrame:nil];
                        return;
                    }
                    
                    UIAlertController* applistAlert = [UIAlertController alertControllerWithTitle:@"连接失败"
                                                                            message:serverInfoResp.statusMessage
                                                                                   preferredStyle:UIAlertControllerStyleAlert];
                    [Utils addHelpOptionToDialog:applistAlert];
                    [applistAlert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
                    
                    // Only display an alert if this was the result of a real
                    // user action, not just passively entering the foreground again
                    [self hideLoadingFrame: ^{
                        [self showHostSelectionView];
                        if (view != nil) {
                            [[self activeViewController] presentViewController:applistAlert animated:YES completion:nil];
                        }
                    }];
                    
                    host.state = StateOffline;
                });
            } else {
                // Update the host object with this data
                [serverInfoResp populateHost:host];
                [hMan setUseTrueUid:!host.isNvidiaServerSoftware];
                if (host.pairState == PairStatePaired) {
                    Log(LOG_I, @"Already Paired");
                    [self alreadyPaired];
                }
                // Only pair when this was the result of explicit user action
                else if (view != nil) {
                    Log(LOG_I, @"Trying to pair");
                    // Polling the server while pairing causes the server to screw up
                    [self->_discMan stopDiscoveryBlocking];
                    PairManager* pMan = [[PairManager alloc] initWithManager:hMan clientCert:self->_clientCert callback:self];
                    [self->_opQueue addOperation:pMan];
                }
                else {
                    // Not user action, so just return to host screen
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [self hideLoadingFrame:^{
                            [self showHostSelectionView];
                        }];
                    });
                }
            }
        });
    }];
}

- (UIViewController*) activeViewController {
    UIWindow *window = self.view.window;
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
    UIViewController *topController = window.rootViewController;

    while (topController.presentedViewController) {
        topController = topController.presentedViewController;
    }

    return topController;
}

- (void)hostLongClicked:(TemporaryHost *)host view:(UIView *)view {
    Log(LOG_D, @"Long clicked host: %@", host.name);
    NSString* message;
    
    switch (host.state) {
        case StateOffline:
            message = @"离线";
            break;
            
        case StateOnline:
            if (host.pairState == PairStatePaired) {
                message = @"在线 - 已配对";
            }
            else {
                message = @"在线 - 未配对";
            }
            break;
        
        case StateUnknown:
            message = @"连接中";
            break;
            
        default:
            break;
    }
    
    UIAlertController* longClickAlert = [UIAlertController alertControllerWithTitle:host.name message:message preferredStyle:UIAlertControllerStyleActionSheet];
    if (host.state != StateOnline) {
        [longClickAlert addAction:[UIAlertAction actionWithTitle:@"唤醒电脑 (WOL)" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action){
            UIAlertController* wolAlert = [UIAlertController alertControllerWithTitle:@"网络唤醒" message:@"" preferredStyle:UIAlertControllerStyleAlert];
            [wolAlert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
            if (host.mac == nil || [host.mac isEqualToString:@"00:00:00:00:00:00"]) {
                wolAlert.message = @"未知主机 MAC 地址，无法发送唤醒包";
            } else {
                dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                    [WakeOnLanManager wakeHost:host];
                });
                wolAlert.message = @"已发送唤醒请求，请稍等片刻。如果未能唤醒，请检查电脑的网络唤醒设置。";
            }
            [[self activeViewController] presentViewController:wolAlert animated:YES completion:nil];
        }]];
    }
    else if (host.pairState == PairStatePaired) {
        [longClickAlert addAction:[UIAlertAction actionWithTitle:@"查看全部应用" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action){
            self->_showHiddenApps = YES;
            [self hostClicked:host view:view];
        }]];
        
#if !TARGET_OS_TV
        if (host.isNvidiaServerSoftware) {
            [longClickAlert addAction:[UIAlertAction actionWithTitle:@"NVIDIA GameStream 停服说明" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action){
                [Utils launchUrl:@"https://github.com/moonlight-stream/moonlight-docs/wiki/NVIDIA-GameStream-End-Of-Service-Announcement-FAQ"];
            }]];
        }
#endif
    }
    [longClickAlert addAction:[UIAlertAction actionWithTitle:@"测试网络" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action) {
        [self showLoadingFrame:^{
            dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                // Perform the network test on a GCD worker thread. It may take a while.
                unsigned int portTestResult = LiTestClientConnectivity(CONN_TEST_SERVER, 443, ML_PORT_FLAG_ALL);
                dispatch_sync(dispatch_get_main_queue(), ^{
                    [self hideLoadingFrame:^{
                        NSString* message;
                        
                        if (portTestResult == 0) {
                            message = @"当前网络未拦截 NN远程。如果仍无法连接，请检查电脑防火墙设置。";
                        }
                        else if (portTestResult == ML_TEST_RESULT_INCONCLUSIVE) {
                            message = @"无法连接测试服务器，请检查网络后重试。";
                        }
                        else {
                            char blockedPorts[512];
                            LiStringifyPortFlags(portTestResult, "\n", blockedPorts, sizeof(blockedPorts));
                            message = [NSString stringWithFormat:@"当前网络可能拦截了以下端口：\n%s", blockedPorts];
                        }
                        
                        UIAlertController* netTestAlert = [UIAlertController alertControllerWithTitle:@"网络测试完成" message:message preferredStyle:UIAlertControllerStyleAlert];
                        [netTestAlert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
                        [[self activeViewController] presentViewController:netTestAlert animated:YES completion:nil];
                    }];
                });
            });
        }];
    }]];
#if !TARGET_OS_TV
    if (host.state != StateOnline) {
        [longClickAlert addAction:[UIAlertAction actionWithTitle:@"NVIDIA GameStream 停服说明" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action){
            [Utils launchUrl:@"https://github.com/moonlight-stream/moonlight-docs/wiki/NVIDIA-GameStream-End-Of-Service-Announcement-FAQ"];
        }]];
        [longClickAlert addAction:[UIAlertAction actionWithTitle:@"连接帮助" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action){
            [Utils launchUrl:@"https://github.com/moonlight-stream/moonlight-docs/wiki/Troubleshooting"];
        }]];
    }
#endif
    [longClickAlert addAction:[UIAlertAction actionWithTitle:@"移除主机" style:UIAlertActionStyleDestructive handler:^(UIAlertAction* action) {
        [self->_discMan removeHostFromDiscovery:host];
        DataManager* dataMan = [[DataManager alloc] init];
        [dataMan removeHost:host];
        @synchronized(hostList) {
            [hostList removeObject:host];
            [self updateAllHosts:[hostList allObjects]];
        }
        
    }]];
    [longClickAlert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    
    // these two lines are required for iPad support of UIAlertSheet
    longClickAlert.popoverPresentationController.sourceView = view;
    
    longClickAlert.popoverPresentationController.sourceRect = CGRectMake(view.bounds.size.width / 2.0, view.bounds.size.height / 2.0, 1.0, 1.0); // center of the view
    [[self activeViewController] presentViewController:longClickAlert animated:YES completion:nil];
}

- (void) addHostClicked {
    Log(LOG_D, @"Clicked add host");
#if !TARGET_OS_TV
    UIAlertController *choice = [UIAlertController alertControllerWithTitle:@"添加主机"
                                                                    message:@"选择要添加的设备类型"
                                                             preferredStyle:UIAlertControllerStyleAlert];
    [choice addAction:[UIAlertAction actionWithTitle:@"电脑主机（Sunshine / Moonlight）" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [self promptAddSunshineHost];
    }]];
    [choice addAction:[UIAlertAction actionWithTitle:@"飞牛 NAS（Web 端 · 记住账号密码）" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [self promptEditWebHost:nil];
    }]];
    [choice addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [[self activeViewController] presentViewController:choice animated:YES completion:nil];
#else
    [self promptAddSunshineHost];
#endif
}

#if !TARGET_OS_TV
- (NSString *)normalizedWebUrlString:(NSString *)raw {
    NSString *s = [raw trim];
    if (s.length == 0) return @"";
    if (![s.lowercaseString hasPrefix:@"http://"] && ![s.lowercaseString hasPrefix:@"https://"]) {
        if ([s hasPrefix:@"10."] || [s hasPrefix:@"192.168."] || [s hasPrefix:@"172."] || [s hasPrefix:@"100."] || [s containsString:@":5666"]) {
            s = [@"http://" stringByAppendingString:s];
        } else {
            s = [@"https://" stringByAppendingString:s];
        }
    }
    return s;
}

- (void)promptEditWebHost:(NSDictionary *)existing {
    BOOL isNew = (existing == nil);
    NSString *hostId = existing[@"id"] ?: [[NSUUID UUID] UUIDString];
    NSDictionary *creds = isNew ? nil : [Utils credentialsForWebHostId:hostId];

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:(isNew ? @"添加飞牛 NAS（Web 端）" : @"编辑飞牛 NAS")
                                                                   message:@"输入访问地址；账号密码可选（加密存入钥匙串，首次在网页登录也会自动记住）"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"显示名称（例如：飞牛 NAS）";
        tf.text = isNew ? @"飞牛 NAS" : (existing[@"name"] ?: @"飞牛 NAS");
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"网址（如 https://nas.linnn123.site）";
        tf.text = isNew ? @"https://nas.linnn123.site" : (existing[@"url"] ?: @"");
        tf.keyboardType = UIKeyboardTypeURL;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"飞牛账号（可选，也可登录后自动记住）";
        tf.text = creds[@"username"] ?: @"";
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"飞牛密码（可选）";
        tf.text = creds[@"password"] ?: @"";
        tf.secureTextEntry = YES;
    }];

    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        NSString *name = [alert.textFields[0].text trim];
        if (name.length == 0) name = @"飞牛 NAS";
        NSString *url = [self normalizedWebUrlString:alert.textFields[1].text];
        if (url.length == 0) return;

        NSDictionary *dict = @{
            @"id": hostId,
            @"name": name,
            @"url": url,
            @"type": @"feiniu",
            @"rememberCredentials": @YES
        };
        [Utils saveWebHost:dict];

        NSString *user = [alert.textFields[2].text trim];
        NSString *pass = alert.textFields[3].text ?: @"";
        if (user.length > 0 && pass.length > 0) {
            [Utils saveCredentialsForWebHostId:hostId username:user password:pass];
        }
        [self updateHosts];
    }]];
    [[self activeViewController] presentViewController:alert animated:YES completion:nil];
}

- (void)webHostClicked:(NSDictionary *)webHost view:(UIView *)view {
    if (currentPosition != FrontViewPositionLeft) {
        [[self revealViewController] revealToggleAnimated:NO];
    }
    NNWebHostViewController *webVC = [[NNWebHostViewController alloc] init];
    webVC.webHost = webHost;
    webVC.modalPresentationStyle = UIModalPresentationFullScreen;
    [[self activeViewController] presentViewController:webVC animated:YES completion:nil];
}

- (void)webHostLongClicked:(NSDictionary *)webHost view:(UIView *)view {
    NSString *name = webHost[@"name"] ?: @"飞牛 NAS";
    NSString *url = webHost[@"url"] ?: @"";
    NSString *hostId = webHost[@"id"];

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:name message:url preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"打开飞牛 Web" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [self webHostClicked:webHost view:view];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"编辑地址与账号密码" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [self promptEditWebHost:webHost];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"清除已记住的账号密码" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [Utils deleteCredentialsForWebHostId:hostId];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"移除主机" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        [Utils removeWebHostWithId:hostId];
        [self updateHosts];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(view.bounds.size.width / 2.0, view.bounds.size.height / 2.0, 1.0, 1.0);
    [[self activeViewController] presentViewController:sheet animated:YES completion:nil];
}
#endif

- (void) promptAddSunshineHost {
    UIAlertController* alertController = [UIAlertController alertControllerWithTitle:@"手动添加电脑主机" message:@"如果未能自动发现电脑，\n请输入主机的 IP 地址" preferredStyle:UIAlertControllerStyleAlert];
    [alertController addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alertController addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action){
        NSString* hostAddress = [((UITextField*)[[alertController textFields] objectAtIndex:0]).text trim];
#if !TARGET_OS_TV
        NSString *lower = hostAddress.lowercaseString;
        if ([lower hasPrefix:@"http://"] || [lower hasPrefix:@"https://"] || [lower containsString:@":5666"] || [lower hasPrefix:@"nas."]) {
            NSDictionary *prefill = @{
                @"id": [[NSUUID UUID] UUIDString],
                @"name": @"飞牛 NAS",
                @"url": [self normalizedWebUrlString:hostAddress]
            };
            [self promptEditWebHost:prefill];
            return;
        }
#endif
        [self showLoadingFrame:^{
            dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
                [self->_discMan discoverHost:hostAddress withCallback:^(TemporaryHost* host, NSString* error){
                    if (host != nil) {
                        dispatch_async(dispatch_get_main_queue(), ^{
                            [self hideLoadingFrame:^{
                                @synchronized(hostList) {
                                    [hostList addObject:host];
                                }
                                [self updateHosts];
                            }];
                        });
                    } else {
                        unsigned int portTestResults = LiTestClientConnectivity(CONN_TEST_SERVER, 443,
                                                                                ML_PORT_FLAG_TCP_47984 | ML_PORT_FLAG_TCP_47989);
                        if (portTestResults != ML_TEST_RESULT_INCONCLUSIVE && portTestResults != 0) {
                            error = [error stringByAppendingString:@"\n\n当前网络拦截了 NN远程，在此网络下可能无法串流。"];
                        }
                        
                        UIAlertController* hostNotFoundAlert = [UIAlertController alertControllerWithTitle:@"手动添加主机" message:error preferredStyle:UIAlertControllerStyleAlert];
                        [Utils addHelpOptionToDialog:hostNotFoundAlert];
                        [hostNotFoundAlert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
                        dispatch_async(dispatch_get_main_queue(), ^{
                            [self hideLoadingFrame:^{
                                [[self activeViewController] presentViewController:hostNotFoundAlert animated:YES completion:nil];
                            }];
                        });
                    }
                }];
            });
        }];
    }]];
    [alertController addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.placeholder = @"如 10.0.0.202 或 100.x.x.x";
        textField.autocorrectionType = UITextAutocorrectionTypeNo;
        textField.spellCheckingType = UITextSpellCheckingTypeNo;
        textField.autocapitalizationType = UITextAutocapitalizationTypeNone;
        textField.smartDashesType = UITextSmartDashesTypeNo;
        textField.smartQuotesType = UITextSmartQuotesTypeNo;
        textField.smartInsertDeleteType = UITextSmartInsertDeleteTypeNo;
        textField.inlinePredictionType = UITextInlinePredictionTypeNo;
    }];
    [[self activeViewController] presentViewController:alertController animated:YES completion:nil];
}

- (void) prepareToStreamApp:(TemporaryApp *)app {
    _streamConfig = [[StreamConfiguration alloc] init];
    _streamConfig.host = app.host.activeAddress;
    _streamConfig.httpsPort = app.host.httpsPort;
    _streamConfig.appID = app.id;
    _streamConfig.appName = app.name;
    _streamConfig.serverCert = app.host.serverCert;
    
    DataManager* dataMan = [[DataManager alloc] init];
    TemporarySettings* streamSettings = [dataMan getSettings];
    
    _streamConfig.frameRate = [streamSettings.framerate intValue];
    // Don't stream more FPS than the display can show. The main screen isn't
    // necessarily the one we're on (like with the inner display of iPhone Duo).
    UIScreen* screen = self.view.window.windowScene.screen ?: [UIScreen mainScreen];
    if (_streamConfig.frameRate > screen.maximumFramesPerSecond) {
        _streamConfig.frameRate = (int)screen.maximumFramesPerSecond;
        Log(LOG_W, @"Clamping FPS to maximum refresh rate: %d", _streamConfig.frameRate);
    }
    
    if (streamSettings.resolutionMode == RESOLUTION_MODE_FULL ||
        streamSettings.resolutionMode == RESOLUTION_MODE_SAFE_AREA) {
        // Match the display we're about to stream on
        CGSize displayResolution = [Utils getDisplayResolutionForWindow:self.view.window
                                                               safeArea:streamSettings.resolutionMode == RESOLUTION_MODE_SAFE_AREA];
        _streamConfig.width = displayResolution.width;
        _streamConfig.height = displayResolution.height;
        Log(LOG_I, @"Matching display resolution: %dx%d", _streamConfig.width, _streamConfig.height);
    }
    else {
        _streamConfig.height = [streamSettings.height intValue];
        _streamConfig.width = [streamSettings.width intValue];
    }
#if TARGET_OS_TV
    // Don't allow streaming 4K on the Apple TV HD
    struct utsname systemInfo;
    uname(&systemInfo);
    if (strcmp(systemInfo.machine, "AppleTV5,3") == 0 && _streamConfig.height >= 2160) {
        Log(LOG_W, @"4K streaming not supported on Apple TV HD");
        _streamConfig.width = 1920;
        _streamConfig.height = 1080;
    }
#endif
    
    _streamConfig.bitRate = [streamSettings.bitrate intValue];
    _streamConfig.optimizeGameSettings = streamSettings.optimizeGames;
    _streamConfig.playAudioOnPC = streamSettings.playAudioOnPC;
    _streamConfig.useFramePacing = streamSettings.useFramePacing;
    _streamConfig.swapABXYButtons = streamSettings.swapABXYButtons;
    
    // multiController must be set before calling getConnectedGamepadMask
    _streamConfig.multiController = streamSettings.multiController;
    _streamConfig.gamepadMask = [ControllerSupport getConnectedGamepadMask:_streamConfig];
    
    // Probe for supported channel configurations
    int physicalOutputChannels = (int)[AVAudioSession sharedInstance].maximumOutputNumberOfChannels;
    Log(LOG_I, @"Audio device supports %d channels", physicalOutputChannels);
    
    int numberOfChannels = MIN([streamSettings.audioConfig intValue], physicalOutputChannels);
    Log(LOG_I, @"Selected number of audio channels %d", numberOfChannels);
    if (numberOfChannels >= 8) {
        _streamConfig.audioConfiguration = AUDIO_CONFIGURATION_71_SURROUND;
    }
    else if (numberOfChannels >= 6) {
        _streamConfig.audioConfiguration = AUDIO_CONFIGURATION_51_SURROUND;
    }
    else {
        _streamConfig.audioConfiguration = AUDIO_CONFIGURATION_STEREO;
    }
    
    _streamConfig.serverCodecModeSupport = app.host.serverCodecModeSupport;
    
    switch (streamSettings.preferredCodec) {
        case CODEC_PREF_AV1:
            if (VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1)) {
                _streamConfig.supportedVideoFormats |= VIDEO_FORMAT_AV1_MAIN8;
            }
            // Fall-through
            
        case CODEC_PREF_AUTO:
        case CODEC_PREF_HEVC:
            if (VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC)) {
                _streamConfig.supportedVideoFormats |= VIDEO_FORMAT_H265;
            }
            // Fall-through
            
        case CODEC_PREF_H264:
            _streamConfig.supportedVideoFormats |= VIDEO_FORMAT_H264;
            break;
    }
    
    // HEVC is supported if the user wants it (or it's required by the chosen resolution) and the SoC supports it
    if ((_streamConfig.width > 4096 || _streamConfig.height > 4096 || streamSettings.enableHdr) && VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC)) {
        _streamConfig.supportedVideoFormats |= VIDEO_FORMAT_H265;
        
        // HEVC Main10 is supported if the user wants it and the display supports it
        if (streamSettings.enableHdr && (AVPlayer.availableHDRModes & AVPlayerHDRModeHDR10) != 0) {
            _streamConfig.supportedVideoFormats |= VIDEO_FORMAT_H265_MAIN10;
        }
    }
    
    // Add the AV1 Main10 format if AV1 and HDR are both enabled and supported
    if ((_streamConfig.supportedVideoFormats & VIDEO_FORMAT_MASK_AV1) && streamSettings.enableHdr &&
        VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1) && (AVPlayer.availableHDRModes & AVPlayerHDRModeHDR10) != 0) {
        _streamConfig.supportedVideoFormats |= VIDEO_FORMAT_AV1_MAIN10;
    }
}

- (void)appLongClicked:(TemporaryApp *)app view:(UIView *)view {
    Log(LOG_D, @"Long clicked app: %@", app.name);
    
    [_appManager stopRetrieving];
    
#if !TARGET_OS_TV
    if (currentPosition != FrontViewPositionLeft) {
        // This must not be animated because we need the position
        // to change (and notify our callback to save settings data)
        // before we call prepareToStreamApp.
        [[self revealViewController] revealToggleAnimated:NO];
    }
#endif

    TemporaryApp* currentApp = [self findRunningApp:app.host];
    
    NSString* message;
    
    if (currentApp == nil || [app.id isEqualToString:currentApp.id]) {
        if (app.hidden) {
            message = @"已隐藏";
        }
        else {
            message = @"";
        }
    }
    else {
        message = [NSString stringWithFormat:@"%@ 正在运行中", currentApp.name];
    }
    
    UIAlertController* alertController = [UIAlertController
                                          alertControllerWithTitle: app.name
                                          message:message
                                          preferredStyle:UIAlertControllerStyleActionSheet];
    
    [alertController addAction:[UIAlertAction
                                actionWithTitle:currentApp == nil ? @"进入远程" : ([app.id isEqualToString:currentApp.id] ? @"进入远程" : @"回到当前远程会话") style:UIAlertActionStyleDefault handler:^(UIAlertAction* action){
        if (currentApp != nil) {
            Log(LOG_I, @"Resuming application: %@", currentApp.name);
            [self prepareToStreamApp:currentApp];
        }
        else {
            Log(LOG_I, @"Launching application: %@", app.name);
            [self prepareToStreamApp:app];
        }

        [self performSegueWithIdentifier:@"createStreamFrame" sender:nil];
    }]];
    
    if (currentApp != nil) {
        [alertController addAction:[UIAlertAction actionWithTitle:
                                    [app.id isEqualToString:currentApp.id] ? @"退出应用" : @"退出当前应用并启动" style:UIAlertActionStyleDestructive handler:^(UIAlertAction* action){
                                        Log(LOG_I, @"Quitting application: %@", currentApp.name);
                                        [self showLoadingFrame: ^{
                                            dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                                                HttpManager* hMan = [[HttpManager alloc] initWithHost:app.host];
                                                HttpResponse* quitResponse = [[HttpResponse alloc] init];
                                                HttpRequest* quitRequest = [HttpRequest requestForResponse: quitResponse withUrlRequest:[hMan newQuitAppRequest]];
                                                
                                                // Exempt this host from discovery while handling the quit operation
                                                [self->_discMan pauseDiscoveryForHost:app.host];
                                                [hMan executeRequestSynchronously:quitRequest];
                                                if (quitResponse.statusCode == 200) {
                                                    ServerInfoResponse* serverInfoResp = [[ServerInfoResponse alloc] init];
                                                    [hMan executeRequestSynchronously:[HttpRequest requestForResponse:serverInfoResp withUrlRequest:[hMan newServerInfoRequest:false]
                                                                                                        fallbackError:401 fallbackRequest:[hMan newHttpServerInfoRequest]]];
                                                    if (![serverInfoResp isStatusOk] || [[serverInfoResp getStringTag:@"state"] hasSuffix:@"_SERVER_BUSY"]) {
                                                        // On newer GFE versions, the quit request succeeds even though the app doesn't
                                                        // really quit if another client tries to kill your app. We'll patch the response
                                                        // to look like the old error in that case, so the UI behaves.
                                                        quitResponse.statusCode = 599;
                                                    }
                                                    else if ([serverInfoResp isStatusOk]) {
                                                        // Update the host object with this info
                                                        [serverInfoResp populateHost:app.host];
                                                    }
                                                }
                                                [self->_discMan resumeDiscoveryForHost:app.host];

                                                // If it fails, display an error and stop the current operation
                                                if (quitResponse.statusCode != 200) {
                                                    UIAlertController* alert = [UIAlertController alertControllerWithTitle:@"退出应用失败"
                                                                                                message:@"无法退出应用。如果该应用是由其他设备启动的，请在对应设备上退出。"
                                                                                         preferredStyle:UIAlertControllerStyleAlert];
                                                    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
                                                    dispatch_async(dispatch_get_main_queue(), ^{
                                                        [self updateAppsForHost:app.host];
                                                        [self hideLoadingFrame: ^{
                                                            [[self activeViewController] presentViewController:alert animated:YES completion:nil];
                                                        }];
                                                    });
                                                }
                                                else {
                                                    app.host.currentGame = @"0";
                                                    dispatch_async(dispatch_get_main_queue(), ^{
                                                        // If it succeeds and we're to start streaming, segue to the stream
                                                        if (![app.id isEqualToString:currentApp.id]) {
                                                            [self prepareToStreamApp:app];
                                                            [self hideLoadingFrame: ^{
                                                                [self performSegueWithIdentifier:@"createStreamFrame" sender:nil];
                                                            }];
                                                        }
                                                        else {
                                                            // Otherwise, just hide the loading icon
                                                            [self hideLoadingFrame:nil];
                                                        }
                                                    });
                                                }
                                            });
                                        }];
                                        
                                    }]];
    }

    if (currentApp == nil || ![app.id isEqualToString:currentApp.id] || app.hidden) {
        [alertController addAction:[UIAlertAction actionWithTitle:app.hidden ? @"显示应用" : @"隐藏应用"
                                                            style:app.hidden ? UIAlertActionStyleDefault : UIAlertActionStyleDestructive
                                                          handler:^(UIAlertAction* action) {
            app.hidden = !app.hidden;
            [self updateAppEntry:app forHost:app.host];
            
            // Don't call updateAppsForHost because that will nuke this
            // app immediately if we're not showing hidden apps.
        }]];
    }
    
    [alertController addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];

    // these two lines are required for iPad support of UIAlertSheet
    alertController.popoverPresentationController.sourceView = view;
    
    alertController.popoverPresentationController.sourceRect = CGRectMake(view.bounds.size.width / 2.0, view.bounds.size.height / 2.0, 1.0, 1.0); // center of the view
    [[self activeViewController] presentViewController:alertController animated:YES completion:nil];
}

- (void) appClicked:(TemporaryApp *)app view:(UIView *)view {
    Log(LOG_D, @"Clicked app: %@", app.name);
    
    [_appManager stopRetrieving];
    
#if !TARGET_OS_TV
    if (currentPosition != FrontViewPositionLeft) {
        // This must not be animated because we need the position
        // to change (and notify our callback to save settings data)
        // before we call prepareToStreamApp.
        [[self revealViewController] revealToggleAnimated:NO];
    }
#endif
    
    if ([self findRunningApp:app.host]) {
        // If there's a running app, display a menu
        [self appLongClicked:app view:view];
    } else {
        [self prepareToStreamApp:app];
        [self performSegueWithIdentifier:@"createStreamFrame" sender:nil];
    }
}

- (TemporaryApp*) findRunningApp:(TemporaryHost*)host {
    for (TemporaryApp* app in host.appList) {
        if ([app.id isEqualToString:host.currentGame]) {
            return app;
        }
    }
    return nil;
}

#if !TARGET_OS_TV
- (void)revealController:(SWRevealViewController *)revealController didMoveToPosition:(FrontViewPosition)position {
    // If we moved back to the center position, we should save the settings
    if (position == FrontViewPositionLeft) {
        [(SettingsViewController*)[revealController rearViewController] saveSettings];
    }
    
    currentPosition = position;
}
#endif

#if TARGET_OS_TV
- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    [self appClicked:_sortedAppList[indexPath.row] view:nil];
}
#endif

- (void)prepareForSegue:(UIStoryboardSegue *)segue sender:(id)sender {
    if ([segue.destinationViewController isKindOfClass:[StreamFrameViewController class]]) {
        StreamFrameViewController* streamFrame = segue.destinationViewController;
        streamFrame.streamConfig = _streamConfig;
        streamFrame.activeHost = _selectedHost;
    }
}

- (void) showLoadingFrame:(void (^)(void))completion {
    [_loadingFrame showLoadingFrame:completion];
}

- (void) hideLoadingFrame:(void (^)(void))completion {
    [self enableNavigation];
    [_loadingFrame dismissLoadingFrame:completion];
}

- (void)updateHostScrollViewInsets {
    if (hostScrollView == nil) {
        return;
    }

    UIEdgeInsets safeInsets = self.view.safeAreaInsets;
    CGFloat horizontalSafe = safeInsets.left + safeInsets.right;
    CGFloat availableWidth = MAX(0, hostScrollView.bounds.size.width - horizontalSafe);
    CGFloat extraHorizontal = MAX(0, (availableWidth - hostScrollView.contentSize.width) / 2.0);
    hostScrollView.contentInset = UIEdgeInsetsMake(0, safeInsets.left + extraHorizontal, 0, safeInsets.right + extraHorizontal);
}

// Adjust the subviews for the safe area on the iPhone X.
- (void)viewSafeAreaInsetsDidChange {
    [super viewSafeAreaInsetsDidChange];
    
    [self updateHostScrollViewInsets];
    [self.view setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];

    // Our view can change size (like when an iPhone Duo is folded or unfolded),
    // so keep the host list sized to it and lay the hosts out again if it changes.
    CGRect hostFrame = [self hostScrollViewFrame];
    if (_studioAmbientLayer != nil) {
        _studioAmbientLayer.frame = self.view.bounds;
    }
    if (hostScrollView != nil && !CGRectEqualToRect(hostScrollView.frame, hostFrame)) {
        hostScrollView.frame = hostFrame;
        [self updateHosts];
    }

#if !TARGET_OS_TV
    // The app tiles are scaled when their cells are configured, so reload them
    // if a display change means we now need a different tile size.
    BOOL largeAppTiles = [self shouldUseLargeAppTiles];
    if (largeAppTiles != _largeAppTiles) {
        _largeAppTiles = largeAppTiles;
        [self.collectionView reloadData];
    }
#endif
}

#if !TARGET_OS_TV
- (BOOL)shouldUseLargeAppTiles {
    // Use iPad-sized tiles on displays that are regular-sized in both dimensions, like
    // the inner display of iPhone Duo, rather than phone-sized tiles.
    return self.traitCollection.horizontalSizeClass == UIUserInterfaceSizeClassRegular &&
        self.traitCollection.verticalSizeClass == UIUserInterfaceSizeClassRegular;
}

- (CGSize)collectionView:(UICollectionView *)collectionView layout:(UICollectionViewLayout *)collectionViewLayout sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    CGSize itemSize = ((UICollectionViewFlowLayout*)collectionViewLayout).itemSize;
    if ([self shouldUseLargeAppTiles] && itemSize.width < 150) {
        // Same size as the iPad storyboard's tiles and our app views
        return CGSizeMake(150, 200);
    }
    return itemSize;
}
#endif

- (void)viewDidLoad
{
    [super viewDidLoad];

    // Theme A Pro Studio: deep slate charcoal canvas (#141518) with subtle cool studio top sheen
    UIColor *studioBg = [UIColor colorWithRed:0.078 green:0.082 blue:0.094 alpha:1.0];
    self.view.backgroundColor = studioBg;
    self.collectionView.backgroundColor = [UIColor clearColor];

    _studioAmbientLayer = [CAGradientLayer layer];
    _studioAmbientLayer.frame = self.view.bounds;
    _studioAmbientLayer.colors = @[
        (id)[UIColor colorWithRed:0.09 green:0.12 blue:0.16 alpha:1.0].CGColor,
        (id)studioBg.CGColor,
        (id)[UIColor colorWithRed:0.06 green:0.065 blue:0.075 alpha:1.0].CGColor
    ];
    _studioAmbientLayer.locations = @[@0.0, @0.42, @1.0];
    _studioAmbientLayer.startPoint = CGPointMake(0.5, 0.0);
    _studioAmbientLayer.endPoint = CGPointMake(0.5, 1.0);
    [self.view.layer insertSublayer:_studioAmbientLayer atIndex:0];

#if !TARGET_OS_TV
    [self registerForTraitChanges:@[[UITraitUserInterfaceStyle class]] withAction:@selector(configureNavigationBarAppearance)];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(configureNavigationBarAppearance) name:NNThemeDidChangeNotification object:nil];
#endif

    [self configureNavigationBarAppearance];
#if TARGET_OS_TV
    UIImageSymbolConfiguration *settingsIconConfig = [UIImageSymbolConfiguration configurationWithPointSize:40 weight:UIImageSymbolWeightMedium];
    _settingsButton.image = [UIImage systemImageNamed:@"gearshape" withConfiguration:settingsIconConfig];
#else
    _settingsButton.image = [UIImage systemImageNamed:@"gearshape"];
#endif
    _settingsButton.title = nil;
    _settingsButton.accessibilityLabel = @"设置";
        
#if !TARGET_OS_TV
    // Set the side bar button action. When it's tapped, it'll show the sidebar.
    [_settingsButton setTarget:self.revealViewController];
    [_settingsButton setAction:@selector(revealToggle:)];
    
    // Set the host name button action. When it's tapped, it'll show the host selection view.
    [_upButton setTarget:self];
    [_upButton setAction:@selector(showHostSelectionView)];
    [self disableUpButton];
    
    // Set the gesture
    [self.view addGestureRecognizer:self.revealViewController.panGestureRecognizer];
    
    // Get callbacks associated with the viewController
    [self.revealViewController setDelegate:self];
    
    // Disable bounce-back on reveal VC otherwise the settings will snap closed
    // if the user drags all the way off the screen opposite the settings pane.
    self.revealViewController.bounceBackOnOverdraw = NO;

    // The navigation bar can sit below a reserved area at the top of the screen even
    // with the status bar hidden (like on iPhone Duo), so fill that area with the
    // navigation bar color instead of leaving a black band above the bar.
    self.navigationController.view.backgroundColor = [UIColor colorWithRed:0.078 green:0.082 blue:0.094 alpha:1.0];
#else
    // The settings button will direct the user into the Settings app on tvOS
    [_settingsButton setTarget:self];
    [_settingsButton setAction:@selector(openTvSettings:)];
    
    // Restore focus on the selected app on view controller pop navigation
    self.restoresFocusAfterTransition = NO;
    self.collectionView.remembersLastFocusedIndexPath = YES;
    
    _menuRecognizer = [[UITapGestureRecognizer alloc] init];
    [_menuRecognizer addTarget:self action: @selector(showHostSelectionView)];
    _menuRecognizer.allowedPressTypes = [[NSArray alloc] initWithObjects:[NSNumber numberWithLong:UIPressTypeMenu], nil];
#endif
    
    _loadingFrame = [self.storyboard instantiateViewControllerWithIdentifier:@"loadingFrame"];
    
    // Set the current position to the center
    currentPosition = FrontViewPositionLeft;
    
    // Set up crypto
    [CryptoManager generateKeyPairUsingSSL];
    _uniqueId = [IdManager getUniqueId];
    _clientCert = [CryptoManager readCertFromFile];

    _appManager = [[AppAssetManager alloc] initWithCallback:self];
    _opQueue = [[NSOperationQueue alloc] init];
    
    // Only initialize the host picker list once
    if (hostList == nil) {
        hostList = [[NSMutableSet alloc] init];
    }
    
    _boxArtCache = [[NSCache alloc] init];
        
    hostScrollView = [[ComputerScrollView alloc] init];
    hostScrollView.frame = [self hostScrollViewFrame];
    hostScrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [hostScrollView setShowsHorizontalScrollIndicator:NO];
    hostScrollView.delaysContentTouches = NO;
#if !TARGET_OS_TV
    hostScrollView.alwaysBounceVertical = YES;
    _hostRefreshControl = [[UIRefreshControl alloc] init];
    _hostRefreshControl.attributedTitle = [[NSAttributedString alloc] initWithString:@"下拉刷新主机状态"
                                                                          attributes:@{NSForegroundColorAttributeName: [Utils nnSecondaryTextColor],
                                                                                       NSFontAttributeName: [UIFont systemFontOfSize:12.5f weight:UIFontWeightMedium]}];
    [_hostRefreshControl addTarget:self action:@selector(handleHostPullToRefresh:) forControlEvents:UIControlEventValueChanged];
    hostScrollView.refreshControl = _hostRefreshControl;
#endif
    
    self.collectionView.delaysContentTouches = NO;
    self.collectionView.allowsMultipleSelection = NO;
#if !TARGET_OS_TV
    self.collectionView.multipleTouchEnabled = NO;
#else
    // This is the only way to get long press events on a UICollectionViewCell :(
    UILongPressGestureRecognizer* cellLongPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleCollectionViewLongPress:)];
    cellLongPress.delaysTouchesBegan = YES;
    [self.collectionView addGestureRecognizer:cellLongPress];
#endif
    
    [self retrieveSavedHosts];
    _discMan = [[DiscoveryManager alloc] initWithHosts:[hostList allObjects] andCallback:self];
        
    [self updateTitle];
    [self.view addSubview:hostScrollView];
}

#if TARGET_OS_TV
-(void)handleCollectionViewLongPress:(UILongPressGestureRecognizer *)gestureRecognizer
{
    // FIXME: Something is delaying touches so we only get to the Begin state
    // before we actually want to signal the long press.
    if (gestureRecognizer.state != UIGestureRecognizerStateBegan) {
        return;
    }
    
    CGPoint point = [gestureRecognizer locationInView:self.collectionView];
    NSIndexPath *indexPath = [self.collectionView indexPathForItemAtPoint:point];
    if (indexPath != nil) {
        [self appLongClicked:_sortedAppList[indexPath.row] view:nil];
    }
}

- (void)openTvSettings:(id)sender
{
    [[UIApplication sharedApplication] openURL:[NSURL URLWithString:UIApplicationOpenSettingsURLString] options:@{} completionHandler:nil];
}
#endif

-(void)beginForegroundRefresh
{
    if (!_background) {
        // This will kick off box art caching
        [self updateHosts];
        
        // Reset state first so we can rediscover hosts that were deleted before
        [_discMan resetDiscoveryState];
        [_discMan startDiscovery];
        
        // This will refresh the applist when a paired host is selected
        if (_selectedHost != nil && _selectedHost.pairState == PairStatePaired) {
            [self hostClicked:_selectedHost view:nil];
        }
    }
}

-(void)handlePendingShortcutAction
{
    // Check if we have a pending shortcut action
    AppDelegate* delegate = (AppDelegate*)[UIApplication sharedApplication].delegate;
    if (delegate.pcUuidToLoad != nil) {
        // Find the host it corresponds to
        TemporaryHost* matchingHost = nil;
        for (TemporaryHost* host in hostList) {
            if ([host.uuid isEqualToString:delegate.pcUuidToLoad]) {
                matchingHost = host;
                break;
            }
        }
        
        // Clear the pending shortcut action
        delegate.pcUuidToLoad = nil;
        
        // Complete the request
        if (delegate.shortcutCompletionHandler != nil) {
            delegate.shortcutCompletionHandler(matchingHost != nil);
            delegate.shortcutCompletionHandler = nil;
        }
        
        if (matchingHost != nil && _selectedHost != matchingHost) {
            // Navigate to the host page
            [self hostClicked:matchingHost view:nil];
        }
    }
}

-(void)handleReturnToForeground
{
    _background = NO;
    
    [self beginForegroundRefresh];
    
    // Check for a pending shortcut action when returning to foreground
    [self handlePendingShortcutAction];
}

-(void)handleEnterBackground
{
    _background = YES;
    
    [_discMan stopDiscovery];
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    
#if !TARGET_OS_TV
    [[self revealViewController] setPrimaryViewController:self];
#endif
    
    [self.navigationController setNavigationBarHidden:NO animated:YES];
    
    // Check for a pending shortcut action when appearing
    [self handlePendingShortcutAction];
    
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(handleReturnToForeground)
                                                 name: UIApplicationDidBecomeActiveNotification
                                               object: nil];
    
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(handleEnterBackground)
                                                 name: UIApplicationWillResignActiveNotification
                                               object: nil];
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    
    // We can get here on home press while streaming
    // since the stream view segues to us just before
    // entering the background. We can't check the app
    // state here (since it's in transition), so we have
    // to use this function that will use our internal
    // state here to determine whether we're foreground.
    //
    // Note that this is neccessary here as we may enter
    // this view via an error dialog from the stream
    // view, so we won't get a return to active notification
    // for that which would normally fire beginForegroundRefresh.
    // Always return to host selection view instead of showing the secondary app grid
    if (_selectedHost != nil && !_directStreamPending) {
        [self showHostSelectionView];
    }
    [self beginForegroundRefresh];
}

- (void)viewDidDisappear:(BOOL)animated
{
    [super viewDidDisappear:animated];
    
    // when discovery stops, we must create a new instance because
    // you cannot restart an NSOperation when it is finished
    [_discMan stopDiscovery];
    
    // Purge the box art cache
    [_boxArtCache removeAllObjects];
    
    // Remove our lifetime observers to avoid triggering them
    // while streaming
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void) retrieveSavedHosts {
    DataManager* dataMan = [[DataManager alloc] init];
    NSArray* hosts = [dataMan getHosts];
    @synchronized(hostList) {
        [hostList addObjectsFromArray:hosts];
        
        // Initialize the non-persistent host state
        for (TemporaryHost* host in hostList) {
            if (host.activeAddress == nil) {
                host.activeAddress = host.localAddress;
            }
            if (host.activeAddress == nil) {
                host.activeAddress = host.externalAddress;
            }
            if (host.activeAddress == nil) {
                host.activeAddress = host.address;
            }
            if (host.activeAddress == nil) {
                host.activeAddress = host.ipv6Address;
            }
        }
    }
}

- (void) updateAllHosts:(NSArray *)hosts {
    // We must copy the array here because it could be modified
    // before our main thread dispatch happens.
    NSArray* hostsCopy = [NSArray arrayWithArray:hosts];
    dispatch_async(dispatch_get_main_queue(), ^{
        Log(LOG_D, @"New host list:");
        for (TemporaryHost* host in hostsCopy) {
            Log(LOG_D, @"Host: \n{\n\t name:%@ \n\t address:%@ \n\t localAddress:%@ \n\t externalAddress:%@ \n\t ipv6Address:%@ \n\t uuid:%@ \n\t mac:%@ \n\t pairState:%d \n\t online:%d \n\t activeAddress:%@ \n}", host.name, host.address, host.localAddress, host.externalAddress, host.ipv6Address, host.uuid, host.mac, host.pairState, host.state, host.activeAddress);
        }
        @synchronized(hostList) {
            [hostList removeAllObjects];
            [hostList addObjectsFromArray:hostsCopy];
        }
        [self updateHosts];
    });
}

- (void)updateHostShortcuts {
#if !TARGET_OS_TV
    NSMutableArray* quickActions = [[NSMutableArray alloc] init];
    
    @synchronized (hostList) {
        for (TemporaryHost* host in hostList) {
            // Pair state may be unknown if we haven't polled it yet, but the app list
            // count will persist from paired PCs
            if ([host.appList count] > 0) {
                UIApplicationShortcutItem* shortcut = [[UIApplicationShortcutItem alloc]
                                                       initWithType:@"PC"
                                                       localizedTitle:host.name
                                                       localizedSubtitle:nil
                                                       icon:[UIApplicationShortcutIcon iconWithType:UIApplicationShortcutIconTypePlay]
                                                       userInfo:[NSDictionary dictionaryWithObject:host.uuid forKey:@"UUID"]];
                [quickActions addObject: shortcut];
            }
        }
    }
    
    [UIApplication sharedApplication].shortcutItems = quickActions;
#endif
}

#if !TARGET_OS_TV
- (void)handleHostPullToRefresh:(UIRefreshControl *)sender {
    UIImpactFeedbackGenerator *haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [haptic impactOccurred];

    [_discMan stopDiscovery];
    [_discMan resetDiscoveryState];
    [_discMan startDiscovery];

    // Actively re-probe each saved host on background queue so offline->online transitions appear right away
    NSArray *hostsCopy;
    @synchronized(hostList) {
        hostsCopy = [hostList allObjects];
    }
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        for (TemporaryHost *host in hostsCopy) {
            HttpManager *hMan = [[HttpManager alloc] initWithHost:host];
            ServerInfoResponse *resp = [[ServerInfoResponse alloc] init];
            [hMan executeRequestSynchronously:[HttpRequest requestForResponse:resp withUrlRequest:[hMan newHttpServerInfoRequest]]];
            if ([resp isStatusOk]) {
                [resp populateHost:host];
                host.state = StateOnline;
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [self updateHosts];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [sender endRefreshing];
            });
        });
    });
}
#endif

- (void)updateHosts {
    Log(LOG_I, @"Updating hosts...");
    for (UIView *sub in [hostScrollView.subviews copy]) {
        if ([sub isKindOfClass:[UIComputerView class]]) {
            [sub removeFromSuperview];
        }
    }
    UIComputerView* addComp = [[UIComputerView alloc] initForAddWithCallback:self];
    UIComputerView* compView;
    float prevEdge = -1;
    @synchronized (hostList) {
        // Sort the host list in alphabetical order
        NSArray* sortedHostList = [[hostList allObjects] sortedArrayUsingSelector:@selector(compareName:)];
        for (TemporaryHost* comp in sortedHostList) {
            compView = [[UIComputerView alloc] initWithComputer:comp andCallback:self];
            compView.center = CGPointMake([self getCompViewX:compView addComp:addComp prevEdge:prevEdge], hostScrollView.frame.size.height / 2);
            prevEdge = compView.frame.origin.x + compView.frame.size.width;
            [hostScrollView addSubview:compView];
            
            // Start jobs to decode the box art in advance
            for (TemporaryApp* app in comp.appList) {
                dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
                    [self updateBoxArtCacheForApp:app];
                });
            }
        }
    }

#if !TARGET_OS_TV
    for (NSDictionary *webHost in [Utils savedWebHosts]) {
        UIComputerView *webViewCard = [[UIComputerView alloc] initWithWebHost:webHost andCallback:self];
        webViewCard.center = CGPointMake([self getCompViewX:webViewCard addComp:addComp prevEdge:prevEdge], hostScrollView.frame.size.height / 2);
        prevEdge = webViewCard.frame.origin.x + webViewCard.frame.size.width;
        [hostScrollView addSubview:webViewCard];
    }
#endif
    
    // Create or delete host shortcuts as needed
    [self updateHostShortcuts];
    
    // Update the title in case we now have a PC
    [self updateTitle];
    
    prevEdge = [self getCompViewX:addComp addComp:addComp prevEdge:prevEdge];
    addComp.center = CGPointMake(prevEdge, hostScrollView.frame.size.height / 2);
    
    [hostScrollView addSubview:addComp];
    CGFloat trailingPadding = [self hostPaddingForAddView:addComp];
    [hostScrollView setContentSize:CGSizeMake(CGRectGetMaxX(addComp.frame) + trailingPadding, hostScrollView.frame.size.height)];
    [self updateHostScrollViewInsets];
}

- (CGFloat)hostPaddingForAddView:(UIComputerView *)addComp {
#if TARGET_OS_TV
    return 100.0;
#else
    return ([UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPad) ? 28.0 : 18.0;
#endif
}

- (float) getCompViewX:(UIComputerView*)comp addComp:(UIComputerView*)addComp prevEdge:(float)prevEdge {
    CGFloat padding = [self hostPaddingForAddView:addComp];
    
    if (prevEdge == -1) {
        return hostScrollView.frame.origin.x + comp.frame.size.width / 2 + padding;
    } else {
        return prevEdge + comp.frame.size.width / 2 + padding;
    }
}

// This function forces immediate decoding of the UIImage, rather
// than the default lazy decoding that results in janky scrolling.
+ (UIImage*) loadBoxArtForCaching:(TemporaryApp*)app {
    UIImage* boxArt;
    
    NSData* imageData = [NSData dataWithContentsOfFile:[AppAssetManager boxArtPathForApp:app]];
    if (imageData == nil) {
        // No box art on disk
        return nil;
    }
    
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)imageData, NULL);
    CGImageRef cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil);
    
    size_t width = CGImageGetWidth(cgImage);
    size_t height = CGImageGetHeight(cgImage);
    
    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    CGContextRef imageContext =  CGBitmapContextCreate(NULL, width, height, 8, width * 4, colorSpace,
                                                       (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(colorSpace);

    CGContextDrawImage(imageContext, CGRectMake(0, 0, width, height), cgImage);
    
    CGImageRef outputImage = CGBitmapContextCreateImage(imageContext);

    boxArt = [UIImage imageWithCGImage:outputImage];
    
    CGImageRelease(outputImage);
    CGContextRelease(imageContext);
    
    CGImageRelease(cgImage);
    CFRelease(source);
    
    return boxArt;
}

- (void) updateBoxArtCacheForApp:(TemporaryApp*)app {
    if ([_boxArtCache objectForKey:app] == nil) {
        UIImage* image = [MainFrameViewController loadBoxArtForCaching:app];
        if (image != nil) {
            // Add the image to our cache if it was present
            [_boxArtCache setObject:image forKey:app];
        }
    }
}

- (void) updateAppsForHost:(TemporaryHost*)host {
    if (host != _selectedHost) {
        Log(LOG_W, @"Mismatched host during app update");
        return;
    }
    
    _sortedAppList = [host.appList allObjects];
    _sortedAppList = [_sortedAppList sortedArrayUsingSelector:@selector(compareName:)];
    
    if (!_showHiddenApps) {
        NSMutableArray* visibleAppList = [NSMutableArray array];
        for (TemporaryApp* app in _sortedAppList) {
            if (!app.hidden) {
                [visibleAppList addObject:app];
            }
        }
        _sortedAppList = visibleAppList;
    }
    
    [hostScrollView removeFromSuperview];
    [self.collectionView reloadData];
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    UICollectionViewCell* cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"AppCell" forIndexPath:indexPath];
    
    TemporaryApp* app = _sortedAppList[indexPath.row];
    UIAppView* appView = [[UIAppView alloc] initWithApp:app cache:_boxArtCache andCallback:self];
    
    CGFloat scale = 1.0;
    if (appView.bounds.size.width > 10.0) {
        scale = cell.bounds.size.width / appView.bounds.size.width;
        [appView setCenter:CGPointMake(appView.bounds.size.width / 2 * scale, appView.bounds.size.height / 2 * scale)];
        appView.transform = CGAffineTransformMakeScale(scale, scale);
    }
    
    for (UIView *subview in [cell.contentView.subviews copy]) {
        [subview removeFromSuperview];
    }
    cell.clipsToBounds = NO;
    cell.contentView.clipsToBounds = NO;
    [cell.contentView addSubview:appView];
    
    cell.layer.masksToBounds = NO;
#if !TARGET_OS_TV
    // Shadow opacity is controlled inside UIAppView based on whether the app
    // is hidden or not during the update cycle.
    // On tvOS, UIImageView with adjustsImageWhenAncestorFocused provides its own
    // rounded corners and focus shadow; a rectangular cell shadowPath leaves
    // sharp black corners visible behind unselected tiles.
    CGFloat cornerRadius = appView.layer.cornerRadius * scale;
    UIBezierPath *shadowPath = [UIBezierPath bezierPathWithRoundedRect:cell.bounds cornerRadius:cornerRadius];
    cell.contentView.layer.masksToBounds = NO;
    cell.contentView.layer.shadowColor = [UIColor blackColor].CGColor;
    cell.contentView.layer.shadowOffset = CGSizeMake(0.0f, 4.0f);
    cell.contentView.layer.shadowRadius = 6.0f;
    cell.contentView.layer.shadowPath = shadowPath.CGPath;
    cell.exclusiveTouch = YES;
#endif

    return cell;
}

- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)collectionView {
    return 1; // App collection only
}

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    if (_selectedHost != nil && _sortedAppList != nil) {
        return _sortedAppList.count;
    }
    else {
        return 0;
    }
}

- (void)didReceiveMemoryWarning
{
    [super didReceiveMemoryWarning];
    
    // Purge the box art cache on low memory
    [_boxArtCache removeAllObjects];
}

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {
    [self.view endEditing:YES];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

- (void) disableNavigation {
    self.navigationController.navigationBar.topItem.rightBarButtonItem.enabled = NO;
    self.navigationController.navigationBar.topItem.leftBarButtonItem.enabled = NO;
}

- (void) enableNavigation {
    self.navigationController.navigationBar.topItem.rightBarButtonItem.enabled = YES;
    self.navigationController.navigationBar.topItem.leftBarButtonItem.enabled = YES;
}

#if TARGET_OS_TV
- (BOOL)canBecomeFocused {
    return YES;
}
#endif

@end
