# ZeroHook

一个 Theos tweak 模板工程：**代码在任意设备上写，编译交给 GitHub Actions。**

## 目录结构

```
.
├── Tweak.x                       # Logos 源码（真正干活的地方）
├── Makefile                      # Theos 编译配置
├── control                       # deb 包的元信息（包名/版本/依赖）
├── ZeroHook.plist                # MobileLoader 注入过滤器（指定目标 App）
├── .github/workflows/build.yml   # GitHub Actions：推代码自动编译出 .deb
└── .gitignore
```

## 当前行为

`Tweak.x` hook 了 `UIViewController -viewDidLoad`，但**只在 bundleIdentifier 等于 `com.tencent.xin` 时才生效**：
加载后约 1 秒弹一个提示框，同时把日志写入文件。

改 `kTargetBundle` 一行即可换目标 App。

## 首次构建

1. 在 GitHub 建一个仓库，把本目录全部文件上传（`.github` 是隐藏目录，别遗漏）。
2. 打开 **Actions** 标签 → 工作流 `Build Tweak` → 等待 1–2 分钟。
3. 在该次运行的 **Artifacts** 区域下载 `ZeroHook-deb`，解压得到 `.deb`。

## 安装

```sh
dpkg -i com.zero.zerohook_x.y.z_iphoneos-arm64.deb
```

或使用 Filza 直接点安装，装完后**重启目标 App**（进程不重启，dylib 不会加载）。

本工程以 rootless 方式打包（`THEOS_PACKAGE_SCHEME=rootless`），安装路径为 `/var/jb/Library/MobileSubstrate/DynamicLibraries/`。

## 验证注入

两种方式：

1. **界面提示**：目标 App 启动后出现 `ZeroHook` 提示框。
2. **日志文件**：

```
/var/mobile/Library/ZeroHook/log.txt
```

若该路径不可写，会自动回退到目标 App 沙盒内的 `Documents/ZeroHook.log`。

命令行查看（需设备上有终端）：

```sh
log stream --predicate 'eventMessage CONTAINS "[ZeroHook]"'
```

## 常用改动点

| 目标 | 位置 |
|---|---|
| 替换目标 App | `Tweak.x` 中的 `kTargetBundle` |
| 新增一个 hook | 复制 `%hook … %end` 块，替换类名与方法 |
| 仅特定系统版本生效 | 在 `%hook` 前判断 `[[UIDevice currentDevice] systemVersion]` |
| 包名 / 版本号 | `control` |
| 支持的架构 | `Makefile` 中的 `ARCHS` |

> 每次发布新包前请递增 `control` 中的 `Version`，否则包管理器可能判定为同一版本而不安装。

## 构建依赖（CI 中自动完成）

- Theos 本体
- Linux 下的 iOS 交叉工具链：`L1ghtmann/llvm-project` 的 `iOSToolchain-<arch>.tar.xz`
- iOS SDK：`$THEOS/bin/install-sdk latest`

## Logos 语法速查

```logos
%hook SomeClass
- (void)someMethod:(id)arg {
    %orig;                        // 调用原实现（漏掉会导致原逻辑消失）
    // 自定义逻辑
}
%end

%new                          // 为类新增方法
%property (nonatomic) BOOL x; // 新增属性
%c(SomeClass)                 // 引用类
%init(SomeClass)              // 创建实例
%ctor { ... }                 // dylib 加载时执行
```

## 后续方向

1. 修改 `Tweak.x`，把日志输出替换为实际功能。
2. 用 `class-dump` / Frida 定位目标方法名。
3. 拆解同类开源 tweak，观察它们的 hook 粒度与开关设计。
