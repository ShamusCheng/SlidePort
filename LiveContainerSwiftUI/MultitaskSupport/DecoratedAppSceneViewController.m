// SlidePort modification, 2026-12-19. Per-container display modes. See SLIDEPORT.md.
#import "DecoratedAppSceneViewController.h"
#import "ResizeHandleView.h"
#import "LiveContainerSwiftUI-Swift.h"
#import "AppSceneViewController.h"
#import "UIKitPrivate+MultitaskSupport.h"
#import "PiPManager.h"
#import "VirtualWindowsHostView.h"
#import "../../LiveContainer/Localization.h"
#import "utils.h"
#import "LCSharedUtils.h"

typedef enum {
    SPDisplayNative = 0,
    SPDisplayReserved = 1,
    SPDisplayClassic = 2
} SPDisplayMode;

// Keep the full host, including the system status bar. Only the actual
// guest viewport and its hit-test area start below the protected edge.
static CGFloat SPProtectedTop(CGFloat height, CGFloat windowTop, CGFloat viewTop,
                              CGFloat statusHeight, BOOL portrait) {
    CGFloat top = MAX(windowTop, viewTop);
    if (portrait) top = MAX(top, statusHeight);
    return MIN(MAX(0, top), MAX(0, height - 1));
}

@interface DecoratedAppSceneViewController()
@property(nonatomic) BOOL spInstagram;
@property(nonatomic) SPDisplayMode spDisplayMode;
@property(nonatomic) BOOL spInsetsQueued;
@property(nonatomic) BOOL spSentInsets;
@property(nonatomic) UIEdgeInsets spLastEdges;
@property(nonatomic) CGSize spLastSize;
@property(nonatomic) UIInterfaceOrientation spLastOrientation;
@property(nonatomic,strong) NSLayoutConstraint *spSceneTop;
@property(nonatomic) NSString* dataUUID;
@property(nonatomic) int pid;
@property(nonatomic,strong) UIButton *spDot;
@property(nonatomic,strong) UIControl *spMenu;
@property(nonatomic) CGPoint spOrigin;
@property(nonatomic) BOOL spDragging;
@property(nonatomic) CGRect originalFrame;
@property(nonatomic) UIBarButtonItem *maximizeButton;
@property(nonatomic) bool isAppTerminationRequested;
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
    self.spInstagram = [self spIsInstagramTitle:windowName bundle:bundleId];
    self.spDisplayMode = [self spReadMode];
    SPEnableWindowInsets(self.appSceneVC.view, [self spUsesGuestInsets]);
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

// A page can be created before its UIWindow has final insets. Store a
// preference per container, never a fixed height from a previous orientation.
- (NSString *)spInsetKey {
    NSString *identifier = self.dataUUID.length ? self.dataUUID : self.appSceneVC.bundleId;
    return identifier.length ? [@"SPReserveTopInset." stringByAppendingString:identifier] : @"SPReserveTopInset";
}

- (NSString *)spModeKey {
    return [@"SPDisplayMode." stringByAppendingString:[self spInsetKey]];
}

- (SPDisplayMode)spReadMode {
    // A choice made in the three-mode menu belongs to this container.
    // The older boolean and the app name no longer determine the default.
    NSNumber *saved = [NSUserDefaults.standardUserDefaults objectForKey:[self spModeKey]];
    if ([saved isKindOfClass:NSNumber.class] &&
        saved.integerValue >= 0 && saved.integerValue <= SPDisplayClassic) {
        return (SPDisplayMode)saved.integerValue;
    }
    return SPDisplayNative;
}

- (BOOL)spIsInstagramTitle:(NSString *)title bundle:(NSString *)identifier {
    if ([title localizedCaseInsensitiveContainsString:@"instagram"] ||
        [title.lowercaseString isEqualToString:@"ig"] ||
        [identifier localizedCaseInsensitiveContainsString:@"instagram"]) return YES;
    // The launch identifier can be a UUID-based .app directory for a clone.
    if (!identifier.length) return NO;
    bool shared = false;
    NSBundle *guest = [LCSharedUtils findBundleWithBundleId:identifier isSharedAppOut:&shared];
    return [guest.bundleIdentifier.lowercaseString hasPrefix:@"com.burbn.instagram"] ||
           [[guest objectForInfoDictionaryKey:@"CFBundleExecutable"] isEqual:@"Instagram"];
}

- (BOOL)spUsesGuestInsets {
    return self.spDisplayMode == SPDisplayNative && !self.spInstagram;
}

- (BOOL)spReservesTop {
    return self.spDisplayMode == SPDisplayReserved ||
           (self.spInstagram && self.spDisplayMode == SPDisplayNative);
}

- (void)spUpdateHeaderColor {
    if (self.spInstagram && self.spDisplayMode == SPDisplayNative) {
        // Match the supplied dark feed header, or use white in light mode.
        self.view.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
            if (traits.userInterfaceStyle == UIUserInterfaceStyleDark) {
                return [UIColor colorWithRed:12.0/255.0 green:16.0/255.0 blue:19.0/255.0 alpha:1.0];
            }
            return UIColor.whiteColor;
        }];
    } else {
        self.view.backgroundColor = UIColor.blackColor;
    }
}

// The modern hosting API may keep only the frame from a temporary settings
// copy. Send changes to the presented scene after layout, once per geometry.
- (void)spScheduleWindowInsets {
    if (self.spInsetsQueued || ![self spUsesGuestInsets] || !self.isMaximized) return;
    self.spInsetsQueued = YES;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        DecoratedAppSceneViewController *owner = weakSelf;
        if (!owner) return;
        owner.spInsetsQueued = NO;
        AppSceneViewController *vc = owner.appSceneVC;
        UIWindow *window = owner.view.window;
        FBScene *scene = vc.presenter.scene;
        if (!scene || !window || !owner.isMaximized || ![owner spUsesGuestInsets] ||
            owner.view.hidden || vc.shouldIgnoreSceneUpdates || vc.contentView.superview != vc.view) return;
        UIEdgeInsets edges = window.safeAreaInsets;
        CGSize size = window.bounds.size;
        UIInterfaceOrientation orientation = window.windowScene.interfaceOrientation;
        if (owner.spSentInsets && UIEdgeInsetsEqualToEdgeInsets(edges, owner.spLastEdges) &&
            CGSizeEqualToSize(size, owner.spLastSize) && orientation == owner.spLastOrientation) return;
        if (![scene respondsToSelector:@selector(updateSettingsWithBlock:)]) return;
        owner.spSentInsets = YES;
        owner.spLastEdges = edges;
        owner.spLastSize = size;
        owner.spLastOrientation = orientation;
        [scene updateSettingsWithBlock:^(UIMutableApplicationSceneSettings *settings) {
            SPUseWindowInsets(vc.view, settings);
        }];
    });
}

- (CGFloat)spTopReserve {
    if (!self.isMaximized || !self.navigationBar.hidden || ![self spReservesTop]) return 0;
    UIWindow *window = self.view.window;
    UIWindowScene *scene = window.windowScene;
    BOOL portrait = self.view.bounds.size.height >= self.view.bounds.size.width;
    CGFloat bar = scene.statusBarManager.statusBarFrame.size.height;
    return SPProtectedTop(self.view.bounds.size.height, window.safeAreaInsets.top,
                          self.view.safeAreaInsets.top, bar, portrait);
}

- (void)spRefreshInset {
    if (!self.spSceneTop) return;
    CGFloat top = [self spTopReserve];
    if (self.spSceneTop.constant == top) return;
    self.appSceneVC.shouldSkipDebounceOnce = YES;
    self.spSceneTop.constant = top;
    [self.view setNeedsLayout];
}

- (void)viewSafeAreaInsetsDidChange {
    [super viewSafeAreaInsetsDidChange];
    [self spRefreshInset];
    [self spScheduleWindowInsets];
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    [self spRefreshInset];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self spPositionDot];
    [self spScheduleWindowInsets];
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

- (NSArray<NSString *> *)spModeTitles {
    if (self.spInstagram) return @[@"IG 適配", @"頂部留白", @"全螢幕"];
    return @[@"原生適配", @"頂部留白", @"全螢幕"];
}

- (void)spSelectMode:(SPDisplayMode)mode {
    if (mode == self.spDisplayMode) return;
    self.spDisplayMode = mode;
    [NSUserDefaults.standardUserDefaults setInteger:mode forKey:[self spModeKey]];
    self.spSentInsets = NO;
    AppSceneViewController *vc = self.appSceneVC;
    [self spUpdateHeaderColor];
    SPEnableWindowInsets(vc.view, [self spUsesGuestInsets]);
    [self updateVerticalConstraints];
    [vc.view setNeedsLayout];
    [vc.view layoutIfNeeded];
    if ([self spUsesGuestInsets]) {
        [self spScheduleWindowInsets];
    } else if (!vc.shouldIgnoreSceneUpdates && vc.contentView.superview == vc.view &&
               [vc.presenter.scene respondsToSelector:@selector(updateSettingsWithBlock:)]) {
        // Restore previous inset handling even if the frame did not change.
        [vc.presenter.scene updateSettingsWithBlock:^(UIMutableApplicationSceneSettings *settings) {
            [self updateMaximizedSafeAreaWithSettings:settings];
            if (@available(iOS 19.0, *)) {
                if ([settings respondsToSelector:@selector(setSafeAreaEdgeInsets:)])
                    settings.safeAreaEdgeInsets = settings.peripheryInsets;
            }
        }];
    }
}

- (void)spShowModes {
    NSString *detail = self.spInstagram
        ? @"IG 適配把畫面移到狀態列下方，頂端顏色跟隨系統外觀。頂部留白固定使用黑色。全螢幕可能遮住按鈕。"
        : @"原生適配讓 App 依照手機安全區排版。按鈕被遮住時可選頂部留白。全螢幕沿用舊版不留白的方式。只影響目前的 App 或分身。";
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:@"顯示方式"
        message:detail
        preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    NSArray<NSString *> *titles = [self spModeTitles];
    for (NSInteger i = 0; i < titles.count; i++) {
        SPDisplayMode mode = (SPDisplayMode)i;
        NSString *label = mode == self.spDisplayMode ? [@"✓ " stringByAppendingString:titles[i]] : titles[i];
        [menu addAction:[UIAlertAction actionWithTitle:label style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [weakSelf spSelectMode:mode];
        }]];
    }
    [menu addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:menu animated:YES completion:nil];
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
    NSString *insetTitle = [@"顯示：" stringByAppendingString:[self spModeTitles][self.spDisplayMode]];
    NSString *insetIcon = @"rectangle.inset.filled";
    NSArray<NSString *> *titles = @[@"上一個 App", @"下一個 App", @"回到列表", insetTitle, @"關閉目前 App", @"取消"];
    NSArray<NSString *> *icons = @[@"chevron.up", @"chevron.down", @"square.grid.2x2", insetIcon, @"xmark.circle", @"chevron.backward"];
    for (NSInteger i=0; i<titles.count; i++) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.tag = i;
        button.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightMedium];
        button.tintColor = i == 4 ? UIColor.systemRedColor : UIColor.whiteColor;
        if (i == 3) {
            button.accessibilityHint = @"選擇這個 App 的顯示方式";
            button.tintColor = UIColor.systemMintColor;
        }
        [button setTitleColor:button.tintColor forState:UIControlStateNormal];
        [button setTitle:[@"  " stringByAppendingString:titles[i]] forState:UIControlStateNormal];
        [button setImage:[UIImage systemImageNamed:icons[i]] forState:UIControlStateNormal];
        [button addTarget:self action:@selector(spChoose:) forControlEvents:UIControlEventTouchUpInside];
        [panel addArrangedSubview:button];
    }
    UILayoutGuide *guide = overlay.safeAreaLayoutGuide;
    NSLayoutConstraint *preferredHeight = [panel.heightAnchor constraintEqualToConstant:300];
    preferredHeight.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        [overlay.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [overlay.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [overlay.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [overlay.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [panel.centerXAnchor constraintEqualToAnchor:guide.centerXAnchor],
        [panel.centerYAnchor constraintEqualToAnchor:guide.centerYAnchor],
        [panel.widthAnchor constraintEqualToConstant:224],
        preferredHeight,
        [panel.heightAnchor constraintLessThanOrEqualToAnchor:guide.heightAnchor constant:-8]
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
    if (choice == 5) return;
    if (choice == 3) {
        [self spShowModes];
        return;
    }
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
    if (choice != 4) return;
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
    [self spUpdateHeaderColor];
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
    
    // Hide chrome before computing the first inset. Leave the host and
    // the dot full-screen, and clip the guest to its own smaller viewport.
    self.navigationBar.hidden = YES;
    self.navigationBar.alpha = 0;
    _appSceneVC.view.clipsToBounds = YES;
    self.spSceneTop = [_appSceneVC.view.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:[self spTopReserve]];
    [NSLayoutConstraint activateConstraints:@[
        self.spSceneTop,
        [_appSceneVC.view.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [_appSceneVC.view.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_appSceneVC.view.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.navigationBar.heightAnchor constraintEqualToConstant:0]
    ]];
    [self updateVerticalConstraints];
    
    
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
    self.spSentInsets = NO;
    [self spScheduleWindowInsets];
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
        [self spRefreshInset];
        CGFloat sceneHeight = MAX(1, self.view.bounds.size.height - self.spSceneTop.constant);
        CGRect newFrame = CGRectMake(0, 0, self.view.bounds.size.width, sceneHeight);
        
        if(UIInterfaceOrientationIsLandscape(baseSettings.interfaceOrientation)) {
            settings.frame = CGRectMake(0, 0, newFrame.size.height, newFrame.size.width);
        } else {
            settings.frame = CGRectMake(0, 0, newFrame.size.width, newFrame.size.height);
        }
    }];
}

- (void)updateVerticalConstraints {
    self.spSentInsets = NO;
    [self spScheduleWindowInsets];
    [self spRefreshInset];
    [self.view layoutIfNeeded];
    if (!self.appSceneVC.contentView || !self.view.window || !self.isMaximized) return;
    // Also refresh on return from PiP or on a menu toggle with unchanged bounds.
    self.appSceneVC.shouldSkipDebounceOnce = YES;
    __weak typeof(self) weakSelf = self;
    [self.appSceneVC updateFrameWithSettingsBlock:^(UIMutableApplicationSceneSettings *settings) {
        CGRect frame = settings.frame;
        frame.origin = CGPointZero;
        settings.frame = frame;
        [weakSelf updateMaximizedSafeAreaWithSettings:settings];
    }];
}

- (UIEdgeInsets)updateMaximizedSafeAreaWithSettings:(UIMutableApplicationSceneSettings *)settings {
    if (SPUseWindowInsets(self.appSceneVC.view, settings)) return UIEdgeInsetsZero;
    BOOL bottomWindowBar = [NSUserDefaults.lcSharedDefaults boolForKey:@"LCMultitaskBottomWindowBar"];
    UIEdgeInsets safeAreaInsets = self.view.window.safeAreaInsets;
    if(self.navigationBar.hidden) {
        // The host already consumes the top inset. Preserve both sides and the bottom.
        if ([self spReservesTop]) safeAreaInsets.top = 0;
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
        UIInterfaceOrientation currentOrientation = settings.interfaceOrientation;
        if (currentOrientation == UIInterfaceOrientationUnknown) currentOrientation = self.view.window.windowScene.interfaceOrientation;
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
    UIView *host = self.view.superview;
    UIEdgeInsets margins = [self updateMaximizedSafeAreaWithSettings:settings];
    if (host && !CGRectIsEmpty(host.bounds)) self.view.frame = UIEdgeInsetsInsetRect(host.bounds, margins);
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
