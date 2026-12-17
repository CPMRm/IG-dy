#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#define RM_VERSION               @"0.3.0"

#define RM_KEY_ENABLED           @"com.rmstudio.tweak.enabled"
#define RM_KEY_FEATURE_A         @"com.rmstudio.tweak.featureA"   // 不送出已讀（私訊）
#define RM_KEY_FEATURE_B         @"com.rmstudio.tweak.featureB"   // 不送出限時訊息已讀
#define RM_KEY_FEATURE_C         @"com.rmstudio.tweak.featureC"   // 匿名觀看限時動態
#define RM_KEY_FEATURE_D         @"com.rmstudio.tweak.featureD"   // 隱藏廣告
#define RM_KEY_FEATURE_E         @"com.rmstudio.tweak.featureE"   // 兩指長按下載
#define RM_KEY_TRANSLUCENT       @"com.rmstudio.tweak.translucentButton"
#define RM_KEY_BUTTON_X          @"com.rmstudio.tweak.buttonX"
#define RM_KEY_BUTTON_Y          @"com.rmstudio.tweak.buttonY"

// 總開關開啟 且 該功能開啟 才回傳 YES（hook 每次呼叫時才檢查，切換立即生效）
BOOL RMFeatureEnabled(NSString *featureKey);

// 安裝 IG 的 hook（可重複呼叫，已裝過的會略過）
void RMInstallHooks(void);

// 兩指長按下載手勢（掛在 key window 上，只掛一次）
void RMInstallDownloadGesture(UIWindow *window);

// 目前最上層的 view controller（給下載選單、提示使用）
UIViewController *RMTopViewController(void);
