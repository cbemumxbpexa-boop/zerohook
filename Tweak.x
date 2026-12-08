// ZeroHook v0.0.2
// 相比 v0.0.1 的改动：
//   1. 加 ZeroLog() —— 同时写 NSLog（系统日志）和文件（Filza 可看）
//   2. %ctor 里 1.2 秒后弹一个提示框 —— 注入成功的「肉眼可见」证据
//
// 要改的三处，都在下面标了 >>> 改这里 <<<

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

// >>> 改这里 1：目标 App 的 bundle id <<<
static NSString *const kTargetBundle = @"com.tencent.xin";
// 想换成抖音就写 @"com.ss.iphone.ugc.Aweme"

// >>> 改这里 3：调试开关 <<<
static const BOOL kShowAlert = YES;   // 注入后弹窗，调完关掉
static const BOOL kVerbose   = YES;   // 每个 viewDidLoad 都记一行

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
}
