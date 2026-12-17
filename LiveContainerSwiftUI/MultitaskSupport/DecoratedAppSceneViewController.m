// SlidePort modification, 2026-12-17. See SLIDEPORT.md.
#import "DecoratedAppSceneViewController.h"
#import "ResizeHandleView.h"
#import "LiveContainerSwiftUI-Swift.h"
#import "AppSceneViewController.h"
#import "UIKitPrivate+MultitaskSupport.h"
#import "PiPManager.h"
#import "VirtualWindowsHostView.h"
#import "../../LiveContainer/Localization.h"
#import "utils.h"

@interface DecoratedAppSceneViewController()
@property(nonatomic) NSArray* activatedVerticalConstraints;
@property(nonatomic) NSString* dataUUID;
@property(nonatomic) int pid;
@property(nonatomic,strong) UIButton *spDot;
@property(nonatomic,strong) UIControl *spMenu;
@property(nonatomic) CGPoint spOrigin;
@property(nonatomic) BOOL spDragging;
@property(nonatomic) CGRect originalFrame;
@property(nonatomic) UIBarButtonItem *maximizeButton;
@property(nonatomic) bool isAppTerminationRequested;
@property(nonatomic) CGFloat spAppliedTopReserve;
@end

@implementation DecoratedAppSceneViewController
- (instancetype)initWindowName:(NSString*)windowName bundleId:(NSString*)bundleId dataUUID:(NSString*)dataUUID rootVC:(UIViewController*)rootVC {
    self = [super initWithNibName:nil bundle:nil];
    self.view = [[UIStackView alloc] initWithFrame:self.view.frame];
    [MultitaskDockManager.shared.windowHostingView addSubview:self.view];
    [rootVC addChildViewController:self];
    
    _dataUUID = dataUUID;
    _scaleRatio = 1.0;
    _isMaximized = YES;
    _appSceneVC = [[AppSceneViewController alloc] initWithBundleId:bundleId dataUUID:dataUUID delegate:self];
    self.title = windowName;
    self.view.frame = self.view.superview.bounds;
    [self setupDecoratedView];
    
    [MultitaskDockManager.shared addRunningApp:windowName appUUID:dataUUID view:self.view];
    
    // SlidePort 2026-12-18. Independent draggable control inside each guest.
    UIButton *dot = [UIButton buttonWithType:UIButtonTypeCustom];
    self.spDot = dot;
    dot.bounds = CGRectMake(0, 0, 54, 54);
    dot.layer.cornerRadius = 17;
    dot.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.80];
    dot.layer.shadowOpacity = 0.25;
    dot.layer.shadowRadius = 4;
    dot.layer.shadowOffset = CGSizeMake(0, 2);
    dot.accessibilityLabel = @"SlidePort 多工選單";
    dot.accessibilityHint = @"輕點開啟，拖移更改位置";
    for (NSInteger i = 0; i < 3; i++) {
        CGFloat inset = 6 + 4 * i;
        UIView *circle = [[UIView alloc] initWithFrame:CGRectInset(dot.bounds, inset, inset)];
        circle.layer.cornerRadius = 27 - inset;
        circle.backgroundColor = [UIColor colorWithWhite:1 alpha:i == 2 ? 1 : 0.32];
        circle.userInteractionEnabled = NO;
        [dot addSubview:circle];
    }
    [self.view addSubview:dot];
    [dot addTarget:self action:@selector(spOpenMenu) forControlEvents:UIControlEventTouchUpInside];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(spDrag:)];
    pan.maximumNumberOfTouches = 1;
    pan.cancelsTouchesInView = YES;
    [dot addGestureRecognizer:pan];
    [self spPositionDot];
    return self;
}

- (CGRect)spLimits {
    CGRect rect = UIEdgeInsetsInsetRect(self.view.bounds, self.view.safeAreaInsets);
    return CGRectMake(CGRectGetMinX(rect)+33, CGRectGetMinY(rect)+33,
                      MAX(0, rect.size.width-66), MAX(0, rect.size.height-66));
}

- (void)spPositionDot {
    if (!self.spDot || self.spDragging) return;
    CGRect rect = [self spLimits];
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    CGFloat y = [prefs objectForKey:@"SPDotY"] ? [prefs doubleForKey:@"SPDotY"] : 0.46;
    self.spDot.center = CGPointMake([prefs boolForKey:@"SPDotLeft"] ? CGRectGetMinX(rect) : CGRectGetMaxX(rect),
                                   CGRectGetMinY(rect) + MIN(1, MAX(0, y))*rect.size.height);
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self spPositionDot];
}

/// 全螢幕時預留頂部（動態島/瀏海）高度，App 畫面從動態島下方開始，避免頂部按鈕被蓋住或點不到。
/// 可用 defaults write SPReserveTopInset -bool NO 關閉。橫向時頂部本來就是 0。
- (CGFloat)spTopReserve {
    if([NSUserDefaults.standardUserDefaults objectForKey:@"SPReserveTopInset"] &&
       ![NSUserDefaults.standardUserDefaults boolForKey:@"SPReserveTopInset"]) return 0;
    if(!(_isMaximized && self.navigationBar.hidden)) return 0;
    return self.view.window.safeAreaInsets.top;
}

- (void)viewSafeAreaInsetsDidChange {
    [super viewSafeAreaInsetsDidChange];
    if(fabs([self spTopReserve] - _spAppliedTopReserve) > 0.5) {
        [self updateVerticalConstraints];
    }
}

- (void)spDrag:(UIPanGestureRecognizer *)pan {
    if (pan.state == UIGestureRecognizerStateBegan) {
        self.spDragging = YES;
        [self.spDot.layer removeAllAnimations];
        self.spOrigin = self.spDot.center;
    }
    CGRect rect = [self spLimits];
    CGPoint d = [pan translationInView:self.view];
    CGPoint p = CGPointMake(MIN(CGRectGetMaxX(rect), MAX(CGRectGetMinX(rect), self.spOrigin.x+d.x)),
                            MIN(CGRectGetMaxY(rect), MAX(CGRectGetMinY(rect), self.spOrigin.y+d.y)));
    self.spDot.center = p;
    if (pan.state == UIGestureRecognizerStateChanged || pan.state == UIGestureRecognizerStateBegan) return;
    self.spDragging = NO;
    if (pan.state == UIGestureRecognizerStateEnded) {
        NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
        [prefs setBool:p.x < CGRectGetMidX(rect) forKey:@"SPDotLeft"];
        [prefs setDouble:(p.y-CGRectGetMinY(rect))/MAX(1,rect.size.height) forKey:@"SPDotY"];
        for (UIView *page in self.view.superview.subviews) {
            if (page != self.view) [page setNeedsLayout];
        }
    }
    [UIView animateWithDuration:UIAccessibilityIsReduceMotionEnabled() ? 0 : 0.18 delay:0
                        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                     animations:^{ [self spPositionDot]; } completion:nil];
}

- (void)spOpenMenu {
    if (self.spMenu || self.spDragging || self.presentedViewController) return;
    UIControl *overlay = [[UIControl alloc] init];
    self.spMenu = overlay;
    overlay.translatesAutoresizingMaskIntoConstraints = NO;
    overlay.backgroundColor = [UIColor colorWithWhite:0 alpha:0.25];
    overlay.accessibilityViewIsModal = YES;
    [overlay addTarget:self action:@selector(spDismissMenu) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:overlay];
    UIStackView *panel = [[UIStackView alloc] init];
    panel.translatesAutoresizingMaskIntoConstraints = NO;
    panel.axis = UILayoutConstraintAxisVertical;
    panel.distribution = UIStackViewDistributionFillEqually;
    panel.backgroundColor = [UIColor colorWithWhite:0.09 alpha:0.96];
    panel.layer.cornerRadius = 23;
    panel.clipsToBounds = YES;
    [overlay addSubview:panel];
    NSArray<NSString *> *titles = @[@"上一個 App", @"下一個 App", @"回到列表", @"關閉目前 App", @"取消"];
    NSArray<NSString *> *icons = @[@"chevron.up", @"chevron.down", @"square.grid.2x2", @"xmark.circle", @"chevron.backward"];
    for (NSInteger i=0; i<titles.count; i++) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.tag = i;
        button.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightMedium];
        button.tintColor = i == 3 ? UIColor.systemRedColor : UIColor.whiteColor;
        [button setTitleColor:button.tintColor forState:UIControlStateNormal];
        [button setTitle:[@"  " stringByAppendingString:titles[i]] forState:UIControlStateNormal];
        [button setImage:[UIImage systemImageNamed:icons[i]] forState:UIControlStateNormal];
        [button addTarget:self action:@selector(spChoose:) forControlEvents:UIControlEventTouchUpInside];
        [panel addArrangedSubview:button];
    }
    UILayoutGuide *guide = overlay.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [overlay.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [overlay.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [overlay.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [overlay.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [panel.centerXAnchor constraintEqualToAnchor:guide.centerXAnchor],
        [panel.centerYAnchor constraintEqualToAnchor:guide.centerYAnchor],
        [panel.widthAnchor constraintEqualToConstant:224],
        [panel.heightAnchor constraintEqualToConstant:250]
    ]];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, panel.arrangedSubviews.firstObject);
}

- (void)spDismissMenu {
    [self.spMenu removeFromSuperview];
    self.spMenu = nil;
}

- (void)spChoose:(UIButton *)button {
    NSInteger choice = button.tag;
    [self spDismissMenu];
    if (choice == 4) return;
    if (choice == 2) {
        [self minimizeWindow];
        return;
    }
    if (choice < 2) {
        if ([MultitaskDockManager.shared spSwitchFrom:self.view step:(choice == 0 ? -1 : 1)]) return;
        UIAlertController *notice = [UIAlertController alertControllerWithTitle:@"目前沒有其他可切換的 App" message:@"回到列表，再用多工模式開啟另一個共享 App。這個 App 會保留在列表中。" preferredStyle:UIAlertControllerStyleAlert];
        __weak typeof(self) weakOwner = self;
        [notice addAction:[UIAlertAction actionWithTitle:@"回到列表" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [weakOwner minimizeWindow]; }]];
        [notice addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:notice animated:YES completion:nil];
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:self.title message:@"關閉這個 App？尚未儲存的內容可能遺失。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"關閉" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) { [weakSelf closeWindow]; }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)setupDecoratedView {
    CGFloat navBarHeight = 44;
    BOOL isLandscape = UIInterfaceOrientationIsLandscape(UIApp.statusBarOrientation);
    CGRect frame = CGRectMake(0, 0, isLandscape ? 480 : 320, (isLandscape ? 320 : 480) + navBarHeight);
    CGPoint rootViewCenter = self.view.superview.center;
    frame.origin = CGPointMake(rootViewCenter.x - frame.size.width / 2, rootViewCenter.y - frame.size.height / 2);
    
    if(_isMaximized) {
        CGRect maxFrame = UIEdgeInsetsInsetRect(self.view.window.frame, self.view.window.safeAreaInsets);
        // save origin as normalized coordinates
        frame.origin.x /= maxFrame.size.width;
        frame.origin.y /= maxFrame.size.height;
        self.originalFrame = frame;
    } else {
        self.view.frame = frame;
    }
    
    // Navigation bar
    UINavigationBar *navigationBar = [[UINavigationBar alloc] initWithFrame:CGRectMake(0, 0, self.view.frame.size.width, navBarHeight)];
    navigationBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    UINavigationItem *navigationItem = [[UINavigationItem alloc] initWithTitle:self.title];
    navigationBar.items = @[navigationItem];
    
    self.view.axis = UILayoutConstraintAxisVertical;
    self.view.backgroundColor = UIColor.blackColor;
    self.view.layer.cornerRadius = 0;
    self.view.layer.masksToBounds = YES;

    self.navigationBar = navigationBar;
    self.navigationItem = navigationBar.items.firstObject;
    if (!self.navigationBar.superview) {
        [self.view addArrangedSubview:self.navigationBar];
    }
    
    CGRect contentFrame = CGRectMake(0, 0, self.view.frame.size.width, self.view.frame.size.height - navBarHeight);
    UIView *fixedPositionContentView = [[UIView alloc] initWithFrame:contentFrame];
    self.contentView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    if([NSUserDefaults.lcSharedDefaults boolForKey:@"LCMultitaskBottomWindowBar"]) {
        [self.view insertArrangedSubview:fixedPositionContentView atIndex:0];
    } else {
        [self.view addArrangedSubview:fixedPositionContentView];
    }
    [self.view sendSubviewToBack:fixedPositionContentView];
    
    self.contentView = [[UIView alloc] initWithFrame:contentFrame];
    self.contentView.layer.anchorPoint = self.contentView.layer.position = CGPointMake(0, 0);
    self.contentView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [fixedPositionContentView addSubview:self.contentView];
    
    self.view.layer.borderWidth = _isMaximized ? 0.0 : 1.0;
    self.view.layer.borderColor = UIColor.secondarySystemBackgroundColor.CGColor;
    
    [self addChildViewController:_appSceneVC];
    [self.view insertSubview:_appSceneVC.view atIndex:0];
    _appSceneVC.view.translatesAutoresizingMaskIntoConstraints = NO;
    
    [self updateVerticalConstraints];
    [NSLayoutConstraint activateConstraints:@[
        [_appSceneVC.view.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_appSceneVC.view.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor]
    ]];
    
    
}

- (void)closeWindow {
    _isAppTerminationRequested = true;
    if([_appSceneVC isAppRunning]) {
        [_appSceneVC terminate];
    } else {
        [self appSceneVCAppDidExit:self.appSceneVC];
    }
}

- (void)minimizeWindow {
    self.view.hidden = YES;
    self.view.transform = CGAffineTransformIdentity;
}

- (void)minimizeWindowPiP {
    [UIView animateWithDuration:0.3 delay:0 options:UIViewAnimationOptionCurveEaseInOut animations:^{
        self.view.alpha = 0;
    } completion:^(BOOL finished) {
        self.view.hidden = YES;
    }];
}

- (void)unminimizeWindowPiP {
    [UIView animateWithDuration:0.3 delay:0 options:UIViewAnimationOptionCurveEaseInOut animations:^{
        self.view.hidden = NO;
        self.view.alpha = 1;
    } completion:nil];
}

- (void)appSceneVCAppDidExit:(AppSceneViewController*)vc {
    BOOL skipTerminationScreen = YES;
    BOOL isManual = _isAppTerminationRequested;
    if(isManual || skipTerminationScreen) {
        
        MultitaskDockManager *dock = [MultitaskDockManager shared];
        [dock removeRunningApp:self.dataUUID];
        
        self.view.layer.masksToBounds = NO;
        [UIView transitionWithView:self.view duration:0.4 options:UIViewAnimationOptionTransitionCurlUp animations:^{
            self.view.hidden = YES;
        } completion:^(BOOL b){
            [self.view removeFromSuperview];
        }];
        
        if(skipTerminationScreen) {
            [MultitaskRelaunchManager scheduleRelaunchIfNeededWithBundleId:self.appSceneVC.bundleId dataUUID:self.dataUUID isManualTermination:isManual];
        }
    } else {
        UILabel *label = [[UILabel alloc] initWithFrame:self.view.bounds];
        label.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        label.lineBreakMode = NSLineBreakByWordWrapping;
        label.numberOfLines = 0;
        label.text = NSLocalizedString(@"lc.multitaskAppWindow.appTerminated", @"");
        label.textAlignment = NSTextAlignmentCenter;
        [self.view insertSubview:label atIndex:0];
    }
}

- (void)appSceneVC:(AppSceneViewController*)vc didInitializeWithError:(NSError *)error {
    dispatch_async(dispatch_get_main_queue(), ^{
        if(error) {
            [vc appTerminationCleanUp];
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"lc.common.error".loc message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"lc.common.ok".loc style:UIAlertActionStyleCancel handler:nil]];
            [alert addAction:[UIAlertAction actionWithTitle:@"lc.common.copy".loc style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
                UIPasteboard.generalPasteboard.string = error.localizedDescription;
            }]];
            [self presentViewController:alert animated:YES completion:nil];
        } else {
            self.pid = vc.pid;
            [self updateOriginalFrame];
            if (self.pidAvailableHandler) {
                self.pidAvailableHandler(@(self.pid), nil);
            }
        }
    });
}

- (void)appSceneVCWillActivateScene:(AppSceneViewController *)vc {
    // Set up initial settings such as frame, safe area, etc
    [self appSceneVC:vc didUpdateFromSettings:vc.presenter.scene.settings.mutableCopy transitionContext:nil lifecycleActionType:0];
}

- (void)appSceneVC:(AppSceneViewController*)vc didUpdateFromSettings:(UIMutableApplicationSceneSettings *)baseSettings transitionContext:(id)newContext lifecycleActionType:(uint32_t)actionType {
    [self.appSceneVC updateSettingsWithBlock:^(UIMutableApplicationSceneSettings *settings) {
        settings.userInterfaceStyle = baseSettings.userInterfaceStyle;
        settings.interfaceOrientation = baseSettings.interfaceOrientation;
        settings.deviceOrientation = baseSettings.deviceOrientation;
        settings.foreground = YES;
        
        if(self.isMaximized) {
            [self updateMaximizedFrameWithSettings:settings];
        } else {
            [self updateWindowedFrameWithSettings:settings];
        }
        CGRect newFrame = CGRectMake(0, 0, self.view.bounds.size.width, self.view.bounds.size.height - [self spTopReserve] - (self.navigationBar.hidden ? 0 : self.navigationBar.frame.size.height/self.scaleRatio));
        
        if(UIInterfaceOrientationIsLandscape(baseSettings.interfaceOrientation)) {
            settings.frame = CGRectMake(0, 0, newFrame.size.height, newFrame.size.width);
        } else {
            settings.frame = CGRectMake(0, 0, newFrame.size.width, newFrame.size.height);
        }
    }];
}

- (void)updateVerticalConstraints {
    [self.view layoutIfNeeded];
    [UIView animateWithDuration:0.3 animations:^{
        BOOL bottomWindowBar = [NSUserDefaults.lcSharedDefaults boolForKey:@"LCMultitaskBottomWindowBar"];
        BOOL hideWindowBar = YES;
        CGFloat navBarHeight = hideWindowBar ? 0 : 44;
        CGFloat topReserve = [self spTopReserve];
        self->_spAppliedTopReserve = topReserve;
        self.navigationBar.alpha = hideWindowBar ? 0 : 1;
        self.navigationBar.hidden = hideWindowBar;
        
        // Update safe area insets
        if(self.isMaximized) {
            self.appSceneVC.shouldSkipDebounceOnce = YES;
            __weak typeof(self) weakSelf = self;
            [self.appSceneVC updateSettingsWithBlock:^(UIMutableApplicationSceneSettings *settings) {
                [weakSelf updateMaximizedFrameWithSettings:settings];
            }];
        }
        
        [NSLayoutConstraint deactivateConstraints:self.activatedVerticalConstraints];
        if(bottomWindowBar) {
            self.activatedVerticalConstraints = @[
                [self.appSceneVC.view.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:topReserve],
                [self.appSceneVC.view.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-navBarHeight],
                [self.navigationBar.heightAnchor constraintEqualToConstant:navBarHeight]
            ];
        } else {
            self.activatedVerticalConstraints = @[
                [self.appSceneVC.view.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:navBarHeight + topReserve],
                [self.appSceneVC.view.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
                [self.navigationBar.heightAnchor constraintEqualToConstant:navBarHeight]
            ];
        }
        [NSLayoutConstraint activateConstraints:self.activatedVerticalConstraints];

        [self.view layoutIfNeeded];
    }];
}

- (UIEdgeInsets)updateMaximizedSafeAreaWithSettings:(UIMutableApplicationSceneSettings *)settings {
    BOOL bottomWindowBar = [NSUserDefaults.lcSharedDefaults boolForKey:@"LCMultitaskBottomWindowBar"];
    UIEdgeInsets safeAreaInsets = self.view.window.safeAreaInsets;
    if(self.navigationBar.hidden) {
        if([self spTopReserve] > 0) safeAreaInsets.top = 0; // 頂部已由版面排除
        settings.peripheryInsets = safeAreaInsets;
        safeAreaInsets = UIEdgeInsetsZero;
    } else if(bottomWindowBar) {
        // allow the control bar to overlap the bottom safe area
        safeAreaInsets.bottom = 0;
        settings.peripheryInsets = safeAreaInsets;
        safeAreaInsets.top = safeAreaInsets.left = safeAreaInsets.right = 0;
    } else {
        settings.peripheryInsets = UIEdgeInsetsMake(0, safeAreaInsets.left, safeAreaInsets.bottom, safeAreaInsets.right);
        safeAreaInsets.bottom = safeAreaInsets.left = safeAreaInsets.right = 0;
    }
    
    // scale peripheryInsets to match the scale ratio
    settings.peripheryInsets = UIEdgeInsetsMake(settings.peripheryInsets.top/_scaleRatio, settings.peripheryInsets.left/_scaleRatio, settings.peripheryInsets.bottom/_scaleRatio, settings.peripheryInsets.right/_scaleRatio);
    if(UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPad) {
        UIInterfaceOrientation currentOrientation = UIApp.statusBarOrientation;
        if(UIInterfaceOrientationIsLandscape(currentOrientation)) {
            safeAreaInsets.top = 0;
        }
        settings.safeAreaInsetsPortrait = LCUIEdgeInsetsRotateToOrientation(settings.peripheryInsets, currentOrientation);

    } else {
        settings.safeAreaInsetsPortrait = UIEdgeInsetsMake(settings.peripheryInsets.top, settings.peripheryInsets.left, settings.peripheryInsets.bottom, settings.peripheryInsets.right);
    }
    
    safeAreaInsets.bottom = 0;
    return safeAreaInsets;
}

- (void)updateMaximizedFrameWithSettings:(UIMutableApplicationSceneSettings *)settings {
    CGRect maxFrame = UIEdgeInsetsInsetRect(self.view.window.frame, [self updateMaximizedSafeAreaWithSettings:settings]);
    self.view.frame = maxFrame;
}

- (void)updateWindowedFrameWithSettings:(UIMutableApplicationSceneSettings *)settings {
    UIEdgeInsets safeAreaInsets = self.view.window.safeAreaInsets;
    CGRect maxFrame = UIEdgeInsetsInsetRect(self.view.window.frame, safeAreaInsets);
    settings.peripheryInsets = UIEdgeInsetsZero;
    settings.safeAreaInsetsPortrait = UIEdgeInsetsZero;
    
    CGRect newFrame = CGRectMake(self.originalFrame.origin.x * maxFrame.size.width, self.originalFrame.origin.y * maxFrame.size.height, self.originalFrame.size.width, self.originalFrame.size.height);
    CGPoint center = self.view.center;
    CGRect frame = CGRectZero;
    frame.size.width = MIN(newFrame.size.width, maxFrame.size.width);
    frame.size.height = MIN(newFrame.size.height, maxFrame.size.height);
    CGFloat oobOffset = MAX(30, frame.size.width - 30);
    frame.origin.x = MAX(maxFrame.origin.x - oobOffset, MIN(CGRectGetMaxX(maxFrame) - frame.size.width + oobOffset, center.x - frame.size.width / 2));
    frame.origin.y = MAX(maxFrame.origin.y, MIN(center.y - frame.size.height / 2, CGRectGetMaxY(maxFrame) - frame.size.height));
    [UIView animateWithDuration:0.3 animations:^{
        self.view.frame = frame;
    }];
}

- (void)updateOriginalFrame {
    if(_isMaximized) return;
    CGRect maxFrame = UIEdgeInsetsInsetRect(self.view.window.frame, self.view.window.safeAreaInsets);
    // save origin as normalized coordinates
    self.originalFrame = CGRectMake(self.view.frame.origin.x / maxFrame.size.width, self.view.frame.origin.y / maxFrame.size.height, self.view.frame.size.width, self.view.frame.size.height);
}

@end
