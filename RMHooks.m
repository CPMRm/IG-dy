// RMHooks.m — Instagram 459.0.0 (build 1137873095) hook 集合
// 以純 ObjC runtime 替換 IMP，不需要 Substrate。
//
// 設計：一個通用的 RMHook()，依「模式」決定開關開啟時的行為，關閉時一律呼叫原實作。
// 替換用的 block 固定接 6 個指標大小的參數；arm64 下多傳的暫存器參數會被被呼叫端忽略，
// 因此同一個 block 可以轉發 0~6 個整數／指標參數的方法（本檔所有目標皆符合）。
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import "RMTweak.h"

typedef NS_ENUM(NSInteger, RMMode) {
    RMModeSkipVoid,     // void 方法：開關開啟時直接不執行
    RMModeReturnNO,     // BOOL 方法：開關開啟時回傳 NO
    RMModeEmptyArray,   // 回傳物件(陣列)：開關開啟時回傳 @[]
};

static NSMutableSet<NSString *> *sHooked;

static void RMHook(NSString *clsName, NSString *selName, NSString *featureKey, RMMode mode) {
    NSString *tag = [NSString stringWithFormat:@"%@ %@", clsName, selName];
    if ([sHooked containsObject:tag]) return;

    Class cls = NSClassFromString(clsName);
    if (!cls) { NSLog(@"[RMTweak] class not found: %@", clsName); return; }
    SEL sel = NSSelectorFromString(selName);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) { NSLog(@"[RMTweak] method not found: %@", tag); return; }

    // 檢查回傳型別與模式相符，避免版本改動後亂改簽名
    const char *enc = method_getTypeEncoding(m);
    char ret = enc ? enc[0] : 0;
    BOOL ok = (mode == RMModeSkipVoid   && ret == 'v') ||
              (mode == RMModeReturnNO   && (ret == 'B' || ret == 'c')) ||
              (mode == RMModeEmptyArray && ret == '@');
    if (!ok) { NSLog(@"[RMTweak] signature mismatch (%s): %@", enc, tag); return; }

    IMP orig = method_getImplementation(m);
    IMP repl = NULL;
    switch (mode) {
        case RMModeSkipVoid:
            repl = imp_implementationWithBlock(^(id o, void *a1, void *a2, void *a3, void *a4, void *a5, void *a6) {
                if (RMFeatureEnabled(featureKey)) return;
                ((void (*)(id, SEL, void *, void *, void *, void *, void *, void *))orig)(o, sel, a1, a2, a3, a4, a5, a6);
            });
            break;
        case RMModeReturnNO:
            repl = imp_implementationWithBlock(^BOOL(id o, void *a1, void *a2, void *a3, void *a4, void *a5, void *a6) {
                if (RMFeatureEnabled(featureKey)) return NO;
                return ((BOOL (*)(id, SEL, void *, void *, void *, void *, void *, void *))orig)(o, sel, a1, a2, a3, a4, a5, a6);
            });
            break;
        case RMModeEmptyArray:
            repl = imp_implementationWithBlock(^id(id o, void *a1, void *a2, void *a3, void *a4, void *a5, void *a6) {
                if (RMFeatureEnabled(featureKey)) return @[];
                return ((id (*)(id, SEL, void *, void *, void *, void *, void *, void *))orig)(o, sel, a1, a2, a3, a4, a5, a6);
            });
            break;
    }
    class_replaceMethod(cls, sel, repl, enc);
    [sHooked addObject:tag];
    NSLog(@"[RMTweak] hooked %@", tag);
}

// ---------------------------------------------------------------------------
// 類別名稱（Swift 類別為執行期的混淆名稱）
// ---------------------------------------------------------------------------
#define K_TRACKER    @"_TtC36IGDirectThreadLastSeenMessageTracker36IGDirectThreadLastSeenMessageTracker"
#define K_MSGLIST    @"_TtC33IGDirectMessageListViewController33IGDirectMessageListViewController"
#define K_FEATMGR    @"IGDirectThreadViewFeatureManager"
#define K_DISAPPEAR  @"IGDirectAfterViewDisappearingMessageSeenTracker"

#define K_STORY_STORE @"_TtC26IGStoryPendingSeenStateKit28IGStoryPendingSeenStateStore"
#define K_STORY_CTRL  @"_TtC39IGStoryViewerPendingSeenStateController39IGStoryViewerPendingSeenStateController"

#define K_AD_HANDLER  @"IGAdInsertionHandler"

void RMInstallHooks(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sHooked = [NSMutableSet set]; });
    @synchronized (sHooked) {
        // ---- 功能 A：私訊已讀 -------------------------------------------------
        RMHook(K_TRACKER, @"markLastMessageAsSeen", RM_KEY_FEATURE_A, RMModeSkipVoid);
        RMHook(K_TRACKER, @"markNewestMessageSeenAfterUpdateAwayFromBottomWithIsEnabled:isActiveAndNearBottom:",
               RM_KEY_FEATURE_A, RMModeSkipVoid);
        RMHook(K_FEATMGR, @"markLastMessageAsSeen", RM_KEY_FEATURE_A, RMModeSkipVoid);
        RMHook(K_MSGLIST, @"markLastMessageAsSeen", RM_KEY_FEATURE_A, RMModeSkipVoid);

        // ---- 功能 B：限時訊息已讀 ---------------------------------------------
        RMHook(K_DISAPPEAR, @"sendDisappearingMessagesAfterViewSeenState", RM_KEY_FEATURE_B, RMModeSkipVoid);

        // ---- 功能 C：匿名觀看限時動態（擋住「已看過」狀態的排程與上傳）------------
        RMHook(K_STORY_STORE, @"processSeenState:",               RM_KEY_FEATURE_C, RMModeSkipVoid);
        RMHook(K_STORY_STORE, @"processSeenState:uploadID:",      RM_KEY_FEATURE_C, RMModeSkipVoid);
        RMHook(K_STORY_STORE, @"_uploadSeenState:",               RM_KEY_FEATURE_C, RMModeSkipVoid);
        RMHook(K_STORY_STORE, @"persistUnsentSeenState:uploadID:", RM_KEY_FEATURE_C, RMModeSkipVoid);
        RMHook(K_STORY_CTRL,  @"flushPendingSeenStateToServerForcedWithForced:", RM_KEY_FEATURE_C, RMModeSkipVoid);

        // ---- 功能 D：隱藏廣告（動態／限動／Reels 共用的廣告插入入口）--------------
        RMHook(K_AD_HANDLER, @"tryInsertSponsoredItem",            RM_KEY_FEATURE_D, RMModeSkipVoid);
        RMHook(K_AD_HANDLER, @"tryInsertSponsoredItem:",           RM_KEY_FEATURE_D, RMModeSkipVoid);
        RMHook(K_AD_HANDLER, @"tryInsertSponsoredItemsInPool",     RM_KEY_FEATURE_D, RMModeSkipVoid);
        RMHook(K_AD_HANDLER, @"canInsertAt:sponsoredItem:",        RM_KEY_FEATURE_D, RMModeReturnNO);
        // 回應裡已經帶著的廣告項目也清空
        RMHook(@"IGMainFeedResponse",       @"sponsoredItems", RM_KEY_FEATURE_D, RMModeEmptyArray);
        RMHook(@"IGOrganicAndAdsResult",    @"sponsoredItems", RM_KEY_FEATURE_D, RMModeEmptyArray);
        RMHook(@"_TtC29IGSundialMainFeedParsersSwift21IGSundialFeedResponse",
               @"sponsoredItems", RM_KEY_FEATURE_D, RMModeEmptyArray);
    }
}
