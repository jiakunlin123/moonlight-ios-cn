//
//  AbsoluteTouchHandler.m
//  Moonlight
//
//  Created by Cameron Gutman on 11/1/20.
//  Copyright © 2020 Moonlight Game Streaming Project. All rights reserved.
//

#import "AbsoluteTouchHandler.h"

#include <Limelight.h>

// Native macOS/iPadOS style long-press right click delay
#define LONG_PRESS_ACTIVATION_DELAY 0.450f

// Movement threshold (in points) before a single touch becomes a drag
#define SINGLE_TOUCH_DRAG_THRESHOLD 8.0f

// Movement threshold (in points) before a 2-finger gesture becomes a scroll
#define TWO_FINGER_SCROLL_THRESHOLD 8.0f

// How long the double tap deadzone stays in effect between touch up and touch down
#define DOUBLE_TAP_DEAD_ZONE_DELAY 0.250f

// How far the finger can move before it can override the double tap deadzone
#define DOUBLE_TAP_DEAD_ZONE_DELTA 0.025f

@implementation AbsoluteTouchHandler {
    StreamView* view;
    dispatch_queue_t inputQueue;

    NSTimer* longPressTimer;
    UITouch* primaryTouch;
    CGPoint primaryDownLocation;
    UITouch* lastTouchUp;
    CGPoint lastTouchUpLocation;

    BOOL isDragging;
    BOOL rightButtonHeld;
    BOOL twoFingerRightClickFired;
    BOOL gestureStartedOutsideVideo;
    NSUInteger peakTouchCount;
    BOOL twoFingerMoved;
    CGPoint twoFingerTargetLocation;
    CGPoint twoFingerStartAvg;
    CGPoint twoFingerLastAvg;
    CGFloat accumScrollY;
    CGFloat accumScrollX;
}

- (id)initWithView:(StreamView*)view {
    self = [self init];
    self->view = view;
    self->inputQueue = dispatch_queue_create("com.moonlight.absolute.touch", DISPATCH_QUEUE_SERIAL);
    return self;
}

- (float)scrollSensitivity {
    float val = [[NSUserDefaults standardUserDefaults] floatForKey:@"MLScrollSensitivity"];
    return (val >= 0.5f && val <= 3.0f) ? val : 1.0f;
}

- (BOOL)isPointInsideVideoRect:(CGPoint)point {
    CGSize videoSize = [view getVideoAreaSize];
    if (videoSize.width <= 0 || videoSize.height <= 0) {
        return YES;
    }
    CGRect videoRect = CGRectMake((view.bounds.size.width - videoSize.width) / 2.0f,
                                  (view.bounds.size.height - videoSize.height) / 2.0f,
                                  videoSize.width,
                                  videoSize.height);
    return CGRectContainsPoint(videoRect, point);
}

- (void)showRippleAtPoint:(CGPoint)point isRightClick:(BOOL)isRightClick {
#if !TARGET_OS_TV
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->view == nil) {
            return;
        }
        CGFloat initialSize = isRightClick ? 20.0f : 16.0f;
        CGFloat finalScale = isRightClick ? 2.8f : 2.6f;

        UIView *ripple = [[UIView alloc] initWithFrame:CGRectMake(0, 0, initialSize, initialSize)];
        ripple.center = point;
        ripple.userInteractionEnabled = NO;
        ripple.layer.cornerRadius = initialSize / 2.0f;
        ripple.layer.borderWidth = isRightClick ? 2.2f : 1.8f;

        if (isRightClick) {
            UIColor *blue = [UIColor colorWithRed:0.04 green:0.52 blue:1.0 alpha:1.0];
            ripple.backgroundColor = [blue colorWithAlphaComponent:0.25];
            ripple.layer.borderColor = [blue colorWithAlphaComponent:0.9].CGColor;
        } else {
            ripple.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.22];
            ripple.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.8].CGColor;
        }

        [self->view addSubview:ripple];

        [UIView animateWithDuration:isRightClick ? 0.36 : 0.30
                              delay:0
                            options:UIViewAnimationOptionCurveEaseOut
                         animations:^{
            ripple.transform = CGAffineTransformMakeScale(finalScale, finalScale);
            ripple.alpha = 0.0f;
        } completion:^(BOOL finished) {
            [ripple removeFromSuperview];
        }];

        if (isRightClick) {
            UIImpactFeedbackGenerator *haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
            [haptic impactOccurred];
        }
    });
#endif
}

- (NSArray<UITouch *> *)activeTouchesFromEvent:(UIEvent *)event {
    NSMutableArray<UITouch *> *active = [NSMutableArray array];
    for (UITouch *t in [event allTouches]) {
        if (t.phase != UITouchPhaseEnded && t.phase != UITouchPhaseCancelled) {
            [active addObject:t];
        }
    }
    return active;
}

- (CGPoint)averagePointOfTouches:(NSArray<UITouch *> *)touches {
    if (touches.count == 0) {
        return CGPointZero;
    }
    CGFloat sumX = 0, sumY = 0;
    for (UITouch *t in touches) {
        CGPoint p = [t locationInView:view];
        sumX += p.x;
        sumY += p.y;
    }
    return CGPointMake(sumX / touches.count, sumY / touches.count);
}

- (void)cancelLongPressTimer {
    [longPressTimer invalidate];
    longPressTimer = nil;
}

- (void)sendRightClickAtPoint:(CGPoint)point {
    [view updateCursorLocation:point isMouse:NO];
    [self showRippleAtPoint:point isRightClick:YES];
    dispatch_async(inputQueue, ^{
        LiSendMouseButtonEvent(BUTTON_ACTION_PRESS, BUTTON_RIGHT);
        usleep(50 * 1000);
        LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_RIGHT);
    });
}

- (void)onLongPressStart:(NSTimer*)timer {
    longPressTimer = nil;
    if (peakTouchCount != 1 || isDragging) {
        return;
    }
    // Pure native macOS/iPadOS long-press right click without firing a stray left click first
    [view updateCursorLocation:primaryDownLocation isMouse:NO];
    [self showRippleAtPoint:primaryDownLocation isRightClick:YES];
    rightButtonHeld = YES;
    LiSendMouseButtonEvent(BUTTON_ACTION_PRESS, BUTTON_RIGHT);
}

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {
    NSArray<UITouch *> *activeTouches = [self activeTouchesFromEvent:event];
    NSUInteger activeCount = activeTouches.count;
    if (activeCount > peakTouchCount) {
        peakTouchCount = activeCount;
    }

    if (activeCount == 1 && peakTouchCount == 1) {
        UITouch* touch = activeTouches.firstObject;
        CGPoint touchLocation = [touch locationInView:view];

        // Ignore taps starting in the black letterbox/pillarbox area outside the video frame
        if (![self isPointInsideVideoRect:touchLocation]) {
            gestureStartedOutsideVideo = YES;
            primaryTouch = nil;
            return;
        }
        gestureStartedOutsideVideo = NO;

        // Keep double-tap deadzone so rapid double taps hit the exact same spot
        if (lastTouchUp != nil &&
            touch.timestamp - lastTouchUp.timestamp <= DOUBLE_TAP_DEAD_ZONE_DELAY &&
            sqrt(pow((touchLocation.x / view.bounds.size.width) - (lastTouchUpLocation.x / view.bounds.size.width), 2) +
                 pow((touchLocation.y / view.bounds.size.height) - (lastTouchUpLocation.y / view.bounds.size.height), 2)) <= DOUBLE_TAP_DEAD_ZONE_DELTA) {
            touchLocation = lastTouchUpLocation;
        }

        primaryTouch = touch;
        primaryDownLocation = touchLocation;
        isDragging = NO;
        rightButtonHeld = NO;
        twoFingerRightClickFired = NO;

        // Move cursor immediately, but wait to see if user taps, drags, long-presses, or adds a 2nd finger
        [view updateCursorLocation:touchLocation isMouse:NO];

        [self cancelLongPressTimer];
        longPressTimer = [NSTimer scheduledTimerWithTimeInterval:LONG_PRESS_ACTIVATION_DELAY
                                                          target:self
                                                        selector:@selector(onLongPressStart:)
                                                        userInfo:nil
                                                         repeats:NO];
    }
    else if (activeCount == 2 && peakTouchCount == 2) {
        [self cancelLongPressTimer];
        CGPoint pA = [activeTouches[0] locationInView:view];
        CGPoint pB = [activeTouches[1] locationInView:view];
        if (gestureStartedOutsideVideo || (![self isPointInsideVideoRect:pA] && ![self isPointInsideVideoRect:pB])) {
            gestureStartedOutsideVideo = YES;
            return;
        }

        // If the user was already dragging or holding right click, cleanly release it
        if (isDragging) {
            isDragging = NO;
            dispatch_async(inputQueue, ^{
                LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_LEFT);
            });
        }
        if (rightButtonHeld) {
            rightButtonHeld = NO;
            dispatch_async(inputQueue, ^{
                LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_RIGHT);
            });
        }

        // Determine exact right-click / scroll target point:
        // Prefer the first finger placed (primaryTouch, e.g. index finger aiming at target).
        // If both landed simultaneously, pick the leftmost finger (index finger for right-handed use)
        // instead of the midpoint between fingers.
        if (primaryTouch != nil && [activeTouches containsObject:primaryTouch]) {
            twoFingerTargetLocation = [primaryTouch locationInView:view];
        } else {
            UITouch *t0 = activeTouches[0];
            UITouch *t1 = activeTouches[1];
            CGPoint p0 = [t0 locationInView:view];
            CGPoint p1 = [t1 locationInView:view];
            if (p0.x <= p1.x) {
                primaryTouch = t0;
                twoFingerTargetLocation = p0;
            } else {
                primaryTouch = t1;
                twoFingerTargetLocation = p1;
            }
        }

        CGPoint avg = [self averagePointOfTouches:activeTouches];
        twoFingerStartAvg = avg;
        twoFingerLastAvg = avg;
        twoFingerMoved = NO;
        twoFingerRightClickFired = NO;
        accumScrollY = 0;
        accumScrollX = 0;
    }
    else if (activeCount >= 3) {
        // 3-finger gesture (keyboard toggle): cancel everything cleanly
        [self cancelLongPressTimer];
        if (isDragging) {
            isDragging = NO;
            dispatch_async(inputQueue, ^{
                LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_LEFT);
            });
        }
        if (rightButtonHeld) {
            rightButtonHeld = NO;
            dispatch_async(inputQueue, ^{
                LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_RIGHT);
            });
        }
    }
}

- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event {
    if (gestureStartedOutsideVideo) {
        return;
    }
    NSArray<UITouch *> *activeTouches = [self activeTouchesFromEvent:event];
    NSUInteger activeCount = activeTouches.count;

    if (activeCount == 1 && peakTouchCount == 1) {
        UITouch* touch = activeTouches.firstObject;
        CGPoint touchLocation = [touch locationInView:view];

        // Ignore taps starting in the black letterbox/pillarbox area outside the video frame
        if (![self isPointInsideVideoRect:touchLocation]) {
            gestureStartedOutsideVideo = YES;
            primaryTouch = nil;
            return;
        }
        gestureStartedOutsideVideo = NO;

        if (rightButtonHeld) {
            // Allow dragging through context menu after long-press right click
            [view updateCursorLocation:touchLocation isMouse:NO];
            return;
        }

        if (!isDragging && hypotf(touchLocation.x - primaryDownLocation.x, touchLocation.y - primaryDownLocation.y) >= SINGLE_TOUCH_DRAG_THRESHOLD) {
            [self cancelLongPressTimer];
            isDragging = YES;
            [self showRippleAtPoint:primaryDownLocation isRightClick:NO];
            // Press left button synchronously at exact down point before moving to current location
            [view updateCursorLocation:primaryDownLocation isMouse:NO];
            LiSendMouseButtonEvent(BUTTON_ACTION_PRESS, BUTTON_LEFT);
        }

        if (isDragging) {
            [view updateCursorLocation:touchLocation isMouse:NO];
        }
    }
    else if (activeCount == 2 && peakTouchCount == 2) {
        CGPoint avg = [self averagePointOfTouches:activeTouches];

        if (!twoFingerMoved && hypotf(avg.x - twoFingerStartAvg.x, avg.y - twoFingerStartAvg.y) >= TWO_FINGER_SCROLL_THRESHOLD) {
            twoFingerMoved = YES;
            // Anchor cursor at the primary finger's target window before scrolling
            [view updateCursorLocation:twoFingerTargetLocation isMouse:NO];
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
                LiSendHighResHScrollEvent(-scrollDeltaX);
            }
        }

        twoFingerLastAvg = avg;
    }
}

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    BOOL allEnded = ([[event allTouches] count] == [touches count]);

    if (gestureStartedOutsideVideo) {
        if (allEnded) {
            gestureStartedOutsideVideo = NO;
            primaryTouch = nil;
            peakTouchCount = 0;
            twoFingerMoved = NO;
            twoFingerRightClickFired = NO;
        }
        return;
    }

    // Hold-and-tap support: if primary finger stays held on target and the 2nd finger taps & lifts,
    // fire right-click immediately at the primary finger's exact coordinates.
    if (!allEnded && peakTouchCount == 2 && !twoFingerMoved && !twoFingerRightClickFired) {
        if (primaryTouch != nil && ![touches containsObject:primaryTouch]) {
            twoFingerRightClickFired = YES;
            [self sendRightClickAtPoint:twoFingerTargetLocation];
            return;
        }
    }

    if (allEnded) {
        [self cancelLongPressTimer];

        if (peakTouchCount == 1) {
            if (rightButtonHeld) {
                rightButtonHeld = NO;
                LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_RIGHT);
            } else if (isDragging) {
                isDragging = NO;
                LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_LEFT);
            } else {
                // Crisp single tap -> ripple + left click at exact tap point
                CGPoint tapPoint = primaryDownLocation;
                [view updateCursorLocation:tapPoint isMouse:NO];
                [self showRippleAtPoint:tapPoint isRightClick:NO];
                dispatch_async(inputQueue, ^{
                    LiSendMouseButtonEvent(BUTTON_ACTION_PRESS, BUTTON_LEFT);
                    usleep(35 * 1000);
                    LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_LEFT);
                });

                lastTouchUp = [touches anyObject];
                lastTouchUpLocation = tapPoint;
            }
        }
        else if (peakTouchCount == 2 && !twoFingerMoved && !twoFingerRightClickFired) {
            // Simultaneous 2-finger tap -> right click at primary (index) finger position
            twoFingerRightClickFired = YES;
            [self sendRightClickAtPoint:twoFingerTargetLocation];
        }
        else {
            if (isDragging) {
                isDragging = NO;
                dispatch_async(inputQueue, ^{
                    LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_LEFT);
                });
            }
            if (rightButtonHeld) {
                rightButtonHeld = NO;
                dispatch_async(inputQueue, ^{
                    LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_RIGHT);
                });
            }
        }

        primaryTouch = nil;
        peakTouchCount = 0;
        twoFingerMoved = NO;
        twoFingerRightClickFired = NO;
        accumScrollY = 0;
        accumScrollX = 0;
    }
}

- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event {
    [self cancelLongPressTimer];
    if (isDragging) {
        isDragging = NO;
        dispatch_async(inputQueue, ^{
            LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_LEFT);
        });
    }
    if (rightButtonHeld) {
        rightButtonHeld = NO;
        dispatch_async(inputQueue, ^{
            LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_RIGHT);
        });
    }
    primaryTouch = nil;
    peakTouchCount = 0;
    gestureStartedOutsideVideo = NO;
    twoFingerMoved = NO;
    twoFingerRightClickFired = NO;
    accumScrollY = 0;
    accumScrollX = 0;
}

@end
