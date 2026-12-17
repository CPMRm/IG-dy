// RMTweak.m — 浮動按鈕 + 設定頁 + 入口
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreGraphics/CoreGraphics.h>
#import "RMTweak.h"

BOOL RMFeatureEnabled(NSString *featureKey) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    return [d boolForKey:RM_KEY_ENABLED] && [d boolForKey:featureKey];
}

static NSArray<NSString *> *RMAllKeys(void) {
    return @[RM_KEY_ENABLED, RM_KEY_FEATURE_A, RM_KEY_FEATURE_B, RM_KEY_FEATURE_C,
             RM_KEY_FEATURE_D, RM_KEY_FEATURE_E,
             RM_KEY_TRANSLUCENT, RM_KEY_BUTTON_X, RM_KEY_BUTTON_Y];
}

// ===========================================================================
#pragma mark - Manager
// ===========================================================================
@interface RMTweakManager : NSObject
@property (nonatomic, strong) UIButton *button;
@property (nonatomic, weak) UIWindow *hostWindow;
@property (nonatomic, assign) NSInteger installAttempts;
+ (instancetype)shared;
- (void)start;
- (void)refreshButtonAppearance;
- (void)resetButtonPosition;
@end

@interface RMTweakSettingsViewController : UITableViewController
@end

@implementation RMTweakManager

+ (instancetype)shared {
    static RMTweakManager *inst;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [[RMTweakManager alloc] init]; });
    return inst;
}

- (void)start {
    [[NSUserDefaults standardUserDefaults] registerDefaults:@{
        RM_KEY_ENABLED:     @YES,
        RM_KEY_FEATURE_A:   @YES,   // 私訊不送已讀
        RM_KEY_FEATURE_B:   @NO,    // 限時訊息不送已讀
        RM_KEY_FEATURE_C:   @YES,   // 匿名看限動
        RM_KEY_FEATURE_D:   @YES,   // 隱藏廣告
        RM_KEY_FEATURE_E:   @YES,   // 兩指長按下載
        RM_KEY_TRANSLUCENT: @NO,
    }];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(appBecameReady:)
               name:UIApplicationDidFinishLaunchingNotification object:nil];
    [nc addObserver:self selector:@selector(appBecameReady:)
               name:UISceneDidActivateNotification object:nil];
    dispatch_async(dispatch_get_main_queue(), ^{ [self tryInstallButton]; });
}

- (void)appBecameReady:(NSNotification *)n {
    RMInstallHooks();        // 類別晚載入時補掛（已掛過的會略過）
    [self tryInstallButton];
}

- (UIWindow *)findKeyWindow {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        if (scene.activationState != UISceneActivationStateForegroundActive) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows) {
            if (w.isKeyWindow) return w;
        }
    }
    for (UIWindow *w in [UIApplication sharedApplication].windows) {
        if (w.isKeyWindow) return w;
    }
    return [UIApplication sharedApplication].windows.firstObject;
}

- (void)tryInstallButton {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self tryInstallButton]; });
        return;
    }
    UIWindow *w = [self findKeyWindow];
    if (!w) {
        if (self.installAttempts < 20) {
            self.installAttempts += 1;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ [self tryInstallButton]; });
        }
        return;
    }
    if (!self.button) [self makeButton];
    if (self.button.superview != w) {
        [self.button removeFromSuperview];
        [w addSubview:self.button];
        self.hostWindow = w;
        [self placeButtonInWindow:w];
        [self refreshButtonAppearance];
        RMInstallDownloadGesture(w);
        NSLog(@"[RMTweak] floating button installed (v%@)", RM_VERSION);
    }
    [w bringSubviewToFront:self.button];
}

- (void)makeButton {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = CGRectMake(0, 0, 44, 44);
    b.backgroundColor = [UIColor colorWithWhite:0.1 alpha:0.9];
    b.layer.cornerRadius = 22;
    b.layer.borderWidth = 1;
    b.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.35].CGColor;
    b.layer.shadowColor = [UIColor blackColor].CGColor;
    b.layer.shadowOpacity = 0.35;
    b.layer.shadowRadius = 4;
    b.layer.shadowOffset = CGSizeMake(0, 2);
    b.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    [b setTitle:@"RM" forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [b addTarget:self action:@selector(buttonTapped) forControlEvents:UIControlEventTouchUpInside];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(buttonPanned:)];
    [b addGestureRecognizer:pan];
    self.button = b;
}

- (void)placeButtonInWindow:(UIWindow *)w {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    double x = [d doubleForKey:RM_KEY_BUTTON_X], y = [d doubleForKey:RM_KEY_BUTTON_Y];
    if (x == 0 && y == 0) {
        x = w.bounds.size.width - 36;
        y = w.bounds.size.height * 0.35;
    }
    x = MIN(MAX(x, 22), w.bounds.size.width - 22);
    y = MIN(MAX(y, 60), w.bounds.size.height - 60);
    self.button.center = CGPointMake(x, y);
}

- (void)refreshButtonAppearance {
    BOOL translucent = [[NSUserDefaults standardUserDefaults] boolForKey:RM_KEY_TRANSLUCENT];
    BOOL enabled = [[NSUserDefaults standardUserDefaults] boolForKey:RM_KEY_ENABLED];
    CGFloat a = translucent ? 0.4 : 1.0;
    if (!enabled) a = MIN(a, 0.7);
    [UIView animateWithDuration:0.2 animations:^{ self.button.alpha = a; }];
}

- (void)resetButtonPosition {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d removeObjectForKey:RM_KEY_BUTTON_X];
    [d removeObjectForKey:RM_KEY_BUTTON_Y];
    if (self.hostWindow) [self placeButtonInWindow:self.hostWindow];
}

- (void)buttonPanned:(UIPanGestureRecognizer *)pan {
    UIView *sv = self.button.superview;
    if (!sv) return;
    CGPoint t = [pan translationInView:sv];
    CGPoint c = self.button.center;
    c.x = MIN(MAX(c.x + t.x, 22), sv.bounds.size.width - 22);
    c.y = MIN(MAX(c.y + t.y, 60), sv.bounds.size.height - 60);
    self.button.center = c;
    [pan setTranslation:CGPointZero inView:sv];
    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        [d setDouble:c.x forKey:RM_KEY_BUTTON_X];
        [d setDouble:c.y forKey:RM_KEY_BUTTON_Y];
    }
}

- (UIViewController *)topViewController {
    UIViewController *vc = self.hostWindow.rootViewController ?: [self findKeyWindow].rootViewController;
    while (vc) {
        if (vc.presentedViewController) { vc = vc.presentedViewController; continue; }
        if ([vc isKindOfClass:[UINavigationController class]]) {
            UIViewController *v = ((UINavigationController *)vc).visibleViewController;
            if (v && v != vc) { vc = v; continue; }
        }
        if ([vc isKindOfClass:[UITabBarController class]]) {
            UIViewController *v = ((UITabBarController *)vc).selectedViewController;
            if (v && v != vc) { vc = v; continue; }
        }
        break;
    }
    return vc;
}

- (void)buttonTapped {
    UIViewController *top = [self topViewController];
    if (!top) return;
    // 避免重複開啟
    UIViewController *probe = top;
    if ([probe isKindOfClass:[UINavigationController class]]) probe = ((UINavigationController *)probe).topViewController;
    if ([probe isKindOfClass:[RMTweakSettingsViewController class]]) return;

    RMTweakSettingsViewController *vc = [[RMTweakSettingsViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    [top presentViewController:nav animated:YES completion:nil];
}

@end

UIViewController *RMTopViewController(void) {
    return [[RMTweakManager shared] topViewController];
}

// ===========================================================================
#pragma mark - Settings
// ===========================================================================
typedef NS_ENUM(NSInteger, RMSection) {
    RMSectionMaster = 0,   // 總開關
    RMSectionFeatures,     // 功能
    RMSectionAppearance,   // 外觀
    RMSectionInfo,         // 資訊
    RMSectionReset,        // 重置
    RMSectionCount
};

@implementation RMTweakSettingsViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"RM Tweak";
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                      target:self action:@selector(closeTapped)];
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return RMSectionCount; }

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    switch (s) {
        case RMSectionMaster:     return 1;
        case RMSectionFeatures:   return 5;
        case RMSectionAppearance: return 1;
        case RMSectionInfo:       return 3;
        case RMSectionReset:      return 1;
    }
    return 0;
}

- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s {
    switch (s) {
        case RMSectionMaster:     return @"總開關";
        case RMSectionFeatures:   return @"功能";
        case RMSectionAppearance: return @"外觀";
        case RMSectionInfo:       return @"資訊";
    }
    return nil;
}

- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)s {
    switch (s) {
        case RMSectionMaster:
            return @"關閉時所有功能停用，浮動按鈕保留，方便隨時回來開啟。";
        case RMSectionFeatures:
            return @"切換後立即套用。下載：在貼文／限時動態／Reels 的畫面上用兩指長按。";
    }
    return nil;
}

- (NSString *)keyForIndexPath:(NSIndexPath *)ip {
    switch (ip.section) {
        case RMSectionMaster:     return RM_KEY_ENABLED;
        case RMSectionFeatures:   return @[RM_KEY_FEATURE_A, RM_KEY_FEATURE_B, RM_KEY_FEATURE_C,
                                                 RM_KEY_FEATURE_D, RM_KEY_FEATURE_E][ip.row];
        case RMSectionAppearance: return RM_KEY_TRANSLUCENT;
    }
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"RMTweakCell"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"RMTweakCell"];
    cell.accessoryView = nil;
    cell.detailTextLabel.text = nil;
    cell.textLabel.textAlignment = NSTextAlignmentNatural;
    cell.textLabel.textColor = [UIColor labelColor];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;

    NSString *key = [self keyForIndexPath:ip];
    if (key) {
        NSArray *titles = @[@"啟用 RM Tweak"];
        NSString *title = nil;
        switch (ip.section) {
            case RMSectionMaster:     title = titles[0]; break;
            case RMSectionFeatures:   title = @[@"功能 A：不送出已讀（私訊）",
                                                @"功能 B：不送出限時訊息已讀",
                                                @"功能 C：匿名觀看限時動態",
                                                @"功能 D：隱藏廣告",
                                                @"功能 E：兩指長按下載"][ip.row]; break;
            case RMSectionAppearance: title = @"浮動按鈕半透明"; break;
        }
        cell.textLabel.text = title;
        UISwitch *sw = [[UISwitch alloc] init];
        sw.on = [[NSUserDefaults standardUserDefaults] boolForKey:key];
        sw.tag = ip.section * 100 + ip.row;
        [sw addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
    } else if (ip.section == RMSectionInfo) {
        switch (ip.row) {
            case 0: cell.textLabel.text = @"Tweak 版本"; cell.detailTextLabel.text = RM_VERSION; break;
            case 1: cell.textLabel.text = @"宿主 App";   cell.detailTextLabel.text = [[NSBundle mainBundle] bundleIdentifier]; break;
            case 2: cell.textLabel.text = @"iOS 版本";   cell.detailTextLabel.text = [[UIDevice currentDevice] systemVersion]; break;
        }
    } else if (ip.section == RMSectionReset) {
        cell.textLabel.text = @"重置所有設定";
        cell.textLabel.textColor = [UIColor systemRedColor];
        cell.textLabel.textAlignment = NSTextAlignmentCenter;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    }
    return cell;
}

- (void)toggleChanged:(UISwitch *)sw {
    NSIndexPath *ip = [NSIndexPath indexPathForRow:sw.tag % 100 inSection:sw.tag / 100];
    NSString *key = [self keyForIndexPath:ip];
    if (!key) return;
    [[NSUserDefaults standardUserDefaults] setBool:sw.isOn forKey:key];
    if ([key isEqualToString:RM_KEY_TRANSLUCENT] || [key isEqualToString:RM_KEY_ENABLED]) {
        [[RMTweakManager shared] refreshButtonAppearance];
    }
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (ip.section != RMSectionReset) return;

    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:@"重置所有設定？"
                                            message:@"開關與浮動按鈕位置都會回到預設值。"
                                     preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"重置" style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction *a) {
        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        for (NSString *k in RMAllKeys()) [d removeObjectForKey:k];
        [[RMTweakManager shared] resetButtonPosition];
        [[RMTweakManager shared] refreshButtonAppearance];
        [self.tableView reloadData];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end

// ===========================================================================
#pragma mark - Entry
// ===========================================================================
__attribute__((constructor))
static void RMTweakInit(void) {
    NSLog(@"[RMTweak] loaded v%@ into %@", RM_VERSION, [[NSBundle mainBundle] bundleIdentifier]);
    [[RMTweakManager shared] start];
    RMInstallHooks();
}
