# RMTweak 0.3.0（IG 459.0.0 / build 1137873095）

| 開關 | 功能 | 作法 |
|---|---|---|
| A | 私訊不送已讀 | 擋 IGDirectThreadLastSeenMessageTracker 等 4 個 `markLastMessageAsSeen` 類方法 |
| B | 限時訊息不送已讀 | 擋 `sendDisappearingMessagesAfterViewSeenState` |
| C | 匿名觀看限時動態 | 擋 IGStoryPendingSeenStateStore 的 processSeenState / _uploadSeenState / persistUnsentSeenState，與 IGStoryViewerPendingSeenStateController 的 flush |
| D | 隱藏廣告 | 擋 IGAdInsertionHandler 的 tryInsertSponsoredItem* / canInsertAt:sponsoredItem:，並把 IGMainFeedResponse / IGOrganicAndAdsResult / IGSundialFeedResponse 的 sponsoredItems 回傳空陣列 |
| E | 下載 | 兩指長按貼文／限動／Reels 畫面 → 儲存到相簿或分享 |

預設：總開關開、A 開、B 關、C 開、D 開、E 開。
Hook 每次呼叫時才檢查開關，關閉時走 IG 原流程；切換立即生效。

## 編譯
    export THEOS=~/theos
    make          # 產物 .theos/obj/debug/RMTweak.dylib
    otool -D .theos/obj/debug/RMTweak.dylib   # 應為 @executable_path/RMTweak.dylib

## 驗證（Console.app，過濾 RMTweak）
- `hooked ...` 逐行出現 = 掛上了；`class not found` / `method not found` / `signature mismatch` = 版本不同或該路徑已改名。

## 已知限制（需要實測確認）
- C：只擋「上傳已看過」，不擋本地狀態。請用小號先測：對方的「觀看者名單」不該出現你。
- D：從插入入口擋。已快取、已在畫面上的廣告可能要重新整理才消失；Reels 廣告是否完全消失需實測。
- E：影片只在播放器使用 http(s)/file 的 AVURLAsset 時能下載；串流(HLS)或自訂 scheme 會改存封面並提示。
