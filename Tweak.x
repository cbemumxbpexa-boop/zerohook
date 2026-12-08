// ZeroHook v0.0.6
// 相比 v0.0.1 的改动：
//   1. 加 ZeroLog() —— 同时写 NSLog（系统日志）和文件（Filza 可看）
//   2. %ctor 里 1.2 秒后弹一个提示框 —— 注入成功的「肉眼可见」证据
//
// 要改的三处，都在下面标了 >>> 改这里 <<<

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

// >>> 改这里 1：目标 App 的 bundle id <<<
static NSString *const kTargetBundle = @"com.tencent.xin";
// 想换成抖音就写 @"com.ss.iphone.ugc.Aweme"

// >>> 改这里 3：调试开关 <<<
static const BOOL kShowAlert = YES;   // 注入后弹窗，调完关掉
static const BOOL kVerbose   = YES;   // 每个 viewDidLoad 都记一行
static const BOOL kDumpTree  = YES;   // 启动后自动 dump 一次视图层级（v0.0.6 新增）
static const BOOL kDumpMethods = NO;  // 枚举某个类的方法列表，需要时打开
static NSString *const kDumpClass = @"WCContentViewController"; // 要枚举方法的类名

// 记录日志实际落在哪个路径（弹窗里会告诉用户）
static NSString *ZeroLogFilePath = nil;

static BOOL ZeroInTarget(void) {
    NSString *bid = [[NSBundle mainBundle] bundleIdentifier];
    return bid && [bid isEqualToString:kTargetBundle];
}

// ===== 日志：NSLog + 落盘 =====
static void ZeroLog(NSString *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);

    NSLog(@"[ZeroHook] %@", msg);

    NSString *line = [NSString stringWithFormat:@"%@  [ZeroHook] %@\n", [NSDate date], msg];
    NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];

    // 顺序很重要：自己沙盒内的 Documents 一定有写权限，先写它
    NSString *docs = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    NSArray<NSString *> *candidates = @[
        [docs stringByAppendingPathComponent:@"ZeroHook.log"] ?: @"/tmp/ZeroHook.log",
        @"/var/mobile/Library/ZeroHook/log.txt",
        @"/tmp/ZeroHook.log"
    ];

    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *path in candidates) {
        NSString *dir = [path stringByDeletingLastPathComponent];
        [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];

        BOOL ok = NO;
        if ([fm fileExistsAtPath:path]) {
            NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:path];
            if (h) {
                @try { [h seekToEndOfFile]; [h writeData:data]; ok = YES; }
                @catch (NSException *e) {}
                [h closeFile];
            }
        } else {
            ok = [data writeToFile:path atomically:YES];
        }

        if (ok) {
            ZeroLogFilePath = path;   // 记下真正用的路径，弹窗会显示
            return;
        }
    }
}

// ===== 视图层级探测（等价于 Frida 的 showTopVC / showViewTree）=====
// 注意：这些函数必须在主线程调用，%ctor 里用 dispatch_after 放在主队列执行

static UIWindow *ZeroKeyWindow(void) {
    UIApplication *app = [UIApplication sharedApplication];
    for (UIScene *s in app.connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)s;
        if (ws.activationState != UISceneActivationStateForegroundActive) continue;
        for (UIWindow *w in ws.windows) {
            if (w.isKeyWindow) return w;
        }
        if (ws.windows.count > 0) return ws.windows.firstObject;
    }
    // 兜底：不限制激活状态，取任一窗口
    for (UIScene *s in app.connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)s;
        if (ws.windows.count > 0) return ws.windows.firstObject;
    }
    return nil;
}

static UIViewController *ZeroTopVC(UIViewController *vc) {
    if (!vc) return nil;

    // 1. 模态弹出
    if (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed) {
        return ZeroTopVC(vc.presentedViewController);
    }
    // 2. UITabBarController
    if ([vc isKindOfClass:[UITabBarController class]]) {
        UITabBarController *t = (UITabBarController *)vc;
        if (t.selectedViewController) return ZeroTopVC(t.selectedViewController);
        if (t.viewControllers.count > 0) return ZeroTopVC(t.viewControllers.firstObject);
    }
    // 3. UINavigationController
    if ([vc isKindOfClass:[UINavigationController class]]) {
        UINavigationController *n = (UINavigationController *)vc;
        if (n.topViewController) return ZeroTopVC(n.topViewController);
    }
    // 4. 子控制器兜底
    // 4. 子控制器兜底（childViewControllers 已弃用，但比 children 兼容性更好）
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    NSArray *kids = vc.childViewControllers;
#pragma clang diagnostic pop
    if (kids.count > 0) return ZeroTopVC(kids.lastObject);

    return vc;
}

// 自己递归 subviews（不依赖私有 API recursiveDescription）
static void ZeroDumpView(UIView *v, int depth) {
    if (depth > 14) return;
    NSString *pad = [@"" stringByPaddingToLength:(NSUInteger)(depth * 2)
                                      withString:@" "
                                 startingAtIndex:0];
    ZeroLog(@"[树] %@%@  frame=%@  hidden=%d",
            pad,
            NSStringFromClass([v class]),
            NSStringFromCGRect(v.frame),
            v.hidden ? 1 : 0);

    for (UIView *sub in v.subviews) ZeroDumpView(sub, depth + 1);
}

static void ZeroDumpViewTree(void) {
    UIWindow *win = ZeroKeyWindow();
    if (!win) { ZeroLog(@"[树] 找不到 UIWindow"); return; }

    UIViewController *top = ZeroTopVC(win.rootViewController);
    ZeroLog(@"[树] 顶层 VC = %@", top ? NSStringFromClass([top class]) : @"未知");
    ZeroLog(@"[树] 根视图   = %@", (top && top.isViewLoaded)
            ? NSStringFromClass([top.view class]) : @"未加载");
    ZeroLog(@"[树] ------- 开始 -------");

    if (top && top.isViewLoaded) ZeroDumpView(top.view, 0);
    else ZeroDumpView(win, 0);

    ZeroLog(@"[树] ------- 结束 -------");
}

// 枚举某个类的全部方法（找 hook 目标用）
static void ZeroDumpMethods(NSString *className) {
    Class cls = NSClassFromString(className);
    if (!cls) { ZeroLog(@"[方法] 类 %@ 不存在或尚未加载", className); return; }

    unsigned int n = 0;
    Method *ms = class_copyMethodList(cls, &n);
    ZeroLog(@"[方法] %@ 共 %u 个方法", className, n);
    for (unsigned int i = 0; i < n; i++) {
        ZeroLog(@"[方法]    %s", sel_getName(method_getName(ms[i])));
    }
    free(ms);
}

// ===== 弹窗（在主线程上弹，避免崩） =====
static void ZeroShowAlert(NSString *msg) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *top = nil;
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                if (w.isKeyWindow) { top = w.rootViewController; break; }
            }
            if (top) break;
        }
        while (top.presentedViewController) top = top.presentedViewController;
        if (!top) return;

        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"ZeroHook"
                                                                  message:msg
                                                           preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [top presentViewController:a animated:YES completion:nil];
    });
}

// >>> 改这里 2：要 hook 的类和方法 <<<
// 现在是「所有 UIViewController 的 viewDidLoad」，只记录不修改
%hook UIViewController

- (void)viewDidLoad {
    %orig;   // 原逻辑，绝不能漏

    if (kVerbose && ZeroInTarget()) {
        ZeroLog(@"%@ 的 viewDidLoad", NSStringFromClass([self class]));
    }
}

%end

%ctor {
    ZeroLog(@"dylib 已加载，进程 = %@", [[NSBundle mainBundle] bundleIdentifier] ?: @"未知");

    if (kShowAlert && ZeroInTarget()) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            ZeroShowAlert([NSString stringWithFormat:
                           @"注入成功，可以开始写功能了\n\n日志文件：\n%@",
                           ZeroLogFilePath ?: @"（写入失败，只能看系统日志）"]);
        });
    }

    // 启动 6 秒后 dump 一次视图层级（等首屏稳定）
    if (kDumpTree && ZeroInTarget()) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            ZeroLog(@"===== 启动后视图层级快照 =====");
            ZeroDumpViewTree();
        });
    }

    // 需要找方法名时把 kDumpMethods 打开
    if (kDumpMethods && ZeroInTarget()) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(7 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            ZeroDumpMethods(kDumpClass);
        });
    }
}
