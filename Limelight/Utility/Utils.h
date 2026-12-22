//
//  Utils.h
//  Moonlight
//
//  Created by Diego Waxemberg on 10/20/14.
//  Copyright (c) 2014 Moonlight Stream. All rights reserved.
//

@interface Utils : NSObject

typedef NS_ENUM(int, PairState) {
    PairStateUnknown,
    PairStateUnpaired,
    PairStatePaired
};

typedef NS_ENUM(int, State) {
    StateUnknown,
    StateOffline,
    StateOnline
};

+ (NSData*) randomBytes:(NSInteger)length;
+ (NSString*) bytesToHex:(NSData*)data;
+ (NSData*) hexToBytes:(NSString*) hex;
+ (void) addHelpOptionToDialog:(UIAlertController*)dialog;
+ (BOOL) isActiveNetworkVPN;
+ (BOOL) parseAddressPortString:(NSString*)addressPort address:(NSRange*)address port:(NSRange*)port;
+ (NSString*) addressPortStringToAddress:(NSString*)addressPort;
+ (unsigned short) addressPortStringToPort:(NSString*)addressPort;
+ (NSString*) addressAndPortToAddressPortString:(NSString*)address port:(unsigned short)port;
+ (CGSize) getDisplayResolutionForWindow:(UIWindow*)window safeArea:(BOOL)safeArea;

#if !TARGET_OS_TV
+ (void) launchUrl:(NSString*)urlString;
+ (NSInteger) appearanceMode; // 0: System, 1: Light, 2: Dark
+ (void) setAppearanceMode:(NSInteger)mode;
+ (void) applyAppearanceModeToAllWindows;
+ (UIColor *) nnCanvasBackgroundColor;
+ (UIColor *) nnCardBackgroundColor;
+ (UIColor *) nnCardBorderColor;
+ (UIColor *) nnPrimaryTextColor;
+ (UIColor *) nnSecondaryTextColor;
+ (UIColor *) nnAccentBlueColor;
+ (UIColor *) nnSegmentBackgroundColor;
+ (NSInteger) keyboardMode; // 0: System, 1: Floating Mac Numpad
+ (void) setKeyboardMode:(NSInteger)mode;
+ (float) floatingKeyboardScale; // 0.7 - 1.3
+ (void) setFloatingKeyboardScale:(float)scale;
+ (BOOL) floatingKeyboardShowNumpad;
+ (void) setFloatingKeyboardShowNumpad:(BOOL)show;
+ (NSInteger) selectedDisplayIndex; // 0: Primary (Desktop), 1: Secondary (Desktop 2)
+ (void) setSelectedDisplayIndex:(NSInteger)index;
#endif

@end

extern NSString * const NNThemeDidChangeNotification;

@interface NSString (NSStringWithTrim)

- (NSString*) trim;

@end
