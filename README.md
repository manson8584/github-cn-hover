# GitHub 中文提示器 / GitHub Chinese Hover Explainer

作者 / Author：**LovingVanGogh**  
开源地址 / Open Source：<https://github.com/manson8584/github-cn-hover>

## 这是什么

**GitHub 中文提示器** 是一个 macOS 本地小工具，专门给 **GitHub Desktop** 的英文界面加中文悬浮解释。

它不是 GitHub Desktop 补丁，也不会修改 GitHub Desktop 本体。它做一件更稳妥的事：当你把鼠标放到 GitHub Desktop 的英文词上时，直接显示这个词在实际协作流程里是什么意思。

项目简介：**GitHub 中文提示器，让第一次使用 GitHub Desktop 的中文用户不再被英文术语劝退。**

## 它能做什么

- 鼠标悬浮 GitHub Desktop 英文词，显示中文解释
- 支持实时显示和延迟显示
- 支持自定义延迟时间
- Dock 栏和菜单栏都能找到设置入口
- 纯本地运行，不需要网络
- 使用 macOS 辅助功能读取屏幕上的 GitHub Desktop 原生界面文字

## 当前支持的词

- Repository：代码项目
- Current repository：当前项目
- Branch：分支
- Current branch：当前分支
- Changes：本次改动
- History：提交历史
- Commit：提交
- Summary：改动标题
- Description：详细说明
- Fetch origin：检查远程更新
- Pull origin：拉取远程更新
- Push origin：上传本地提交
- Publish repository：发布到 GitHub
- Publish branch：发布分支
- Pull request：合并申请
- Create Pull Request：创建合并申请
- Stash changes：临时收起改动
- Discard changes：放弃改动
- Conflicts：冲突
- Resolve conflicts：解决冲突
- Open in Finder：在访达里打开
- Open in Visual Studio Code：用 VS Code 打开
- View on GitHub：打开 GitHub 网页

## 项目结构

```text
github-cn-hover/
├── Assets/
│   └── AppIconSource.png
├── Sources/
│   └── GitHubChineseHover/
│       └── main.swift
├── Package.swift
├── README.md
├── build_app.sh
└── install_app.sh
```

## 本地构建

```bash
cd github-cn-hover
./build_app.sh
```

构建后 App 位置：

```text
github-cn-hover/build/GitHub 中文提示器.app
```

## 现在就安装使用

推荐安装到 `/Applications`，这样 macOS 更容易稳定记住“辅助功能”授权：

```bash
cd github-cn-hover
./install_app.sh
open "/Applications/GitHub 中文提示器.app"
```

第一次运行需要授权：

```text
系统设置 -> 隐私与安全性 -> 辅助功能
```

把 `GitHub 中文提示器` 加进去并打开授权。

## 为什么不做 GitHub Desktop 补丁

直接修改 GitHub Desktop 本体会带来几个问题：

- GitHub Desktop 更新后补丁容易失效
- 修改应用本体可能破坏 macOS 签名
- 分发给别人使用时风险更高

所以这个项目采用独立悬浮提示器方式。体验上像“中文提示层”，但不会碰 GitHub Desktop 的文件，更适合开源和长期维护。

## 支持作者

如果这个小工具对你有用，可以请我喝杯咖啡。

推荐使用微信支付：

![微信支付打赏码](./docs/wechat-pay.png)

## English

**GitHub Chinese Hover Explainer** is a local macOS helper app for Chinese-speaking GitHub Desktop users. It does not patch or modify GitHub Desktop. It shows practical Chinese explanations when the mouse hovers over native English terms in GitHub Desktop.

Author: **LovingVanGogh**  
Open Source: <https://github.com/manson8584/github-cn-hover>

### What It Does

- Shows Chinese explanations for GitHub Desktop English UI terms
- Supports instant display and delayed display
- Supports custom hover delay
- Provides Dock and menu bar access to settings
- Runs fully locally without network access
- Uses macOS Accessibility permission to read visible GitHub Desktop UI text

### Build

```bash
cd github-cn-hover
./build_app.sh
```

The generated app will be placed at:

```text
github-cn-hover/build/GitHub 中文提示器.app
```

### Install and Run

Install the app into `/Applications` so macOS can keep the Accessibility permission stable:

```bash
cd github-cn-hover
./install_app.sh
open "/Applications/GitHub 中文提示器.app"
```

On first launch, grant Accessibility permission in macOS:

```text
System Settings -> Privacy & Security -> Accessibility
```

Add and enable `GitHub 中文提示器`, then relaunch the app.

## License

MIT License.
