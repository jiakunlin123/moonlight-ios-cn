//
//  AbsoluteTouchHandler.m
//  Moonlight
//
//  Created by Cameron Gutman on 11/1/20.
//  Copyright © 2020 Moonlight Game Streaming Project. All rights reserved.
//

#import "AbsoluteTouchHandler.h"

#include <Limelight.h>

// How long the fingers must be stationary to start a right click
#define LONG_PRESS_ACTIVATION_DELAY 0.650f

// How far the finger can move before it cancels a right click
#define LONG_PRESS_ACTIVATION_DELTA 0.01f

// How long the double tap deadzone stays in effect between touch up and touch down
#define DOUBLE_TAP_DEAD_ZONE_DELAY 0.250f

// How far the finger can move before it can override the double tap deadzone
#define DOUBLE_TAP_DEAD_ZONE_DELTA 0.025f

// Brief window to distinguish a 1-finger tap/drag from a 2-finger gesture without accidental left click
#define LEFT_BUTTON_DELAY 0.045f

@implementation AbsoluteTouchHandler {
    StreamView* view;

    NSTimer* longPressTimer;
    NSTimer* leftButtonDelayTimer;
    UITouch* lastTouchDown;
    CGPoint lastTouchDownLocation;
    UITouch* lastTouchUp;
    CGPoint lastTouchUpLocation;

    BOOL leftButtonPressed;
    BOOL rightButtonPressed;
    NSUInteger peakTouchCount;
    BOOL twoFingerMoved;
    CGPoint twoFingerStartAvg;
    CGPoint twoFingerLastAvg;
    CGFloat accumScrollY;
    CGFloat accumScrollX;
}

- (id)initWithView:(StreamView*)view {
    self = [self init];
    self->view = view;
    return self;
}

- (float)scrollSensitivity {
    float val = [[NSUserDefaults standardUserDefaults] floatForKey:@"MLScrollSensitivity"];
    return (val >= 0.5f && val <= 3.0f) ? val : 1.0f;
}

- (CGPoint)averagePointOfTouches:(NSSet *)allTouches {
    CGFloat sumX = 0, sumY = 0;
    NSUInteger count = 0;
    for (UITouch *t in allTouches) {
        if (t.phase != UITouchPhaseEnded && t.phase != UITouchPhaseCancelled) {
            CGPoint p = [t locationInView:view];
            sumX += p.x;
            sumY += p.y;
            count++;
        }
    }
    if (count == 0) {
        return CGPointZero;
    }
    return CGPointMake(sumX / count, sumY / count);
}

- (void)cancelTimers {
    [longPressTimer invalidate];
    longPressTimer = nil;
    [leftButtonDelayTimer invalidate];
    leftButtonDelayTimer = nil;
}

- (void)pressLeftButtonNow {
    [leftButtonDelayTimer invalidate];
    leftButtonDelayTimer = nil;
    if (!leftButtonPressed && peakTouchCount == 1) {
        leftButtonPressed = YES;
        LiSendMouseButtonEvent(BUTTON_ACTION_PRESS, BUTTON_LEFT);
    }
}

- (void)onLeftButtonDelayExpired:(NSTimer*)timer {
    [self pressLeftButtonNow];
}

- (void)onLongPressStart:(NSTimer*)timer {
    if (peakTouchCount != 1) {
        return;
    }
    [self cancelTimers];
    if (leftButtonPressed) {
        LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_LEFT);
        leftButtonPressed = NO;
    }
    rightButtonPressed = YES;
    LiSendMouseButtonEvent(BUTTON_ACTION_PRESS, BUTTON_RIGHT);
}

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {
    NSUInteger activeCount = 0;
    for (UITouch *t in [event allTouches]) {
        if (t.phase != UITouchPhaseEnded && t.phase != UITouchPhaseCancelled) {
            activeCount++;
        }
    }
    if (activeCount > peakTouchCount) {
        peakTouchCount = activeCount;
    }

    if (activeCount == 1 && peakTouchCount == 1) {
        UITouch* touch = [touches anyObject];
        CGPoint touchLocation = [touch locationInView:view];

        // Don't reposition for finger down events within the deadzone. This makes double-clicking easier.
        if (lastTouchUp == nil ||
            touch.timestamp - lastTouchUp.timestamp > DOUBLE_TAP_DEAD_ZONE_DELAY ||
            sqrt(pow((touchLocation.x / view.bounds.size.width) - (lastTouchUpLocation.x / view.bounds.size.width), 2) +
                 pow((touchLocation.y / view.bounds.size.height) - (lastTouchUpLocation.y / view.bounds.size.height), 2)) > DOUBLE_TAP_DEAD_ZONE_DELTA) {
            [view updateCursorLocation:touchLocation isMouse:NO];
        }

        // Delay left-button press briefly so a 2-finger tap/scroll doesn't fire a stray left click first
        [self cancelTimers];
        leftButtonDelayTimer = [NSTimer scheduledTimerWithTimeInterval:LEFT_BUTTON_DELAY
                                                                target:self
                                                              selector:@selector(onLeftButtonDelayExpired:)
                                                              userInfo:nil
                                                               repeats:NO];

        longPressTimer = [NSTimer scheduledTimerWithTimeInterval:LONG_PRESS_ACTIVATION_DELAY
                                                          target:self
                                                        selector:@selector(onLongPressStart:)
                                                        userInfo:nil
                                                         repeats:NO];

        lastTouchDown = touch;
        lastTouchDownLocation = touchLocation;
    }
    else if (activeCount == 2) {
        // Cancel any pending single-finger actions when entering 2-finger gesture
        [self cancelTimers];
        if (leftButtonPressed) {
            LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_LEFT);
            leftButtonPressed = NO;
        }
        if (rightButtonPressed) {
            LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_RIGHT);
            rightButtonPressed = NO;
        }

        CGPoint avg = [self averagePointOfTouches:[event allTouches]];
        twoFingerStartAvg = avg;
        twoFingerLastAvg = avg;
        twoFingerMoved = NO;
        accumScrollY = 0;
        accumScrollX = 0;
    }
    else if (activeCount >= 3) {
        // 3-finger gesture (keyboard toggle): cancel everything cleanly
        [self cancelTimers];
        if (leftButtonPressed) {
            LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_LEFT);
            leftButtonPressed = NO;
        }
        if (rightButtonPressed) {
            LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_RIGHT);
            rightButtonPressed = NO;
        }
    }
}

- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event {
    NSUInteger activeCount = 0;
    for (UITouch *t in [event allTouches]) {
        if (t.phase != UITouchPhaseEnded && t.phase != UITouchPhaseCancelled) {
            activeCount++;
        }
    }

    if (activeCount == 1 && peakTouchCount == 1) {
        UITouch* touch = [touches anyObject];
        CGPoint touchLocation = [touch locationInView:view];

        if (sqrt(pow((touchLocation.x / view.bounds.size.width) - (lastTouchDownLocation.x / view.bounds.size.width), 2) +
                 pow((touchLocation.y / view.bounds.size.height) - (lastTouchDownLocation.y / view.bounds.size.height), 2)) > LONG_PRESS_ACTIVATION_DELTA) {
            [longPressTimer invalidate];
            longPressTimer = nil;
            [self pressLeftButtonNow];
        }

        [view updateCursorLocation:touchLocation isMouse:NO];
    }
    else if (activeCount == 2 && peakTouchCount == 2) {
        CGPoint avg = [self averagePointOfTouches:[event allTouches]];

        if (!twoFingerMoved && hypotf(avg.x - twoFingerStartAvg.x, avg.y - twoFingerStartAvg.y) >= 8.0f) {
            twoFingerMoved = YES;
            // Position cursor at gesture center so macOS scrolls the window under the fingers
            [view updateCursorLocation:twoFingerStartAvg isMouse:NO];
        }

        if (twoFingerMoved) {
            float scrollSens = [self scrollSensitivity];
            CGFloat dy = avg.y - twoFingerLastAvg.y;
            CGFloat dx = avg.x - twoFingerLastAvg.x;

            accumScrollY += dy * 10.0f * scrollSens;
            short scrollDeltaY = (short)accumScrollY;
            if (scrollDeltaY != 0) {
                accumScrollY -= scrollDeltaY;
                LiSendHighResScrollEvent(scrollDeltaY);
            }

            accumScrollX += dx * 10.0f * scrollSens;
            short scrollDeltaX = (short)accumScrollX;
            if (scrollDeltaX != 0) {
                accumScrollX -= scrollDeltaX;
                // Horizontal scroll sign matches macOS natural direction
                LiSendHighResHScrollEvent(-scrollDeltaX);
            }
        }

        twoFingerLastAvg = avg;
    }
}

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    // Only fire end logic if all touches have ended
    if ([[event allTouches] count] == [touches count]) {
        [self cancelTimers];

        if (peakTouchCount == 1) {
            if (!leftButtonPressed && !rightButtonPressed) {
                // Quick single tap completed before LEFT_BUTTON_DELAY expired
                dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
                    LiSendMouseButtonEvent(BUTTON_ACTION_PRESS, BUTTON_LEFT);
                    usleep(50 * 1000);
                    LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_LEFT);
                });
            } else {
                if (leftButtonPressed) {
                    LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_LEFT);
                    leftButtonPressed = NO;
                }
                if (rightButtonPressed) {
                    LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_RIGHT);
                    rightButtonPressed = NO;
                }
            }

            // Remember this last touch for touch-down deadzoning
            lastTouchUp = [touches anyObject];
            lastTouchUpLocation = [lastTouchUp locationInView:view];
        }
        else if (peakTouchCount == 2 && !twoFingerMoved) {
            // Two-finger tap -> Right click at the midpoint of the two fingers
            [view updateCursorLocation:twoFingerStartAvg isMouse:NO];
            dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
                LiSendMouseButtonEvent(BUTTON_ACTION_PRESS, BUTTON_RIGHT);
                usleep(80 * 1000);
                LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_RIGHT);
            });
        }
        else {
            if (leftButtonPressed) {
                LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_LEFT);
                leftButtonPressed = NO;
            }
            if (rightButtonPressed) {
                LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_RIGHT);
                rightButtonPressed = NO;
            }
        }

        peakTouchCount = 0;
        twoFingerMoved = NO;
        accumScrollY = 0;
        accumScrollX = 0;
    }
}

- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event {
    [self cancelTimers];
    if (leftButtonPressed) {
        LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_LEFT);
        leftButtonPressed = NO;
    }
    if (rightButtonPressed) {
        LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_RIGHT);
        rightButtonPressed = NO;
    }
    peakTouchCount = 0;
    twoFingerMoved = NO;
    accumScrollY = 0;
    accumScrollX = 0;
}

@end
