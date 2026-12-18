//
//  UIKitHooks.m
//  LiveContainer
//
//  Created by Duy Tran on 25/6/26.
//
@import ObjectiveC;
#import "utils.h"
#import <objc/runtime.h>
#import "UIKitPrivate+MultitaskSupport.h"

static BOOL LCHasRemoteSheetProviderSelector;

// SlidePort 2026-12-19. Mark the individual host, never the application
// or its shared window. PiP and system sheets have different hosts.
static char SPWindowInsetsKey;

void SPEnableWindowInsets(UIView *host, BOOL enabled) {
    if (!host) return;
    objc_setAssociatedObject(host, &SPWindowInsetsKey, enabled ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

BOOL SPUseWindowInsets(UIView *host, UIMutableApplicationSceneSettings *settings) {
    if (!host || !settings || !objc_getAssociatedObject(host, &SPWindowInsetsKey)) return NO;
    UIWindow *window = host.window;
    if (!window || CGRectIsEmpty(window.bounds)) return NO;
    // UIKit supplies oriented points, including Display Zoom. The guest has
    // the exact window size at scale 1. Never rotate or scale these twice.
    UIEdgeInsets edges = window.safeAreaInsets;
    UIInterfaceOrientation orientation = window.windowScene.interfaceOrientation;
    if (orientation == UIInterfaceOrientationUnknown) orientation = settings.interfaceOrientation;
    if ([settings respondsToSelector:@selector(setPeripheryInsets:)]) settings.peripheryInsets = edges;
    if (@available(iOS 19.0, *)) {
        if ([settings respondsToSelector:@selector(setSafeAreaEdgeInsets:)]) settings.safeAreaEdgeInsets = edges;
    }
    if (orientation == UIInterfaceOrientationLandscapeLeft) {
        if ([settings respondsToSelector:@selector(setSafeAreaInsetsLandscapeLeft:)]) settings.safeAreaInsetsLandscapeLeft = edges;
    } else if (orientation == UIInterfaceOrientationLandscapeRight) {
        if ([settings respondsToSelector:@selector(setSafeAreaInsetsLandscapeRight:)]) settings.safeAreaInsetsLandscapeRight = edges;
    } else if (orientation == UIInterfaceOrientationPortraitUpsideDown) {
        if ([settings respondsToSelector:@selector(setSafeAreaInsetsPortraitUpsideDown:)]) settings.safeAreaInsetsPortraitUpsideDown = edges;
    } else {
        settings.safeAreaInsetsPortrait = edges;
    }
    return YES;
}

UIEdgeInsets LCUIEdgeInsetsRotateToOrientation(UIEdgeInsets insets, UIInterfaceOrientation orientation) {
    switch(orientation) {
        case UIInterfaceOrientationLandscapeLeft:
            return UIEdgeInsetsMake(insets.left, 0, insets.right, insets.bottom);
        case UIInterfaceOrientationLandscapeRight:
            return UIEdgeInsetsMake(insets.left, insets.bottom, insets.right, 0);
        default:
            return insets;
    }
}

// Fix _UIPrototypingMenuSlider not continually updating its value on iOS 17+
API_AVAILABLE(ios(17.0))
@implementation _UIFluidSliderInteraction(Hook)
- (NSInteger)_state {
    return 2;
}
@end

@interface FBScene(hooks)
- (void)hook__performUpdateWithoutActivation:(void (^)(UIMutableApplicationSceneSettings *settings, FBSSceneTransitionContext *context))updateBlock;
@end

/// Hook to fix safe area scaling and orientation. We use superview's safeAreaInsets because self one tends to bug out with certain scaling, and also allows us to customize safe area while in PiP mode later on.
/// This hook applies across 18.0-27.0. 17.4+ is uncertain.
API_AVAILABLE(ios(17.0))
void hook_FBScene_performUpdateWithoutActivation(FBScene* self, SEL _cmd, void (^updateBlock)(UIMutableApplicationSceneSettings *, FBSSceneTransitionContext *)) {
    // We don't wanna mess up system extensions on iOS 26+
    if(LCHasRemoteSheetProviderSelector && self.ui_viewServiceComponent) {
        [self hook__performUpdateWithoutActivation:updateBlock];
        return;
    }
    
    _UISceneHostingController *controller = self.delegate;
    _UISceneHostingView *view = controller.sceneView;
    id wrappedBlock = ^(UIMutableApplicationSceneSettings *settings, FBSSceneTransitionContext *context) {
        updateBlock(settings, context);
        if (SPUseWindowInsets(view.superview, settings)) return;
        CGAffineTransform transform = view.transform;
        UIEdgeInsets orig = view.superview.safeAreaInsets;
        if(LCHasRemoteSheetProviderSelector && UIInterfaceOrientationIsLandscape(settings.interfaceOrientation)) {
            // apps with glass has an extra top safe area space, so clear it (will it cause inconsistencies?)
            orig.top = 0;
        }
        UIEdgeInsets insets = UIEdgeInsetsMake(orig.top / transform.d, orig.left / transform.a, orig.bottom / transform.d, orig.right / transform.a);
        if(@available(iOS 19.0, *)) {
            settings.safeAreaEdgeInsets = insets;
            // fix orientation
            settings.safeAreaInsetsPortrait = LCUIEdgeInsetsRotateToOrientation(insets, settings.interfaceOrientation);
        } else {
            settings.safeAreaInsetsPortrait = insets;
        }
    };
    [self hook__performUpdateWithoutActivation:wrappedBlock];
}

void UIKitFixesInit(void) {
    if (@available(iOS 17.0, *)) {
        Class FBSceneClass = PrivClass(FBScene);
        LCHasRemoteSheetProviderSelector = [FBSceneClass instancesRespondToSelector:@selector(ui_viewServiceComponent)];
        class_addMethod(FBSceneClass, @selector(hook__performUpdateWithoutActivation:), (IMP)hook_FBScene_performUpdateWithoutActivation, "v@:@");
        swizzle(FBSceneClass, @selector(_performUpdateWithoutActivation:), @selector(hook__performUpdateWithoutActivation:));
    }
}
