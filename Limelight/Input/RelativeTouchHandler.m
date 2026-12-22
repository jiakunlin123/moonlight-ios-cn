//
//  RelativeTouchHandler.m
//  Moonlight
//
//  Created by Cameron Gutman on 11/1/20.
//  Copyright © 2020 Moonlight Game Streaming Project. All rights reserved.
//

#import "RelativeTouchHandler.h"

#include <Limelight.h>

static const int REFERENCE_WIDTH = 1280;
static const int REFERENCE_HEIGHT = 720;

@implementation RelativeTouchHandler {
    CGPoint touchLocation, originalLocation;
    BOOL touchMoved;
    BOOL isDragging;
    NSTimer* dragTimer;
    NSUInteger peakTouchCount;
    CGFloat accumDeltaX;
    CGFloat accumDeltaY;
    NSTimeInterval lastMouseActivityTime;
    NSTimeInterval lastSingleTapUpTime;
    dispatch_queue_t clickQueue;
    
#if TARGET_OS_TV
    UIGestureRecognizer* remotePressRecognizer;
    UIGestureRecognizer* remoteLongPressRecognizer;
#endif
    
    UIView* view;
}

- (id)initWithView:(StreamView*)view {
    self = [self init];
    self->view = view;
    self->clickQueue = dispatch_queue_create("com.nnremote.relative.click", DISPATCH_QUEUE_SERIAL);
    
#if TARGET_OS_TV
    remotePressRecognizer = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(remoteButtonPressed:)];
    remotePressRecognizer.allowedPressTypes = @[@(UIPressTypeSelect)];
    
    remoteLongPressRecognizer = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(remoteButtonLongPressed:)];
    remoteLongPressRecognizer.allowedPressTypes = @[@(UIPressTypeSelect)];
    
    [self->view addGestureRecognizer:remotePressRecognizer];
    [self->view addGestureRecognizer:remoteLongPressRecognizer];
#endif
    
    return self;
}

- (BOOL)isConfirmedMove:(CGPoint)currentPoint from:(CGPoint)originalPoint {
    // Movements of greater than 5 pixels are considered confirmed
    return hypotf(originalPoint.x - currentPoint.x, originalPoint.y - currentPoint.y) >= 5;
}

- (void)onDragStart:(NSTimer*)timer {
    dragTimer = nil;
    if (!touchMoved && !isDragging && peakTouchCount == 1){
        isDragging = true;
        dispatch_async(clickQueue, ^{
            LiSendMouseButtonEvent(BUTTON_ACTION_PRESS, BUTTON_LEFT);
        });
    }
}

- (float)mouseSensitivity {
    float val = [[NSUserDefaults standardUserDefaults] floatForKey:@"MLMouseSensitivity"];
    return (val >= 0.5f && val <= 3.0f) ? val : 1.0f;
}

- (float)scrollSensitivity {
    float val = [[NSUserDefaults standardUserDefaults] floatForKey:@"MLScrollSensitivity"];
    return (val >= 0.5f && val <= 3.0f) ? val : 1.0f;
}

- (void)wakeCursorIfIdle {
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (now - lastMouseActivityTime >= 1.5) {
        lastMouseActivityTime = now;
        // Cross-frame nudge (+8px then -8px after 20ms) breaks macOS hiddenUntilMouseMoves debounce
        dispatch_async(clickQueue, ^{
            LiSendMouseMoveEvent(8, 0);
            usleep(20 * 1000);
            LiSendMouseMoveEvent(-8, 0);
        });
    }
}

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {
    touchMoved = false;
    accumDeltaX = 0;
    accumDeltaY = 0;
    NSUInteger count = [[event allTouches] count];
    if (count > peakTouchCount) {
        peakTouchCount = count;
    }
    if (count == 1) {
        peakTouchCount = 1;
        [self wakeCursorIfIdle];
        UITouch *touch = [[event allTouches] anyObject];
        originalLocation = touchLocation = [touch locationInView:view];
        [dragTimer invalidate];
        dragTimer = nil;

        NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
        if (!isDragging && (now - lastSingleTapUpTime) <= 0.32) {
            // Double-tap-and-hold drag: immediately hold left button on the 2nd touch down
            lastSingleTapUpTime = 0;
            isDragging = true;
            dispatch_async(clickQueue, ^{
                LiSendMouseButtonEvent(BUTTON_ACTION_PRESS, BUTTON_LEFT);
            });
        } else if (!isDragging) {
            // Shortened single-finger long-press drag delay (0.35s)
            dragTimer = [NSTimer scheduledTimerWithTimeInterval:0.350
                                                     target:self
                                                   selector:@selector(onDragStart:)
                                                   userInfo:nil
                                                    repeats:NO];
        }
    }
    else if (count == 2) {
        [dragTimer invalidate];
        dragTimer = nil;
        if (isDragging) {
            isDragging = false;
            dispatch_async(clickQueue, ^{
                LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_LEFT);
            });
        }
        CGPoint firstLocation = [[[[event allTouches] allObjects] objectAtIndex:0] locationInView:view];
        CGPoint secondLocation = [[[[event allTouches] allObjects] objectAtIndex:1] locationInView:view];
        
        originalLocation = touchLocation = CGPointMake((firstLocation.x + secondLocation.x) / 2, (firstLocation.y + secondLocation.y) / 2);
    }
    else if (count >= 3) {
        [dragTimer invalidate];
        dragTimer = nil;
        if (isDragging) {
            isDragging = false;
            dispatch_async(clickQueue, ^{
                LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_LEFT);
            });
        }
    }
}

- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event {
    if ([[event allTouches] count] == 1) {
        UITouch *touch = [[event allTouches] anyObject];
        CGPoint currentLocation = [touch locationInView:view];
        
        if (touchLocation.x != currentLocation.x ||
            touchLocation.y != currentLocation.y)
        {
            float sensitivity = [self mouseSensitivity];
            accumDeltaX += (currentLocation.x - touchLocation.x) * (REFERENCE_WIDTH / view.bounds.size.width) * sensitivity;
            accumDeltaY += (currentLocation.y - touchLocation.y) * (REFERENCE_HEIGHT / view.bounds.size.height) * sensitivity;
            int deltaX = (int)accumDeltaX;
            int deltaY = (int)accumDeltaY;
            
            if (deltaX != 0 || deltaY != 0) {
                accumDeltaX -= deltaX;
                accumDeltaY -= deltaY;
                LiSendMouseMoveEvent(deltaX, deltaY);
                lastMouseActivityTime = [NSDate timeIntervalSinceReferenceDate];
                touchLocation = currentLocation;
                
                // If we've moved far enough to confirm this wasn't just human/machine error,
                // mark it as such.
                if ([self isConfirmedMove:touchLocation from:originalLocation]) {
                    touchMoved = true;
                }
            }
        }
    } else if ([[event allTouches] count] == 2) {
        CGPoint firstLocation = [[[[event allTouches] allObjects] objectAtIndex:0] locationInView:view];
        CGPoint secondLocation = [[[[event allTouches] allObjects] objectAtIndex:1] locationInView:view];
        
        CGPoint avgLocation = CGPointMake((firstLocation.x + secondLocation.x) / 2, (firstLocation.y + secondLocation.y) / 2);
        if (touchLocation.y != avgLocation.y) {
            float scrollSens = [self scrollSensitivity];
            LiSendHighResScrollEvent((short)((avgLocation.y - touchLocation.y) * 10.0f * scrollSens));
            lastMouseActivityTime = [NSDate timeIntervalSinceReferenceDate];
        }

        // If we've moved far enough to confirm this wasn't just human/machine error,
        // mark it as such.
        if ([self isConfirmedMove:firstLocation from:originalLocation]) {
            touchMoved = true;
        }
        
        touchLocation = avgLocation;
    }
}

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    [dragTimer invalidate];
    dragTimer = nil;
    if (isDragging) {
        isDragging = false;
        dispatch_async(clickQueue, ^{
            LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_LEFT);
        });
    } else if (!touchMoved) {
        if (peakTouchCount == 2) {
            lastSingleTapUpTime = 0;
            dispatch_async(clickQueue, ^{
                Log(LOG_D, @"Sending right mouse button press");
                
                LiSendMouseButtonEvent(BUTTON_ACTION_PRESS, BUTTON_RIGHT);
                usleep(60 * 1000);
                LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_RIGHT);
            });
        } else if (peakTouchCount == 1) {
            lastSingleTapUpTime = [NSDate timeIntervalSinceReferenceDate];
            dispatch_async(clickQueue, ^{
                Log(LOG_D, @"Sending left mouse button press");
                
                LiSendMouseButtonEvent(BUTTON_ACTION_PRESS, BUTTON_LEFT);
                usleep(35 * 1000);
                LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_LEFT);
            });
        }
    }
    if ([[event allTouches] count] == [touches count]) {
        peakTouchCount = 0;
    }
    
    // We we're moving from 2+ touches to 1. Synchronize the current position
    // of the active finger so we don't jump unexpectedly on the next touchesMoved
    // callback when finger 1 switches on us.
    if ([[event allTouches] count] - [touches count] == 1) {
        NSMutableSet *activeSet = [[NSMutableSet alloc] initWithCapacity:[[event allTouches] count]];
        [activeSet unionSet:[event allTouches]];
        [activeSet minusSet:touches];
        touchLocation = [[activeSet anyObject] locationInView:view];
        
        // Mark this touch as moved so we don't send a left mouse click if the user
        // right clicks without moving their other finger.
        touchMoved = true;
    }
}

- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event {
    [dragTimer invalidate];
    dragTimer = nil;
    if (isDragging) {
        isDragging = false;
        LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_LEFT);
    }
    peakTouchCount = 0;
}

#if TARGET_OS_TV
- (void)remoteButtonPressed:(id)sender {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        Log(LOG_D, @"Sending left mouse button press");
        
        // Mark this as touchMoved to avoid a duplicate press on touch up
        self->touchMoved = true;
        
        LiSendMouseButtonEvent(BUTTON_ACTION_PRESS, BUTTON_LEFT);
        
        // Wait 100 ms to simulate a real button press
        usleep(100 * 1000);
            
        LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_LEFT);
    });
}
- (void)remoteButtonLongPressed:(id)sender {
    Log(LOG_D, @"Holding left mouse button");
    
    isDragging = true;
    LiSendMouseButtonEvent(BUTTON_ACTION_PRESS, BUTTON_LEFT);
}
#endif

@end
