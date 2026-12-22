//
//  Utils.m
//  Moonlight
//
//  Created by Diego Waxemberg on 10/20/14.
//  Copyright (c) 2014 Moonlight Stream. All rights reserved.
//

#import "Utils.h"
#import <Security/Security.h>

#include <arpa/inet.h>
#include <netinet/in.h>
#include <netdb.h>

@implementation Utils

+ (NSData*) randomBytes:(NSInteger)length {
    char* bytes = malloc(length);
    arc4random_buf(bytes, length);
    NSData* randomData = [NSData dataWithBytes:bytes length:length];
    free(bytes);
    return randomData;
}

+ (NSData*) hexToBytes:(NSString*) hex {
    unsigned long len = [hex length];
    NSMutableData* data = [NSMutableData dataWithCapacity:len / 2];
    char byteChars[3] = {'\0','\0','\0'};
    unsigned long wholeByte;
    
    const char *chars = [hex UTF8String];
    int i = 0;
    while (i < len) {
        byteChars[0] = chars[i++];
        byteChars[1] = chars[i++];
        wholeByte = strtoul(byteChars, NULL, 16);
        [data appendBytes:&wholeByte length:1];
    }
    
    return data;
}

+ (NSString*) bytesToHex:(NSData*)data {
    const unsigned char* bytes = [data bytes];
    NSMutableString *hex = [[NSMutableString alloc] init];
    for (int i = 0; i < [data length]; i++) {
        [hex appendFormat:@"%02X" , bytes[i]];
    }
    return hex;
}

+ (BOOL)isActiveNetworkVPN {
    NSDictionary *dict = CFBridgingRelease(CFNetworkCopySystemProxySettings());
    NSArray *keys = [dict[@"__SCOPED__"] allKeys];
    for (NSString *key in keys) {
        if ([key containsString:@"tap"] ||
            [key containsString:@"tun"] ||
            [key containsString:@"ppp"] ||
            [key containsString:@"ipsec"]) {
            return YES;
        }
    }
    return NO;
}

#if !TARGET_OS_TV
NSString * const NNThemeDidChangeNotification = @"NNThemeDidChangeNotification";

+ (void) launchUrl:(NSString*)urlString {
    [[UIApplication sharedApplication] openURL:[NSURL URLWithString:urlString] options:@{} completionHandler:nil];
}

+ (NSInteger) appearanceMode {
    NSNumber *val = [[NSUserDefaults standardUserDefaults] objectForKey:@"MLAppearanceMode"];
    if (val == nil) {
        return 0; // Follow System by default
    }
    NSInteger m = [val integerValue];
    return (m >= 0 && m <= 2) ? m : 0;
}

+ (void) setAppearanceMode:(NSInteger)mode {
    NSInteger clamped = (mode >= 0 && mode <= 2) ? mode : 0;
    [[NSUserDefaults standardUserDefaults] setInteger:clamped forKey:@"MLAppearanceMode"];
    [self applyAppearanceModeToAllWindows];
}

+ (void) applyAppearanceModeToAllWindows {
    NSInteger mode = [self appearanceMode];
    UIUserInterfaceStyle style = UIUserInterfaceStyleUnspecified;
    if (mode == 1) {
        style = UIUserInterfaceStyleLight;
    } else if (mode == 2) {
        style = UIUserInterfaceStyleDark;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                for (UIWindow *window in ((UIWindowScene *)scene).windows) {
                    window.overrideUserInterfaceStyle = style;
                }
            }
        }
        [[NSNotificationCenter defaultCenter] postNotificationName:NNThemeDidChangeNotification object:nil];
    });
}

+ (UIColor *) nnCanvasBackgroundColor {
    return [UIColor colorWithDynamicProvider:^UIColor * _Nonnull(UITraitCollection * _Nonnull tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleLight) {
            return [UIColor colorWithRed:0.945 green:0.955 blue:0.968 alpha:1.0]; // #F1F4F7 cool anodized aluminum white
        }
        return [UIColor colorWithRed:0.078 green:0.082 blue:0.094 alpha:1.0]; // #141518 deep slate charcoal
    }];
}

+ (UIColor *) nnCardBackgroundColor {
    return [UIColor colorWithDynamicProvider:^UIColor * _Nonnull(UITraitCollection * _Nonnull tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleLight) {
            return [UIColor colorWithRed:1.0 green:1.0 blue:1.0 alpha:0.94];
        }
        return [UIColor colorWithRed:0.118 green:0.125 blue:0.145 alpha:0.86];
    }];
}

+ (UIColor *) nnGroupedCardBackgroundColor {
    return [UIColor colorWithDynamicProvider:^UIColor * _Nonnull(UITraitCollection * _Nonnull tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleLight) {
            return [UIColor whiteColor];
        }
        return [UIColor colorWithRed:0.145 green:0.153 blue:0.175 alpha:0.95];
    }];
}

+ (UIColor *) nnSeparatorColor {
    return [UIColor colorWithDynamicProvider:^UIColor * _Nonnull(UITraitCollection * _Nonnull tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleLight) {
            return [UIColor colorWithWhite:0.0 alpha:0.08];
        }
        return [UIColor colorWithWhite:1.0 alpha:0.10];
    }];
}

+ (UIColor *) nnCardBorderColor {
    return [UIColor colorWithDynamicProvider:^UIColor * _Nonnull(UITraitCollection * _Nonnull tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleLight) {
            return [UIColor colorWithWhite:0.0 alpha:0.08];
        }
        return [UIColor colorWithWhite:1.0 alpha:0.14];
    }];
}

+ (UIColor *) nnPrimaryTextColor {
    return [UIColor colorWithDynamicProvider:^UIColor * _Nonnull(UITraitCollection * _Nonnull tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleLight) {
            return [UIColor colorWithRed:0.08 green:0.09 blue:0.11 alpha:1.0];
        }
        return [UIColor whiteColor];
    }];
}

+ (UIColor *) nnSecondaryTextColor {
    return [UIColor colorWithDynamicProvider:^UIColor * _Nonnull(UITraitCollection * _Nonnull tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleLight) {
            return [UIColor colorWithRed:0.08 green:0.09 blue:0.11 alpha:0.55];
        }
        return [UIColor colorWithWhite:1.0 alpha:0.52];
    }];
}

+ (UIColor *) nnAccentBlueColor {
    return [UIColor colorWithDynamicProvider:^UIColor * _Nonnull(UITraitCollection * _Nonnull tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleLight) {
            return [UIColor colorWithRed:0.0 green:0.478 blue:1.0 alpha:1.0]; // #007AFF
        }
        return [UIColor colorWithRed:0.039 green:0.518 blue:1.0 alpha:1.0]; // #0A84FF
    }];
}

+ (UIColor *) nnSegmentBackgroundColor {
    return [UIColor colorWithDynamicProvider:^UIColor * _Nonnull(UITraitCollection * _Nonnull tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleLight) {
            return [UIColor colorWithWhite:0.0 alpha:0.06];
        }
        return [UIColor colorWithWhite:1.0 alpha:0.08];
    }];
}

+ (UIImage *) nnTrackImageWithColor:(UIColor *)color height:(CGFloat)h {
    CGSize size = CGSizeMake(h * 3.0f, h);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    UIImage *img = [renderer imageWithActions:^(UIGraphicsImageRendererContext * _Nonnull ctx) {
        UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, size.width, size.height) cornerRadius:h / 2.0f];
        [color setFill];
        [path fill];
    }];
    return [img resizableImageWithCapInsets:UIEdgeInsetsMake(0, h / 2.0f, 0, h / 2.0f)];
}

+ (UIImage *) nnSliderThumbImage {
    static UIImage *cachedThumb = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        CGSize size = CGSizeMake(30.0f, 30.0f);
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
        cachedThumb = [renderer imageWithActions:^(UIGraphicsImageRendererContext * _Nonnull ctx) {
            CGContextRef cg = ctx.CGContext;
            CGRect circle = CGRectMake(3.0f, 2.0f, 24.0f, 24.0f);
            CGContextSaveGState(cg);
            CGContextSetShadowWithColor(cg, CGSizeMake(0, 2.0f), 4.0f, [UIColor colorWithWhite:0.0 alpha:0.24].CGColor);
            [[UIColor whiteColor] setFill];
            [[UIBezierPath bezierPathWithOvalInRect:circle] fill];
            CGContextRestoreGState(cg);
            [[UIColor colorWithWhite:0.0 alpha:0.08] setStroke];
            UIBezierPath *ring = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(circle, 0.25f, 0.25f)];
            ring.lineWidth = 0.5f;
            [ring stroke];
        }];
    });
    return cachedThumb;
}

+ (void) styleIOSSlider:(UISlider *)slider {
    BOOL light = (slider.traitCollection.userInterfaceStyle == UIUserInterfaceStyleLight);
    UIColor *blue = light
        ? [UIColor colorWithRed:0.0 green:0.478 blue:1.0 alpha:1.0]
        : [UIColor colorWithRed:0.039 green:0.518 blue:1.0 alpha:1.0];
    UIColor *muted = light
        ? [UIColor colorWithWhite:0.0 alpha:0.12]
        : [UIColor colorWithWhite:1.0 alpha:0.18];
    [slider setMinimumTrackImage:[self nnTrackImageWithColor:blue height:5.0f] forState:UIControlStateNormal];
    [slider setMaximumTrackImage:[self nnTrackImageWithColor:muted height:5.0f] forState:UIControlStateNormal];
    [slider setThumbImage:[self nnSliderThumbImage] forState:UIControlStateNormal];
    [slider setThumbImage:[self nnSliderThumbImage] forState:UIControlStateHighlighted];
}

+ (void) styleIOSSwitch:(UISwitch *)sw {
    sw.onTintColor = [UIColor systemGreenColor];
}

+ (NSInteger) keyboardMode {
    return [[NSUserDefaults standardUserDefaults] integerForKey:@"MLKeyboardMode"] == 1 ? 1 : 0;
}

+ (void) setKeyboardMode:(NSInteger)mode {
    [[NSUserDefaults standardUserDefaults] setInteger:(mode == 1 ? 1 : 0) forKey:@"MLKeyboardMode"];
}

+ (float) floatingKeyboardScale {
    float val = [[NSUserDefaults standardUserDefaults] floatForKey:@"MLFloatingKeyboardScale"];
    return (val >= 0.7f && val <= 1.3f) ? val : 1.0f;
}

+ (void) setFloatingKeyboardScale:(float)scale {
    float clamped = MAX(0.7f, MIN(1.3f, scale));
    [[NSUserDefaults standardUserDefaults] setFloat:clamped forKey:@"MLFloatingKeyboardScale"];
}

+ (BOOL) floatingKeyboardShowNumpad {
    NSNumber *val = [[NSUserDefaults standardUserDefaults] objectForKey:@"MLFloatingKeyboardShowNumpad"];
    return (val == nil) ? YES : [val boolValue];
}

+ (void) setFloatingKeyboardShowNumpad:(BOOL)show {
    [[NSUserDefaults standardUserDefaults] setBool:show forKey:@"MLFloatingKeyboardShowNumpad"];
}

+ (BOOL) threeFingerKeyboardToggleEnabled {
    NSNumber *val = [[NSUserDefaults standardUserDefaults] objectForKey:@"MLThreeFingerKeyboardToggle"];
    return (val == nil) ? NO : [val boolValue]; // Default OFF to avoid accidental keyboard popups
}

+ (void) setThreeFingerKeyboardToggleEnabled:(BOOL)enabled {
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:@"MLThreeFingerKeyboardToggle"];
}

+ (NSInteger) selectedDisplayIndex {
    return [[NSUserDefaults standardUserDefaults] integerForKey:@"MLSelectedDisplayIndex"] == 1 ? 1 : 0;
}

+ (void) setSelectedDisplayIndex:(NSInteger)index {
    [[NSUserDefaults standardUserDefaults] setInteger:(index == 1 ? 1 : 0) forKey:@"MLSelectedDisplayIndex"];
}

static NSString * const kNNWebHostsDefaultsKey = @"NNWebHostsList";
static NSString * const kNNWebKeychainService = @"com.nnremote.webhost.credentials";

+ (NSArray<NSDictionary *> *) savedWebHosts {
    NSArray *raw = [[NSUserDefaults standardUserDefaults] arrayForKey:kNNWebHostsDefaultsKey];
    if (![raw isKindOfClass:[NSArray class]]) {
        return @[];
    }
    return raw;
}

+ (void) saveWebHost:(NSDictionary *)hostDict {
    if (hostDict == nil || [hostDict[@"id"] length] == 0) {
        return;
    }
    NSMutableArray *list = [NSMutableArray arrayWithArray:[self savedWebHosts]];
    NSString *targetId = hostDict[@"id"];
    NSInteger foundIdx = NSNotFound;
    for (NSInteger i = 0; i < list.count; i++) {
        if ([list[i][@"id"] isEqualToString:targetId]) {
            foundIdx = i;
            break;
        }
    }
    if (foundIdx != NSNotFound) {
        list[foundIdx] = hostDict;
    } else {
        [list addObject:hostDict];
    }
    [[NSUserDefaults standardUserDefaults] setObject:list forKey:kNNWebHostsDefaultsKey];
}

+ (void) removeWebHostWithId:(NSString *)hostId {
    if (hostId.length == 0) return;
    NSMutableArray *list = [NSMutableArray arrayWithArray:[self savedWebHosts]];
    NSMutableArray *filtered = [NSMutableArray array];
    for (NSDictionary *d in list) {
        if (![d[@"id"] isEqualToString:hostId]) {
            [filtered addObject:d];
        }
    }
    [[NSUserDefaults standardUserDefaults] setObject:filtered forKey:kNNWebHostsDefaultsKey];
    [self deleteCredentialsForWebHostId:hostId];
}

+ (void) saveCredentialsForWebHostId:(NSString *)hostId username:(NSString *)username password:(NSString *)password {
    if (hostId.length == 0) return;
    NSDictionary *payload = @{
        @"username": username ?: @"",
        @"password": password ?: @""
    };
    NSData *jsonData = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    if (jsonData == nil) return;

    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kNNWebKeychainService,
        (__bridge id)kSecAttrAccount: hostId
    };
    SecItemDelete((__bridge CFDictionaryRef)query);

    NSMutableDictionary *addItem = [query mutableCopy];
    addItem[(__bridge id)kSecValueData] = jsonData;
    addItem[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlock;
    SecItemAdd((__bridge CFDictionaryRef)addItem, NULL);
}

+ (NSDictionary<NSString *, NSString *> *) credentialsForWebHostId:(NSString *)hostId {
    if (hostId.length == 0) return nil;
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kNNWebKeychainService,
        (__bridge id)kSecAttrAccount: hostId,
        (__bridge id)kSecReturnData: @YES,
        (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitOne
    };
    CFTypeRef result = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
    if (status != errSecSuccess || result == NULL) {
        return nil;
    }
    NSData *data = (__bridge_transfer NSData *)result;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    return [obj isKindOfClass:[NSDictionary class]] ? obj : nil;
}

+ (void) deleteCredentialsForWebHostId:(NSString *)hostId {
    if (hostId.length == 0) return;
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kNNWebKeychainService,
        (__bridge id)kSecAttrAccount: hostId
    };
    SecItemDelete((__bridge CFDictionaryRef)query);
}
#else
NSString * const NNThemeDidChangeNotification = @"NNThemeDidChangeNotification";
#endif

+ (void) addHelpOptionToDialog:(UIAlertController*)dialog {
#if !TARGET_OS_TV
    // tvOS doesn't have a browser
    [dialog addAction:[UIAlertAction actionWithTitle:@"帮助" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action){
        [Utils launchUrl:@"https://github.com/moonlight-stream/moonlight-docs/wiki/Troubleshooting"];
    }]];
#endif
}

+ (BOOL) parseAddressPortString:(NSString*)addressPort address:(NSRange*)address port:(NSRange*)port {
    if (![addressPort containsString:@":"]) {
        // If there's no port or IPv6 separator, the whole thing is an address
        *address = NSMakeRange(0, [addressPort length]);
        *port = NSMakeRange(NSNotFound, 0);
        return TRUE;
    }
    
    NSInteger locationOfOpeningBracket = [addressPort rangeOfString:@"["].location;
    NSInteger locationOfClosingBracket = [addressPort rangeOfString:@"]"].location;
    if (locationOfOpeningBracket != NSNotFound || locationOfClosingBracket != NSNotFound) {
        // If we have brackets, it's an IPv6 address
        if (locationOfOpeningBracket == NSNotFound || locationOfClosingBracket == NSNotFound ||
            locationOfClosingBracket < locationOfOpeningBracket) {
            // Invalid address format
            return FALSE;
        }
        
        // Cut at the brackets
        *address = NSMakeRange(locationOfOpeningBracket + 1, locationOfClosingBracket - locationOfOpeningBracket - 1);
    }
    else {
        // It's an IPv4 address, so just cut at the port separator
        *address = NSMakeRange(0, [addressPort rangeOfString:@":"].location);
    }
    
    NSUInteger remainingStringLocation = address->location + address->length;
    NSRange remainingStringRange = NSMakeRange(remainingStringLocation, [addressPort length] - remainingStringLocation);
    NSInteger locationOfPortSeparator = [addressPort rangeOfString:@":" options:0 range:remainingStringRange].location;
    if (locationOfPortSeparator != NSNotFound) {
        *port = NSMakeRange(locationOfPortSeparator + 1, [addressPort length] - locationOfPortSeparator - 1);
    }
    else {
        *port = NSMakeRange(NSNotFound, 0);
    }
    
    return TRUE;
}

+ (NSString*) addressPortStringToAddress:(NSString*)addressPort {
    NSRange addressRange, portRange;
    if (![self parseAddressPortString:addressPort address:&addressRange port:&portRange]) {
        return nil;
    }
    
    return [addressPort substringWithRange:addressRange];
}

+ (unsigned short) addressPortStringToPort:(NSString*)addressPort {
    NSRange addressRange, portRange;
    if (![self parseAddressPortString:addressPort address:&addressRange port:&portRange] || portRange.location == NSNotFound) {
        return 47989;
    }
    
    return [[addressPort substringWithRange:portRange] integerValue];
}

+ (NSString*) addressAndPortToAddressPortString:(NSString*)address port:(unsigned short)port {
    if ([address containsString:@":"]) {
        // IPv6 addresses require escaping
        return [NSString stringWithFormat:@"[%@]:%u", address, port];
    }
    else {
        return [NSString stringWithFormat:@"%@:%u", address, port];
    }
}

+ (CGSize) getDisplayResolutionForWindow:(UIWindow*)window safeArea:(BOOL)safeArea {
    if (window == nil) {
        // The caller may not be in a window yet, so use the first one we can find
        for (UIScene* scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                window = ((UIWindowScene*)scene).windows.firstObject;
                if (window != nil) {
                    break;
                }
            }
        }
    }

    UIScreen* screen = window.windowScene.screen ?: window.screen ?: [UIScreen mainScreen];
    CGRect bounds = window != nil ? window.bounds : screen.bounds;

    CGFloat width = bounds.size.width;
    if (safeArea && window != nil) {
        // The video is centered, so leave room for the larger inset on both sides
        // (the insets are one-sided on displays like those of iPhone Duo)
        width -= 2 * MAX(window.safeAreaInsets.left, window.safeAreaInsets.right);
    }

    // Use the native scale rather than the UI scale, so we match the physical pixels
    // of displays that downsample the UI (like the inner display of iPhone Duo, which
    // renders at 3x but has a 2670x1878 panel). Video encoders require even dimensions.
    CGFloat nativeScale = screen.nativeScale > 0 ? screen.nativeScale : screen.scale;
    NSInteger pixelWidth = MAX(256L, lround(width * nativeScale) & ~1L);
    NSInteger pixelHeight = MAX(256L, lround(bounds.size.height * nativeScale) & ~1L);
    return CGSizeMake(pixelWidth, pixelHeight);
}

@end

@implementation NSString (NSStringWithTrim)

- (NSString *)trim {
    return [self stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

@end
