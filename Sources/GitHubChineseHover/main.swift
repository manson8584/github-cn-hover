import AppKit
import ApplicationServices

enum DisplayMode: String {
    case instant
    case delayed
}

struct Term: Hashable {
    let key: String
    let title: String
    let body: String
}

struct HoverMatch {
    let term: Term
    let sourceText: String
}

@MainActor
final class TooltipWindow: NSPanel {
    private let titleField = NSTextField(labelWithString: "")
    private let bodyField = NSTextField(wrappingLabelWithString: "")

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 128),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        ignoresMouseEvents = true

        let container = NSView(frame: contentView?.bounds ?? .zero)
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor(calibratedWhite: 0.06, alpha: 0.95).cgColor
        container.layer?.cornerRadius = 10
        container.layer?.borderWidth = 1
        container.layer?.borderColor = NSColor.systemBlue.withAlphaComponent(0.55).cgColor

        titleField.font = .boldSystemFont(ofSize: 16)
        titleField.textColor = .white
        titleField.translatesAutoresizingMaskIntoConstraints = false

        bodyField.font = .systemFont(ofSize: 14)
        bodyField.textColor = NSColor(calibratedWhite: 0.82, alpha: 1)
        bodyField.maximumNumberOfLines = 0
        bodyField.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(titleField)
        container.addSubview(bodyField)
        contentView = container

        NSLayoutConstraint.activate([
            titleField.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            titleField.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            titleField.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),

            bodyField.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            bodyField.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            bodyField.topAnchor.constraint(equalTo: titleField.bottomAnchor, constant: 8),
            bodyField.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -14),
        ])
    }

    func show(term: Term, near mouseLocation: NSPoint) {
        titleField.stringValue = term.title
        bodyField.stringValue = term.body

        let maxWidth: CGFloat = 380
        let titleSize = titleField.attributedStringValue.boundingRect(
            with: NSSize(width: maxWidth - 32, height: 1000),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        let bodySize = bodyField.attributedStringValue.boundingRect(
            with: NSSize(width: maxWidth - 32, height: 1000),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        let height = max(96, ceil(titleSize.height + bodySize.height + 44))
        let size = NSSize(width: maxWidth, height: min(height, 220))

        var origin = NSPoint(x: mouseLocation.x + 18, y: mouseLocation.y - size.height - 18)
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) }) ?? NSScreen.main {
            if origin.x + size.width > screen.visibleFrame.maxX {
                origin.x = mouseLocation.x - size.width - 18
            }
            if origin.y < screen.visibleFrame.minY {
                origin.y = mouseLocation.y + 18
            }
        }

        setFrame(NSRect(origin: origin, size: size), display: true)
        orderFrontRegardless()
    }
}

@MainActor
final class GitHubChineseHoverApp: NSObject, NSApplicationDelegate {
    private let repositoryURL = "https://github.com/manson8584/github-cn-hover"
    private let tooltip = TooltipWindow()
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var instantSwitch: NSSwitch?
    private var delayedSwitch: NSSwitch?
    private var delayField: NSTextField?
    private var presetPopup: NSPopUpButton?
    private var currentSettingLabel: NSTextField?
    private var permissionStatusLabel: NSTextField?
    private var lastMatchLabel: NSTextField?
    private var timer: Timer?
    private var lastTerm: Term?
    private var lastMouse = NSPoint.zero
    private var hoverStartedAt = Date()
    private var visibleTerm: Term?

    private var displayMode: DisplayMode {
        get {
            DisplayMode(rawValue: UserDefaults.standard.string(forKey: "displayMode") ?? "") ?? .instant
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: "displayMode")
        }
    }

    private var hoverDelay: TimeInterval {
        get {
            let saved = UserDefaults.standard.double(forKey: "hoverDelay")
            return saved > 0 ? saved : 2.0
        }
        set {
            UserDefaults.standard.set(newValue, forKey: "hoverDelay")
        }
    }

    private let githubDesktopBundleID = "com.github.GitHubClient"

    private let terms: [String: Term] = [
        "Current repository": Term(key: "Current repository", title: "当前项目", body: "你现在正在看的代码项目。切换这里，就等于换一个项目工作。"),
        "Repository": Term(key: "Repository", title: "代码项目", body: "一个完整的代码仓库，里面包含文件、改动历史和分支。"),
        "Add local repository": Term(key: "Add local repository", title: "添加本地项目", body: "把电脑上已有的代码项目加入 GitHub Desktop 管理。"),
        "Clone repository": Term(key: "Clone repository", title: "下载项目到本机", body: "从 GitHub 把一个远程项目复制到你的电脑上。"),
        "Create new repository": Term(key: "Create new repository", title: "新建代码项目", body: "从零创建一个新的 Git 项目。"),
        "Publish repository": Term(key: "Publish repository", title: "发布到 GitHub", body: "把只在你电脑上的项目上传到 GitHub，别人或其他电脑才看得到。"),
        "Current branch": Term(key: "Current branch", title: "当前分支", body: "你现在正在工作的版本线。新功能、修复问题通常会在不同分支上做。"),
        "Branch": Term(key: "Branch", title: "分支", body: "一条独立的开发线。可以放心试新功能，不直接影响主线。"),
        "New branch": Term(key: "New branch", title: "新建分支", body: "从当前代码状态分出一条新线，适合做新功能或修 Bug。"),
        "Publish branch": Term(key: "Publish branch", title: "发布分支", body: "把本地分支上传到 GitHub。上传后，远程仓库里才有这条分支。"),
        "Choose a branch to merge into": Term(key: "Choose a branch to merge into", title: "选择要合并进来的分支", body: "把另一条分支的改动合并到当前分支。合并前最好确认自己在哪条分支。"),
        "Pull request": Term(key: "Pull request", title: "合并申请", body: "请求把你的分支改动合并到主分支。团队协作时常用。"),
        "Create Pull Request": Term(key: "Create Pull Request", title: "创建合并申请", body: "打开 GitHub 网页，提交一份合并请求，让别人 review 或合并。"),
        "Changes": Term(key: "Changes", title: "本次改动", body: "这里列出你本机还没有保存成提交的文件改动。"),
        "History": Term(key: "History", title: "提交历史", body: "项目过去每一次保存记录都在这里。可以看谁改了什么。"),
        "Commit": Term(key: "Commit", title: "提交", body: "把当前改动保存成一条历史记录。可以理解成给代码拍一次快照。"),
        "Commit to": Term(key: "Commit to", title: "提交到当前分支", body: "把勾选的改动保存到当前分支的历史里。"),
        "Summary": Term(key: "Summary", title: "改动标题", body: "这次提交的一句话说明。建议写清楚改了什么。"),
        "Description": Term(key: "Description", title: "详细说明", body: "可选。用于补充这次提交为什么改、怎么改。"),
        "No local changes": Term(key: "No local changes", title: "本地没有未保存改动", body: "当前项目很干净，没有需要提交的文件变化。"),
        "Fetch origin": Term(key: "Fetch origin", title: "检查远程更新", body: "看看 GitHub 上有没有别人新提交的内容。它只是检查，不会改你的文件。"),
        "Pull origin": Term(key: "Pull origin", title: "拉取远程更新", body: "把 GitHub 上的新改动下载并合并到你电脑。"),
        "Push origin": Term(key: "Push origin", title: "上传本地提交", body: "把你电脑上的提交上传到 GitHub。别人或云端才能看到。"),
        "Origin": Term(key: "Origin", title: "远程仓库", body: "通常指 GitHub 上对应的那个仓库。你的本地项目会和它同步。"),
        "Stash changes": Term(key: "Stash changes", title: "临时收起改动", body: "先把当前改动放到一边，等会儿再拿回来。适合临时切分支。"),
        "Discard changes": Term(key: "Discard changes", title: "放弃改动", body: "把未提交的改动丢掉。这个操作要小心，丢了可能找不回来。"),
        "Open in Visual Studio Code": Term(key: "Open in Visual Studio Code", title: "用 VS Code 打开", body: "打开代码编辑器，继续修改这个项目。"),
        "Open in Finder": Term(key: "Open in Finder", title: "在访达里打开", body: "打开这个项目在电脑上的文件夹位置。"),
        "View on GitHub": Term(key: "View on GitHub", title: "打开 GitHub 网页", body: "在浏览器里查看这个项目的 GitHub 页面。"),
        "Compare": Term(key: "Compare", title: "对比改动", body: "查看两条分支或两次提交之间有什么不同。"),
        "Sync": Term(key: "Sync", title: "同步", body: "把本地和 GitHub 互相对齐。可能包含上传和下载。"),
        "Conflicts": Term(key: "Conflicts", title: "冲突", body: "同一个地方两边都改了，软件不知道该保留哪个，需要你手动决定。"),
        "Resolve conflicts": Term(key: "Resolve conflicts", title: "解决冲突", body: "打开冲突文件，选择保留哪些内容，再提交结果。"),
        "Tags": Term(key: "Tags", title: "版本标记", body: "给某次提交打上版本号，比如 v1.0.0，常用于发布软件。"),
        "Search": Term(key: "Search", title: "搜索", body: "查找项目、分支、提交或 GitHub Desktop 里的功能。"),
    ]

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        setupMainMenu()
        setupStatusMenu()
        requestAccessibilityPermission()
        showSettingsWindow()

        timer = Timer.scheduledTimer(
            timeInterval: 0.05,
            target: self,
            selector: #selector(tick),
            userInfo: nil,
            repeats: true
        )
        RunLoop.current.add(timer!, forMode: .common)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettingsWindow()
        return true
    }

    private func requestAccessibilityPermission() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    private func setupStatusMenu() {
        if statusItem == nil {
            statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        }
        statusItem?.button?.title = "译"
        statusItem?.button?.toolTip = "GitHub 中文提示器"

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "打开设置", action: #selector(showSettingsWindow), keyEquivalent: ","))
        menu.addItem(.separator())

        let instantItem = NSMenuItem(title: "实时显示", action: #selector(setInstantMode), keyEquivalent: "")
        instantItem.state = displayMode == .instant ? .on : .off
        menu.addItem(instantItem)

        let delayedItem = NSMenuItem(title: "延迟显示", action: #selector(setDelayedMode), keyEquivalent: "")
        delayedItem.state = displayMode == .delayed ? .on : .off
        menu.addItem(delayedItem)

        let delayMenu = NSMenu()
        [1.0, 2.0, 3.0, 5.0].forEach { seconds in
            let item = NSMenuItem(title: "\(Int(seconds)) 秒后显示", action: #selector(setDelay(_:)), keyEquivalent: "")
            item.representedObject = seconds
            item.state = abs(hoverDelay - seconds) < 0.01 ? .on : .off
            delayMenu.addItem(item)
        }
        let customItem = NSMenuItem(title: "自定义显示时间...", action: #selector(customDelay), keyEquivalent: "")
        delayMenu.addItem(.separator())
        delayMenu.addItem(customItem)

        let delayRoot = NSMenuItem(title: "显示时间", action: nil, keyEquivalent: "")
        delayRoot.submenu = delayMenu
        menu.addItem(delayRoot)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "测试当前鼠标位置", action: #selector(testCurrentMouse), keyEquivalent: "t"))
        menu.addItem(NSMenuItem(title: "请求辅助功能权限", action: #selector(promptPermission), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "退出", action: #selector(quit), keyEquivalent: "q"))

        statusItem?.menu = menu
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)

        let appMenu = NSMenu()
        appMenu.addItem(NSMenuItem(title: "设置...", action: #selector(showSettingsWindow), keyEquivalent: ","))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "测试当前鼠标位置", action: #selector(testCurrentMouse), keyEquivalent: "t"))
        appMenu.addItem(NSMenuItem(title: "请求辅助功能权限", action: #selector(promptPermission), keyEquivalent: ""))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "退出 GitHub 中文提示器", action: #selector(quit), keyEquivalent: "q"))
        appMenuItem.submenu = appMenu

        NSApp.mainMenu = mainMenu
    }

    private func refreshMenu() {
        setupStatusMenu()
        refreshSettingsControls()
    }

    @objc private func showSettingsWindow() {
        if settingsWindow == nil {
            settingsWindow = buildSettingsWindow()
        }

        refreshSettingsControls()
        settingsWindow?.center()
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func buildSettingsWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 540),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "GitHub 中文提示器设置"

        let content = NSView(frame: window.contentView?.bounds ?? .zero)
        content.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = content

        let title = NSTextField(labelWithString: "GitHub 中文提示器")
        title.font = .boldSystemFont(ofSize: 22)
        title.translatesAutoresizingMaskIntoConstraints = false

        let intro = NSTextField(wrappingLabelWithString: "GitHub 中文提示器：一个本地运行的 GitHub Desktop 中文辅助工具。鼠标放到原生英文词上时，显示更接近中文用户理解习惯的解释。")
        intro.textColor = .secondaryLabelColor
        intro.translatesAutoresizingMaskIntoConstraints = false

        let modeLabel = NSTextField(labelWithString: "显示方式")
        modeLabel.font = .boldSystemFont(ofSize: 14)
        modeLabel.translatesAutoresizingMaskIntoConstraints = false

        let instantLabel = NSTextField(labelWithString: "实时显示")
        instantLabel.font = .systemFont(ofSize: 14, weight: .medium)
        instantLabel.translatesAutoresizingMaskIntoConstraints = false

        let instantHelp = NSTextField(wrappingLabelWithString: "打开后，鼠标放到 GitHub Desktop 英文词上就马上显示中文解释。")
        instantHelp.textColor = .secondaryLabelColor
        instantHelp.translatesAutoresizingMaskIntoConstraints = false

        let instant = NSSwitch()
        instant.target = self
        instant.action = #selector(instantSwitchChanged)
        instant.translatesAutoresizingMaskIntoConstraints = false
        instantSwitch = instant

        let delayedLabel = NSTextField(labelWithString: "延迟显示")
        delayedLabel.font = .systemFont(ofSize: 14, weight: .medium)
        delayedLabel.translatesAutoresizingMaskIntoConstraints = false

        let delayedHelp = NSTextField(wrappingLabelWithString: "打开后，鼠标停留一段时间再显示，适合不想提示太频繁的时候。")
        delayedHelp.textColor = .secondaryLabelColor
        delayedHelp.translatesAutoresizingMaskIntoConstraints = false

        let delayed = NSSwitch()
        delayed.target = self
        delayed.action = #selector(delayedSwitchChanged)
        delayed.translatesAutoresizingMaskIntoConstraints = false
        delayedSwitch = delayed

        let delayLabel = NSTextField(labelWithString: "延迟时间")
        delayLabel.font = .boldSystemFont(ofSize: 14)
        delayLabel.translatesAutoresizingMaskIntoConstraints = false

        let popup = NSPopUpButton()
        popup.addItems(withTitles: ["1 秒", "2 秒", "3 秒", "5 秒", "自定义"])
        popup.target = self
        popup.action = #selector(settingsPresetChanged)
        popup.translatesAutoresizingMaskIntoConstraints = false
        presetPopup = popup

        let field = NSTextField()
        field.placeholderString = "例如 2.5"
        field.target = self
        field.action = #selector(settingsDelayFieldChanged)
        field.translatesAutoresizingMaskIntoConstraints = false
        delayField = field

        let secondsLabel = NSTextField(labelWithString: "秒")
        secondsLabel.translatesAutoresizingMaskIntoConstraints = false

        let current = NSTextField(labelWithString: "")
        current.textColor = .secondaryLabelColor
        current.translatesAutoresizingMaskIntoConstraints = false
        currentSettingLabel = current

        let permissionStatus = NSTextField(labelWithString: "")
        permissionStatus.textColor = .secondaryLabelColor
        permissionStatus.translatesAutoresizingMaskIntoConstraints = false
        permissionStatusLabel = permissionStatus

        let lastMatch = NSTextField(labelWithString: "")
        lastMatch.textColor = .secondaryLabelColor
        lastMatch.translatesAutoresizingMaskIntoConstraints = false
        lastMatchLabel = lastMatch

        let author = NSTextField(labelWithString: "作者 / Author：LovingVanGogh")
        author.textColor = .secondaryLabelColor
        author.translatesAutoresizingMaskIntoConstraints = false

        let repository = NSTextField(labelWithString: "开源地址 / Open Source：\(repositoryURL)")
        repository.textColor = .secondaryLabelColor
        repository.lineBreakMode = .byTruncatingMiddle
        repository.translatesAutoresizingMaskIntoConstraints = false

        let permissionButton = NSButton(title: "授权辅助功能权限", target: self, action: #selector(promptPermission))
        permissionButton.translatesAutoresizingMaskIntoConstraints = false

        let testButton = NSButton(title: "测试当前鼠标位置", target: self, action: #selector(testCurrentMouse))
        testButton.translatesAutoresizingMaskIntoConstraints = false

        let closeButton = NSButton(title: "完成", target: self, action: #selector(closeSettingsWindow))
        closeButton.bezelStyle = .rounded
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        [title, intro, modeLabel, instantLabel, instantHelp, instant, delayedLabel, delayedHelp, delayed, delayLabel, popup, field, secondsLabel, current, permissionStatus, lastMatch, author, repository, permissionButton, testButton, closeButton].forEach {
            content.addSubview($0)
        }

        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            title.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            title.topAnchor.constraint(equalTo: content.topAnchor, constant: 22),

            intro.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            intro.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            intro.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 10),

            modeLabel.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            modeLabel.topAnchor.constraint(equalTo: intro.bottomAnchor, constant: 24),

            instantLabel.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            instantLabel.topAnchor.constraint(equalTo: modeLabel.bottomAnchor, constant: 12),

            instant.topAnchor.constraint(equalTo: instantLabel.topAnchor, constant: -2),
            instant.trailingAnchor.constraint(equalTo: title.trailingAnchor),

            instantHelp.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            instantHelp.trailingAnchor.constraint(equalTo: instant.leadingAnchor, constant: -18),
            instantHelp.topAnchor.constraint(equalTo: instantLabel.bottomAnchor, constant: 4),

            delayedLabel.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            delayedLabel.topAnchor.constraint(equalTo: instantHelp.bottomAnchor, constant: 14),

            delayed.topAnchor.constraint(equalTo: delayedLabel.topAnchor, constant: -2),
            delayed.trailingAnchor.constraint(equalTo: title.trailingAnchor),

            delayedHelp.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            delayedHelp.trailingAnchor.constraint(equalTo: delayed.leadingAnchor, constant: -18),
            delayedHelp.topAnchor.constraint(equalTo: delayedLabel.bottomAnchor, constant: 4),

            delayLabel.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            delayLabel.topAnchor.constraint(equalTo: delayedHelp.bottomAnchor, constant: 20),

            popup.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            popup.topAnchor.constraint(equalTo: delayLabel.bottomAnchor, constant: 8),
            popup.widthAnchor.constraint(equalToConstant: 120),

            field.leadingAnchor.constraint(equalTo: popup.trailingAnchor, constant: 12),
            field.centerYAnchor.constraint(equalTo: popup.centerYAnchor),
            field.widthAnchor.constraint(equalToConstant: 90),

            secondsLabel.leadingAnchor.constraint(equalTo: field.trailingAnchor, constant: 6),
            secondsLabel.centerYAnchor.constraint(equalTo: field.centerYAnchor),

            current.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            current.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            current.topAnchor.constraint(equalTo: popup.bottomAnchor, constant: 16),

            permissionStatus.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            permissionStatus.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            permissionStatus.topAnchor.constraint(equalTo: current.bottomAnchor, constant: 8),

            lastMatch.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            lastMatch.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            lastMatch.topAnchor.constraint(equalTo: permissionStatus.bottomAnchor, constant: 8),

            author.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            author.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            author.topAnchor.constraint(equalTo: lastMatch.bottomAnchor, constant: 14),

            repository.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            repository.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            repository.topAnchor.constraint(equalTo: author.bottomAnchor, constant: 6),

            permissionButton.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            permissionButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -22),

            testButton.leadingAnchor.constraint(equalTo: permissionButton.trailingAnchor, constant: 12),
            testButton.centerYAnchor.constraint(equalTo: permissionButton.centerYAnchor),

            closeButton.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            closeButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -22),
        ])

        return window
    }

    private func refreshSettingsControls() {
        instantSwitch?.state = displayMode == .instant ? .on : .off
        delayedSwitch?.state = displayMode == .delayed ? .on : .off
        delayField?.stringValue = String(format: "%.1f", hoverDelay)
        delayField?.isEnabled = displayMode == .delayed
        presetPopup?.isEnabled = displayMode == .delayed

        let presetTitle: String
        switch hoverDelay {
        case 1.0: presetTitle = "1 秒"
        case 2.0: presetTitle = "2 秒"
        case 3.0: presetTitle = "3 秒"
        case 5.0: presetTitle = "5 秒"
        default: presetTitle = "自定义"
        }
        presetPopup?.selectItem(withTitle: presetTitle)

        if displayMode == .instant {
            currentSettingLabel?.stringValue = "当前设置：鼠标放上去马上显示中文解释。"
        } else {
            currentSettingLabel?.stringValue = "当前设置：鼠标停留 \(String(format: "%.1f", hoverDelay)) 秒后显示中文解释。"
        }

        permissionStatusLabel?.stringValue = AXIsProcessTrusted()
            ? "权限状态：辅助功能已授权。"
            : "权限状态：还没有辅助功能权限，无法读取 GitHub Desktop 原生界面。"
    }

    @objc private func instantSwitchChanged() {
        displayMode = instantSwitch?.state == .on ? .instant : .delayed
        refreshMenu()
    }

    @objc private func delayedSwitchChanged() {
        displayMode = delayedSwitch?.state == .on ? .delayed : .instant
        refreshMenu()
    }

    @objc private func settingsPresetChanged() {
        guard let title = presetPopup?.titleOfSelectedItem else {
            return
        }

        switch title {
        case "1 秒": hoverDelay = 1
        case "2 秒": hoverDelay = 2
        case "3 秒": hoverDelay = 3
        case "5 秒": hoverDelay = 5
        default: break
        }

        displayMode = .delayed
        refreshMenu()
    }

    @objc private func settingsDelayFieldChanged() {
        applyDelayFieldValue()
        refreshMenu()
    }

    private func applyDelayFieldValue() {
        let value = Double(delayField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? hoverDelay
        if value <= 0 {
            displayMode = .instant
        } else {
            hoverDelay = value
            displayMode = .delayed
        }
    }

    @objc private func closeSettingsWindow() {
        if displayMode == .delayed {
            applyDelayFieldValue()
            refreshMenu()
        }
        settingsWindow?.orderOut(nil)
    }

    @objc private func setInstantMode() {
        displayMode = .instant
        refreshMenu()
    }

    @objc private func setDelayedMode() {
        displayMode = .delayed
        refreshMenu()
    }

    @objc private func setDelay(_ sender: NSMenuItem) {
        if let seconds = sender.representedObject as? Double {
            hoverDelay = seconds
            displayMode = .delayed
            refreshMenu()
        }
    }

    @objc private func customDelay() {
        let alert = NSAlert()
        alert.messageText = "自定义悬浮显示时间"
        alert.informativeText = "输入鼠标停留多少秒后显示中文解释。输入 0 表示实时显示。"
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 180, height: 24))
        input.stringValue = String(format: "%.1f", hoverDelay)
        alert.accessoryView = input
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "取消")

        if alert.runModal() == .alertFirstButtonReturn {
            let value = Double(input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 2.0
            if value <= 0 {
                displayMode = .instant
            } else {
                hoverDelay = value
                displayMode = .delayed
            }
            refreshMenu()
        }
    }

    @objc private func promptPermission() {
        requestAccessibilityPermission()
    }

    @objc private func testCurrentMouse() {
        guard AXIsProcessTrusted() else {
            showDebugAlert(title: "还没有辅助功能权限", body: "请先在系统设置 -> 隐私与安全性 -> 辅助功能里勾选本软件。")
            return
        }

        let mouse = NSEvent.mouseLocation
        if let match = matchUnderMouse(mouse) {
            tooltip.show(term: match.term, near: mouse)
            showDebugAlert(title: "已识别", body: "读到：\(match.sourceText)\n解释：\(match.term.title)")
        } else {
            showDebugAlert(title: "没有识别到 GitHub Desktop 英文", body: "请把鼠标放到 GitHub Desktop 的英文按钮或文字上，再点菜单栏“译”里的测试。")
        }
    }

    private func showDebugAlert(title: String, body: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = body
        alert.addButton(withTitle: "知道了")
        alert.runModal()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    @objc private func tick() {
        guard AXIsProcessTrusted() else {
            tooltip.orderOut(nil)
            return
        }

        let mouse = NSEvent.mouseLocation
        guard let match = matchUnderMouse(mouse) else {
            resetHover(mouse: mouse)
            return
        }
        let term = match.term
        let currentDelay = displayMode == .instant ? 0 : hoverDelay

        let movedFar = hypot(mouse.x - lastMouse.x, mouse.y - lastMouse.y) > 8
        if term != lastTerm || movedFar {
            lastTerm = term
            lastMouse = mouse
            hoverStartedAt = Date()
            visibleTerm = nil
            lastMatchLabel?.stringValue = "最近识别：\(match.sourceText) -> \(term.title)"
            if currentDelay <= 0 {
                visibleTerm = term
                tooltip.show(term: term, near: mouse)
            } else {
                tooltip.orderOut(nil)
            }
            return
        }

        if currentDelay <= 0 {
            visibleTerm = term
            tooltip.show(term: term, near: mouse)
            return
        }

        if visibleTerm != term && Date().timeIntervalSince(hoverStartedAt) >= currentDelay {
            visibleTerm = term
            tooltip.show(term: term, near: mouse)
        }
    }

    private func resetHover(mouse: NSPoint) {
        lastTerm = nil
        visibleTerm = nil
        lastMouse = mouse
        hoverStartedAt = Date()
        tooltip.orderOut(nil)
    }

    private func matchUnderMouse(_ mouse: NSPoint) -> HoverMatch? {
        let systemWide = AXUIElementCreateSystemWide()

        let candidates = accessibilityCoordinateCandidates(for: mouse)
        for point in candidates {
            var rawElement: AXUIElement?
            let result = AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &rawElement)
            guard result == .success, let element = rawElement else {
                continue
            }
            guard isGitHubDesktop(element: element) else {
                continue
            }
            if let match = matchTerm(from: element) {
                return match
            }
        }

        if let match = matchVisibleGitHubDesktopText(near: mouse) {
            return match
        }

        return nil
    }

    private func accessibilityCoordinateCandidates(for mouse: NSPoint) -> [NSPoint] {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else {
            return [mouse]
        }

        let flippedY = screen.frame.maxY - mouse.y + screen.frame.minY
        return [
            mouse,
            NSPoint(x: mouse.x, y: flippedY),
        ]
    }

    private func isGitHubDesktop(element: AXUIElement) -> Bool {
        var pid = pid_t()
        guard AXUIElementGetPid(element, &pid) == .success,
              let app = NSRunningApplication(processIdentifier: pid) else {
            return false
        }

        return app.bundleIdentifier == githubDesktopBundleID
    }

    private func matchTerm(from element: AXUIElement) -> HoverMatch? {
        var current: AXUIElement? = element

        for _ in 0..<6 {
            guard let element = current else {
                break
            }

            let text = textCandidates(from: element).joined(separator: " ")
            if let term = matchTerm(in: text) {
                return HoverMatch(term: term, sourceText: text)
            }

            var parent: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &parent) == .success {
                current = (parent as! AXUIElement)
            } else {
                current = nil
            }
        }

        return nil
    }

    private func matchVisibleGitHubDesktopText(near mouse: NSPoint) -> HoverMatch? {
        guard let githubApp = NSRunningApplication.runningApplications(withBundleIdentifier: githubDesktopBundleID).first else {
            return nil
        }

        let appElement = AXUIElementCreateApplication(githubApp.processIdentifier)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement] else {
            return nil
        }

        let axMouseCandidates = accessibilityCoordinateCandidates(for: mouse)
        var best: (match: HoverMatch, distance: CGFloat)?

        for window in windows {
            scanVisibleText(element: window, depth: 0) { element, text in
                guard let term = matchTerm(in: text), let rect = elementRect(element) else {
                    return
                }

                for axMouse in axMouseCandidates {
                    let expanded = rect.insetBy(dx: -8, dy: -8)
                    if expanded.contains(axMouse) {
                        let center = NSPoint(x: rect.midX, y: rect.midY)
                        let distance = hypot(center.x - axMouse.x, center.y - axMouse.y)
                        let hoverMatch = HoverMatch(term: term, sourceText: text)

                        if best == nil || distance < best!.distance {
                            best = (hoverMatch, distance)
                        }
                    }
                }
            }
        }

        return best?.match
    }

    private func scanVisibleText(element: AXUIElement, depth: Int, visit: (AXUIElement, String) -> Void) {
        if depth > 9 {
            return
        }

        let text = textCandidates(from: element).joined(separator: " ")
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            visit(element, text)
        }

        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return
        }

        for child in children {
            scanVisibleText(element: child, depth: depth + 1, visit: visit)
        }
    }

    private func elementRect(_ element: AXUIElement) -> NSRect? {
        var positionRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let positionValue = positionRef,
              let sizeValue = sizeRef else {
            return nil
        }

        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &point),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else {
            return nil
        }

        return NSRect(x: point.x, y: point.y, width: size.width, height: size.height)
    }

    private func textCandidates(from element: AXUIElement) -> [String] {
        let attributes: [CFString] = [
            kAXTitleAttribute as CFString,
            kAXDescriptionAttribute as CFString,
            kAXValueAttribute as CFString,
            kAXHelpAttribute as CFString,
            kAXRoleDescriptionAttribute as CFString,
            "AXIdentifier" as CFString,
        ]

        return attributes.compactMap { attribute in
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else {
                return nil
            }

            if let string = value as? String {
                return string
            }
            if let attributed = value as? NSAttributedString {
                return attributed.string
            }
            if let number = value as? NSNumber {
                return number.stringValue
            }

            return nil
        }
    }

    private func matchTerm(in text: String) -> Term? {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else {
            return nil
        }

        let sortedKeys = terms.keys.sorted { $0.count > $1.count }
        for key in sortedKeys {
            if normalized == key || normalized.localizedCaseInsensitiveContains(key) {
                return terms[key]
            }
        }

        return nil
    }
}

let app = NSApplication.shared
let delegate = GitHubChineseHoverApp()
app.delegate = delegate
app.run()
