import AppKit

@MainActor
final class TestUpdater: UpdatePreferenceStore {
    var canCheckForUpdates = true
    var automaticallyChecksForUpdates = false
    var automaticallyDownloadsUpdates = false
    var updateCheckInterval: TimeInterval = 0
    var checks = 0
    func checkForUpdates() { checks += 1 }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let bundle = Bundle(path: CommandLine.arguments[1])!
    let info = bundle.infoDictionary!
    precondition(info["SUEnableAutomaticChecks"] as? Bool == false && info["SUAutomaticallyUpdate"] as? Bool == false)
    precondition(info["SURequireSignedFeed"] as? Bool == true && info["SURequireFeedBundleIdentifier"] as? Bool == true)
    precondition(info["SUVerifyUpdateBeforeExtraction"] as? Bool == true)
    precondition(Data(base64Encoded: info["SUPublicEDKey"] as! String)?.count == 32)
    let fake = TestUpdater()
    var about: [NSApplication.AboutPanelOptionKey: Any] = [:]
    let controls = UpdateMenu(updater: fake, bundle: bundle, presentAbout: { about = $0 })
    let menu = NSMenu()
    menu.autoenablesItems = false
    controls.addItems(to: menu)
    @MainActor func choose(_ title: String) {
        let item = menu.item(withTitle: title)!
        precondition(item.isEnabled && app.sendAction(item.action!, to: item.target, from: item))
    }
    choose("關於 ShutterPad")
    precondition(about[.applicationVersion] as? String == info["CFBundleShortVersionString"] as? String)
    precondition(about[.version] as? String == info["CFBundleVersion"] as? String)
    choose("檢查更新…")
    fake.canCheckForUpdates = false
    controls.refresh()
    precondition(fake.checks == 1 && menu.item(withTitle: "檢查更新…")?.isEnabled == false)
    choose("自動更新")
    precondition(fake.automaticallyChecksForUpdates && fake.automaticallyDownloadsUpdates && fake.updateCheckInterval == 86400)
    choose("自動偵測更新")
    precondition(!fake.automaticallyChecksForUpdates && !fake.automaticallyDownloadsUpdates)
    choose("自動偵測更新")
    precondition(fake.automaticallyChecksForUpdates && !fake.automaticallyDownloadsUpdates)
    choose("自動更新")
    choose("自動更新")
    precondition(menu.items[2].state == .on && menu.items[3].state == .off)
    print("About, update controls and signed-feed configuration passed.")
}
