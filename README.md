# Nuance iOS 工程（1.6.0）

把一个网页应用（app.nuancelabs.ai）包成 iOS 原生外壳，功能与 Android 版一致：

- 简体中文汉化：449 条词条 + 22 条变量规则（数量、时间、日期、欢迎语、对话名），注入时机在页面脚本之前
- 常驻头像入口：右上角半透明头像，任何页面都能点，触发站点自己的账号菜单
- 设置入口已并入站点：点账号菜单里的「设置」才进本 App 的设置页，页面上没有多余的悬浮按钮
- 字幕：关闭 / 仅英文 / 仅中文 / 双语，可调字号，只在通话页面出现
- 站内锁定：主站与站外链接一律拦截，外部链接交系统浏览器
- 协议 / 帮助长文档：页面左下角有「译成中文」，按段落走你配置的翻译通道

## 在同一台 Mac 上生成 IPA

```bash
cd ios/NuanceApp
chmod +x build_ipa.sh
./build_ipa.sh
```

产物是当前目录下的 `Nuance-1.6.0.ipa`。

想指定签名证书：

```bash
./build_ipa.sh "Apple Development: 你的名字 (TEAMID)"
```

也可以直接用 Xcode 打开 `NuanceApp.xcodeproj`：

1. 选中 NuanceApp target → Signing & Capabilities，选自己的 Team，Bundle Identifier 改成别人没占用的（默认 `ai.nuancelabs.app`）
2. 连上 iPhone，Product → Run 直接装到手机
3. 或者 Product → Archive → Distribute App → Development 导出 IPA

## 没有 Mac，但能自己签名

用 GitHub Actions 白嫖一台 macOS 编译，产出**未签名 IPA**，你拿自己的证书签：

1. 把 `NuanceApp` 这个文件夹整个当仓库根目录推到自己的 GitHub 仓库（含 `.github/workflows/build-unsigned-ipa.yml`）
2. 仓库 → Actions → `Build unsigned IPA` → Run workflow
3. 跑完在 Artifacts 里下载 `Nuance-unsigned-ipa`，得到 `Nuance-unsigned.ipa`
4. 用 Sideloadly / AltStore / TrollStore / 企业证书签名安装

整个流程不需要任何 Apple 证书，也不需要 Mac。工作流里已经把签名关掉了
（`CODE_SIGNING_ALLOWED=NO`），并把 `Payload/Nuance.app` 压成标准 IPA 结构。

如果你有 Mac，本地也能出未签名包：

```bash
./build_ipa.sh --unsigned   # 产出 Nuance-unsigned.ipa
```

## 手上有 .app 之后的打包

```bash
./pack.sh /path/to/Nuance.app              # 一次出 ipa + zip + deb
./pack.sh /path/to/Nuance.app --rootless   # deb 用 /var/jb 布局
```

- `Nuance-1.6.0-unsigned.ipa`：标准 Payload 结构，Sideloadly / AltStore / TrollStore 直接吃
- `Nuance-1.6.0-app.zip`：只含 .app，方便你自己重签或塞进别的壳
- `Nuance-1.6.0-iphoneos-arm64.deb`：越狱安装包（Applications 布局，有 ldid 会自动伪签名）

## 需要真机签名

iOS 不允许安装未签名的 App。想装到自己的 iPhone，至少要有一个免费的 Apple ID 签名（Xcode 里选 Personal Team，有效期 7 天，最多 3 个 App），或者在 Apple Developer 后台申请描述文件。这是系统限制，任何 "免签名 IPA" 都不成立。

## 注意事项

- 本工程在 Linux 上编写，未在 Xcode 里编译过。首次编译若报签名错误，按上面第 1 步选 Team 即可。
- 登录页如果由 Clerk 以跨域 iframe 渲染，网页注入无法穿透（浏览器同源策略），那部分文案可能仍是英文。
- 对话标题、分段标签由 AI 实时生成，不在字典范围内。
- 中文字幕与长文档翻译都需要在设置里配置翻译通道（OpenAI 兼容或 LibreTranslate）。

## 目录

```
NuanceApp/
├── NuanceApp/
│   ├── AppDelegate.swift
│   ├── WebViewController.swift      # WKWebView 外壳、字幕、头像、导航白名单
│   ├── SettingsViewController.swift # 设置页
│   ├── Support.swift                # 偏好、注入、翻译客户端
│   ├── Info.plist
│   ├── Assets.xcassets/
│   └── Resources/
│       ├── inject.js                # 汉化 + 菜单劫持 + 长文档翻译
│       └── i18n.json                # 449 条中英对照
├── NuanceApp.xcodeproj/
└── build_ipa.sh
```