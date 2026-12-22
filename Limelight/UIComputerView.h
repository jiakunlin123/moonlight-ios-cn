//
//  UIComputerView.h
//  Moonlight
//
//  Created by Diego Waxemberg on 10/22/14.
//  Copyright (c) 2014 Moonlight Stream. All rights reserved.
//

#import <UIKit/UIKit.h>
#import "TemporaryHost.h"

@protocol HostCallback <NSObject>

- (void) hostClicked:(TemporaryHost*)host view:(UIView*)view;
- (void) hostLongClicked:(TemporaryHost*)host view:(UIView*)view;
- (void) addHostClicked;
#if !TARGET_OS_TV
@optional
- (void) webHostClicked:(NSDictionary*)webHost view:(UIView*)view;
- (void) webHostLongClicked:(NSDictionary*)webHost view:(UIView*)view;
#endif

@end

#if !TARGET_OS_TV
@interface UIComputerView : UIButton <UIContextMenuInteractionDelegate>
#else
@interface UIComputerView : UIButton
#endif

- (id) initWithComputer:(TemporaryHost*)host andCallback:(id<HostCallback>)callback;
- (id) initForAddWithCallback:(id<HostCallback>)callback;
#if !TARGET_OS_TV
- (id) initWithWebHost:(NSDictionary*)webHost andCallback:(id<HostCallback>)callback;
#endif

@end
