import AppKit
import KongPrismCore

extension AppController {
    /// Quitting with an update downloaded and verified: it is swapped in after KongPrism exits.
    func installStagedUpdateOnQuit() {
        guard let staged = stagedUpdate else { return }
        stagedUpdate = nil
        AppUpdater.installStagedOnQuit(staged.app, version: staged.version)
    }

    // MARK: Automatic updates

    /// With automatic installation on: download and verify in the background (only on mains
    /// power, not in Low Power Mode), then install when the Mac has been idle for five minutes
    /// or when KongPrism quits, whichever comes first.
    func stageUpdateIfWanted() async {
        guard settings.autoInstallUpdates, let found = appRelease, stagedUpdate?.version != found.release.version,
              !PowerState.shared.shouldSave else { return }
        do {
            let app = try await AppUpdater.stage(found, token: settings.githubToken, routes: proxyFirst) { _ in }
            stagedUpdate = (found.release.version, app)
            appTask = .done("\(found.release.version) 已下载，将在电脑空闲时或退出 KongPrism 时安装")
            AppLog.write("已下载 \(found.release.version)，等待空闲时安装")
            installStagedUpdateIfIdle()
        } catch {
            AppLog.write("后台下载更新失败：\(error.localizedDescription)")
        }
    }

    func installStagedUpdateIfIdle() {
        guard let staged = stagedUpdate, PowerState.idleSeconds >= 300, status != .starting else { return }
        AppLog.write("电脑空闲，安装 \(staged.version)")
        stagedUpdate = nil
        try? AppUpdater.installStaged(staged.app, version: staged.version) { shutdown() }
    }

    // MARK: Updates

    func checkAppUpdate(userInitiated: Bool) async {
        if userInitiated { appTask = .working("正在检查 KongPrism 更新…", nil) }
        do {
            let found = try await AppUpdater.check(token: settings.githubToken, routes: proxyFirst)
            if AppUpdater.isNewer(found.release) {
                appRelease = found
                appTask = .done("有新版本 \(found.release.version)")
            } else {
                appRelease = nil
                if userInitiated { appTask = .done("已是最新版本（\(AppUpdater.version)）") }
            }
        } catch {
            if userInitiated {
                let hint = settings.githubToken.isEmpty ? "（仓库为私有时需要在下方填写 GitHub 令牌）" : ""
                appTask = .failed("检查失败：\(error.localizedDescription)\(hint)")
            }
        }
    }

    func installAppUpdate() {
        guard let found = appRelease else { return }
        appTask = .working("正在下载 KongPrism \(found.release.version)…", 0)
        Task {
            do {
                try await AppUpdater.install(found, token: settings.githubToken, routes: proxyFirst, progress: { value in
                    Task { @MainActor in AppController.shared.appTask = .working("正在下载 KongPrism \(found.release.version)…", value) }
                }, beforeQuit: { [weak self] in
                    // "wasConnected" stays set, so the new version reconnects on launch.
                    self?.shutdown()
                })
            } catch {
                appTask = .failed("更新失败：\(error.localizedDescription)")
            }
        }
    }

    func checkCoreUpdate(userInitiated: Bool) async {
        if userInitiated { coreTask = .working("正在检查 sing-box 更新…", nil) }
        coreVersion = await Shell.background { [core] in core.currentVersion }
        do {
            let latest = try await CoreUpdater.latestVersion(routes: proxyFirst)
            if let current = coreVersion, !Versions.isNewer(latest, than: current) {
                latestCore = nil
                if userInitiated { coreTask = .done("sing-box 已是最新（\(current)）") }
            } else {
                latestCore = latest
                coreTask = .done("sing-box 有新版本 \(latest)")
            }
        } catch {
            if userInitiated { coreTask = .failed("检查失败：\(error.localizedDescription)") }
        }
    }

    func installCoreUpdate() {
        guard let version = latestCore else { return }
        coreTask = .working("正在下载 sing-box \(version)…", 0)
        let core = core
        Task {
            do {
                try await CoreUpdater.install(version: version, routes: proxyFirst, core: core) { value in
                    Task { @MainActor in AppController.shared.coreTask = .working("正在下载 sing-box \(version)…", value) }
                }
                latestCore = nil
                coreVersion = await Shell.background { core.currentVersion }
                coreTask = .done("已更新到 sing-box \(version)")
                reloadIfRunning()
            } catch {
                coreTask = .failed("内核更新失败：\(error.localizedDescription)")
            }
        }
    }

    func rollbackCore() {
        do {
            try CoreUpdater.rollback()
            coreTask = .done("已回退到上一个内核")
        } catch {
            coreTask = .failed(error.localizedDescription)
        }
        Task {
            coreVersion = await Shell.background { [core] in core.currentVersion }
            reloadIfRunning()
        }
    }

    func useBundledCore() {
        CoreUpdater.useBundled()
        coreTask = .done("已改用应用内置的内核")
        Task {
            coreVersion = await Shell.background { [core] in core.currentVersion }
            reloadIfRunning()
        }
    }

    func updateRules(userInitiated: Bool) async {
        rulesTask = .working("正在更新分流规则…", nil)
        var builtIn: Result<Int, Error> = .success(0)
        do { builtIn = .success(try await RuleUpdater.update(routes: proxyFirst)) } catch { builtIn = .failure(error) }
        // Custom rule-sets come from other hosts; update them even when GitHub is unreachable.
        let custom = await refreshCustomRuleSets()
        switch builtIn {
        case .success(let changed):
            settings.rulesUpdatedAt = Date()
            let total = changed + custom.changed
            var text = total > 0 ? "规则已更新（\(total) 个文件有变化）" : "规则已是最新"
            if custom.failed > 0 { text += "；\(custom.failed) 个自定义规则集更新失败" }
            rulesTask = .done(text)
        case .failure(let error):
            rulesTask = userInitiated ? .failed(error.localizedDescription) : .idle
        }
    }
}
