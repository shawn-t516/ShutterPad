import AppKit
import Sparkle

@MainActor
protocol UpdatePreferenceStore: AnyObject {
    var canCheckForUpdates: Bool { get }
    var automaticallyChecksForUpdates: Bool { get set }
    var updateCheckInterval: TimeInterval { get set }
    var automaticallyDownloadsUpdates: Bool { get set }
    func checkForUpdates()
}

extension SPUUpdater: UpdatePreferenceStore {}

@MainActor
final class UpdateMenu: NSObject {
    static let dailyCheckInterval: TimeInterval = 86_400

    private var updaterController: SPUStandardUpdaterController?
    private var updater: UpdatePreferenceStore!
    private let bundle: Bundle
    private let activateApp: () -> Void
    private let presentAbout: ([NSApplication.AboutPanelOptionKey: Any]) -> Void
    private var pendingUpdateVersion: String?

    private let aboutItem = NSMenuItem(title: "關於 ShutterPad", action: #selector(showAbout(_:)), keyEquivalent: "")
    private let checkItem = NSMenuItem(title: "檢查更新…", action: #selector(checkForUpdates(_:)), keyEquivalent: "")
    private let autoCheckItem = NSMenuItem(title: "自動偵測更新", action: #selector(toggleAutoCheck(_:)), keyEquivalent: "")
    private let autoInstallItem = NSMenuItem(title: "自動更新", action: #selector(toggleAutoInstall(_:)), keyEquivalent: "")

    override init() {
        self.bundle = .main
        self.activateApp = { NSApp.activate(ignoringOtherApps: true) }
        self.presentAbout = { NSApp.orderFrontStandardAboutPanel(options: $0) }
        super.init()
        let controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: self
        )
        self.updaterController = controller
        self.updater = controller.updater
        configureItems()
    }

    init(
        updater: UpdatePreferenceStore,
        bundle: Bundle = .main,
        activateApp: @escaping () -> Void = {},
        presentAbout: @escaping ([NSApplication.AboutPanelOptionKey: Any]) -> Void = { _ in }
    ) {
        self.updater = updater
        self.bundle = bundle
        self.activateApp = activateApp
        self.presentAbout = presentAbout
        super.init()
        configureItems()
    }

    func addItems(to menu: NSMenu) {
        for item in [aboutItem, checkItem, autoCheckItem, autoInstallItem] {
            menu.addItem(item)
        }
        refresh()
    }

    func refresh() {
        aboutItem.isEnabled = true
        checkItem.title = pendingUpdateVersion.map { "有可用更新（\($0)）…" } ?? "檢查更新…"
        checkItem.isEnabled = updater.canCheckForUpdates

        let checksEnabled = updater.automaticallyChecksForUpdates
        let installEnabled = checksEnabled && updater.automaticallyDownloadsUpdates
        autoCheckItem.isEnabled = true
        autoCheckItem.state = checksEnabled ? .on : .off
        autoInstallItem.isEnabled = true
        autoInstallItem.state = installEnabled ? .on : .off
    }

    static func aboutPanelOptions(bundle: Bundle = .main) -> [NSApplication.AboutPanelOptionKey: Any] {
        let info = bundle.infoDictionary ?? [:]
        var options: [NSApplication.AboutPanelOptionKey: Any] = [:]
        if let short = (info["CFBundleShortVersionString"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !short.isEmpty {
            options[.applicationVersion] = short
        }
        if let build = (info["CFBundleVersion"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !build.isEmpty {
            options[.version] = build
        }
        return options
    }

    private func configureItems() {
        for item in [aboutItem, checkItem, autoCheckItem, autoInstallItem] {
            item.target = self
        }
        autoCheckItem.toolTip = "每日自動檢查是否有新版本。"
        autoInstallItem.indentationLevel = 1
        autoInstallItem.toolTip = "自動下載並安裝更新；開啟時會同時啟用自動偵測更新。"
    }

    @objc private func showAbout(_ sender: Any?) {
        activateApp()
        presentAbout(Self.aboutPanelOptions(bundle: bundle))
    }

    @objc private func checkForUpdates(_ sender: Any?) {
        guard updater.canCheckForUpdates else { return }
        activateApp()
        updater.checkForUpdates()
    }

    @objc private func toggleAutoCheck(_ sender: Any?) {
        let enable = !updater.automaticallyChecksForUpdates
        if enable {
            updater.updateCheckInterval = Self.dailyCheckInterval
            updater.automaticallyChecksForUpdates = true
        } else {
            updater.automaticallyDownloadsUpdates = false
            updater.automaticallyChecksForUpdates = false
        }
        refresh()
    }

    @objc private func toggleAutoInstall(_ sender: Any?) {
        let enable = !(updater.automaticallyChecksForUpdates && updater.automaticallyDownloadsUpdates)
        if enable {
            updater.updateCheckInterval = Self.dailyCheckInterval
            updater.automaticallyChecksForUpdates = true
            updater.automaticallyDownloadsUpdates = true
        } else {
            updater.automaticallyDownloadsUpdates = false
        }
        refresh()
    }
}

extension UpdateMenu: SPUStandardUserDriverDelegate {
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverAllowsMinimizableStatusWindow() -> Bool { false }

    nonisolated func standardUserDriverWillShowModalAlert() {
        MainActor.assumeIsolated {
            activateApp()
        }
    }

    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem,
        andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        immediateFocus
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool,
        forUpdate update: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        let version = update.displayVersionString
        MainActor.assumeIsolated {
            if handleShowingUpdate {
                pendingUpdateVersion = nil
                activateApp()
            } else {
                pendingUpdateVersion = version
            }
            refresh()
        }
    }

    nonisolated func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        MainActor.assumeIsolated {
            pendingUpdateVersion = nil
            refresh()
        }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated {
            pendingUpdateVersion = nil
            refresh()
        }
    }
}
