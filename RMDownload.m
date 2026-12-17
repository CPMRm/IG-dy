// RMDownload.m — 兩指長按下載（貼文／限時動態／Reels 的照片與影片）
//
// 作法：在 key window 掛一個「兩指長按」手勢（不會跟 IG 的單指手勢衝突），
// 用 hitTest 找到手指下的媒體 view，再從 view 階層取出：
//   1) AVPlayerLayer 裡的 AVURLAsset 網址（影片）
//   2) 面積最大的 UIImageView.image（照片／封面）
// 取不到串流來源的影片（例如自訂 scheme、HLS）會提示無法下載。
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import "RMTweak.h"

static const void *kRMGestureKey = &kRMGestureKey;

static NSArray<NSString *> *RMMediaClassNames(void) {
    return @[@"IGFeedPhotoView", @"IGFeedItemVideoView",
             @"IGStoryPhotoView", @"IGStoryVideoView",
             @"IGSundialViewerPhotoCell", @"IGSundialViewerVideoCell"];
}

// --------------------------- 媒體擷取 ---------------------------------------
static void RMCollectPlayerLayers(CALayer *l, NSMutableArray<AVPlayerLayer *> *out) {
    if ([l isKindOfClass:[AVPlayerLayer class]]) [out addObject:(AVPlayerLayer *)l];
    for (CALayer *s in l.sublayers) RMCollectPlayerLayers(s, out);
}

static void RMCollectImageViews(UIView *v, NSMutableArray<UIImageView *> *out) {
    if (v.hidden || v.alpha < 0.01) return;
    if ([v isKindOfClass:[UIImageView class]]) {
        UIImageView *iv = (UIImageView *)v;
        if (iv.image && iv.bounds.size.width > 80 && iv.bounds.size.height > 80) [out addObject:iv];
    }
    for (UIView *s in v.subviews) RMCollectImageViews(s, out);
}

static NSURL *RMVideoURLIn(UIView *root) {
    NSMutableArray<AVPlayerLayer *> *layers = [NSMutableArray array];
    RMCollectPlayerLayers(root.layer, layers);
    for (AVPlayerLayer *pl in layers) {
        AVAsset *asset = pl.player.currentItem.asset;
        if (![asset isKindOfClass:[AVURLAsset class]]) continue;
        NSURL *u = ((AVURLAsset *)asset).URL;
        NSString *s = u.scheme.lowercaseString;
        if ([s isEqualToString:@"http"] || [s isEqualToString:@"https"] || [s isEqualToString:@"file"]) return u;
    }
    return nil;
}

static UIImage *RMBestImageIn(UIView *root) {
    NSMutableArray<UIImageView *> *ivs = [NSMutableArray array];
    RMCollectImageViews(root, ivs);
    UIImage *best = nil; CGFloat bestArea = 0;
    for (UIImageView *iv in ivs) {
        CGFloat a = iv.image.size.width * iv.image.scale * iv.image.size.height * iv.image.scale;
        if (a > bestArea) { bestArea = a; best = iv.image; }
    }
    return best;
}

static BOOL RMHasMedia(UIView *v) {
    if (RMVideoURLIn(v)) return YES;
    return RMBestImageIn(v) != nil;
}

// --------------------------- 提示 -------------------------------------------
static void RMToast(NSString *msg) {
    UIViewController *top = RMTopViewController();
    if (!top) return;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:nil message:msg
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [top presentViewController:a animated:YES completion:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.4 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ [a dismissViewControllerAnimated:YES completion:nil]; });
}

// --------------------------- 下載器 -----------------------------------------
@interface RMDownloader : NSObject <UIGestureRecognizerDelegate>
@property (nonatomic, strong) UIAlertController *hud;
+ (instancetype)shared;
- (void)handlePress:(UILongPressGestureRecognizer *)g;
@end

@implementation RMDownloader

+ (instancetype)shared {
    static RMDownloader *inst; static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [[RMDownloader alloc] init]; });
    return inst;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)a shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)b {
    return YES;
}

- (void)handlePress:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    if (!RMFeatureEnabled(RM_KEY_FEATURE_E)) return;

    UIWindow *w = (UIWindow *)g.view;
    CGPoint loc = [g locationInView:w];
    UIView *hit = [w hitTest:loc withEvent:nil];
    if (!hit) return;

    // 1) 先找已知的媒體 view；2) 找不到就往上找第一個含有媒體的祖先
    UIView *root = nil;
    NSArray<NSString *> *names = RMMediaClassNames();
    for (UIView *v = hit; v; v = v.superview) {
        if ([names containsObject:NSStringFromClass([v class])]) { root = v; break; }
    }
    if (!root) {
        for (UIView *v = hit; v && v != w; v = v.superview) {
            if (RMHasMedia(v)) { root = v; break; }
        }
    }
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
    if (!root) { RMToast(@"這裡找不到可下載的媒體"); return; }

    NSURL *videoURL = RMVideoURLIn(root);
    UIImage *image = RMBestImageIn(root);

    if (videoURL) {
        [self fetchVideo:videoURL completion:^(NSURL *file, NSString *err) {
            if (file) { [self presentMenuForVideo:file image:nil point:loc window:w]; }
            else if (image) { [self presentMenuForVideo:nil image:image point:loc window:w]; RMToast(@"影片無法下載，改為儲存封面"); }
            else { RMToast(err ?: @"影片無法下載"); }
        }];
    } else if (image) {
        [self presentMenuForVideo:nil image:image point:loc window:w];
    } else {
        RMToast(@"這裡找不到可下載的媒體");
    }
}

// 下載（或複製）影片到暫存檔
- (void)fetchVideo:(NSURL *)url completion:(void (^)(NSURL *file, NSString *err))done {
    NSString *ext = url.pathExtension.lowercaseString;
    if ([ext isEqualToString:@"m3u8"] || [ext isEqualToString:@"mpd"]) {
        done(nil, @"此影片為串流格式，無法直接下載");
        return;
    }
    NSURL *dst = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
                  [NSString stringWithFormat:@"RM_%lld.mp4", (long long)([[NSDate date] timeIntervalSince1970] * 1000)]]];
    if (url.isFileURL) {
        NSError *e = nil;
        [[NSFileManager defaultManager] copyItemAtURL:url toURL:dst error:&e];
        done(e ? nil : dst, e ? @"無法讀取影片檔" : nil);
        return;
    }
    self.hud = [UIAlertController alertControllerWithTitle:nil message:@"下載中…" preferredStyle:UIAlertControllerStyleAlert];
    [RMTopViewController() presentViewController:self.hud animated:YES completion:nil];

    NSURLSessionDownloadTask *task =
    [[NSURLSession sharedSession] downloadTaskWithURL:url
                                    completionHandler:^(NSURL *loc, NSURLResponse *resp, NSError *err) {
        NSURL *result = nil;
        if (loc && !err) {   // loc 在 handler 結束後會被刪，必須在這裡搬走
            NSError *e = nil;
            [[NSFileManager defaultManager] moveItemAtURL:loc toURL:dst error:&e];
            if (!e) result = dst;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            void (^finish)(void) = ^{ done(result, result ? nil : @"下載失敗"); };
            if (self.hud) { UIAlertController *h = self.hud; self.hud = nil;
                            [h dismissViewControllerAnimated:YES completion:finish]; }
            else finish();
        });
    }];
    [task resume];
}

- (void)presentMenuForVideo:(NSURL *)video image:(UIImage *)image point:(CGPoint)pt window:(UIWindow *)w {
    UIViewController *top = RMTopViewController();
    if (!top) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"RM 下載"
                                                                   message:(video ? @"影片" : @"圖片")
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"儲存到相簿" style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *a) {
        if (video) {
            if (UIVideoAtPathIsCompatibleWithSavedPhotosAlbum(video.path)) {
                UISaveVideoAtPathToSavedPhotosAlbum(video.path, self,
                    @selector(video:didFinishSavingWithError:contextInfo:), NULL);
            } else RMToast(@"此影片格式無法存入相簿，請改用「分享」");
        } else if (image) {
            UIImageWriteToSavedPhotosAlbum(image, self,
                @selector(image:didFinishSavingWithError:contextInfo:), NULL);
        }
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"分享…" style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *a) {
        NSArray *items = video ? @[video] : @[image];
        UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:items applicationActivities:nil];
        avc.popoverPresentationController.sourceView = w;
        avc.popoverPresentationController.sourceRect = CGRectMake(pt.x, pt.y, 1, 1);
        [RMTopViewController() presentViewController:avc animated:YES completion:nil];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = w;                      // iPad 必須
    sheet.popoverPresentationController.sourceRect = CGRectMake(pt.x, pt.y, 1, 1);
    [top presentViewController:sheet animated:YES completion:nil];
}

- (void)image:(UIImage *)img didFinishSavingWithError:(NSError *)err contextInfo:(void *)ctx {
    RMToast(err ? [NSString stringWithFormat:@"儲存失敗：%@", err.localizedDescription] : @"已儲存到相簿");
}
- (void)video:(NSString *)path didFinishSavingWithError:(NSError *)err contextInfo:(void *)ctx {
    RMToast(err ? [NSString stringWithFormat:@"儲存失敗：%@", err.localizedDescription] : @"已儲存到相簿");
}

@end

// --------------------------- 安裝手勢 ---------------------------------------
void RMInstallDownloadGesture(UIWindow *w) {
    if (!w || objc_getAssociatedObject(w, kRMGestureKey)) return;
    RMDownloader *d = [RMDownloader shared];
    UILongPressGestureRecognizer *g = [[UILongPressGestureRecognizer alloc] initWithTarget:d action:@selector(handlePress:)];
    g.numberOfTouchesRequired = 2;
    g.minimumPressDuration = 0.5;
    g.cancelsTouchesInView = NO;
    g.delaysTouchesBegan = NO;
    g.delaysTouchesEnded = NO;
    g.delegate = d;
    [w addGestureRecognizer:g];
    objc_setAssociatedObject(w, kRMGestureKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
