import AppKit
import SwiftUI
import KongPrismCore

@MainActor
final class DiagnosticWindow: NSObject, NSWindowDelegate {
    static let shared = DiagnosticWindow()
    private var window: NSWindow?
    private var report: DiagnosticReport?

    func present(_ controller: AppController) {
        if window == nil {
            let model = DiagnosticReport(controller)
            let host = NSHostingController(rootView: DiagnosticView(report: model, controller: controller))
            let panel = NSWindow(contentViewController: host)
            panel.title = "KongPrism · 连接诊断"
            panel.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            panel.setContentSize(NSSize(width: 700, height: 540))
            panel.isReleasedWhenClosed = false
            panel.center()
            panel.delegate = self
            window = panel
            report = model
            model.start()
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func exercise(_ controller: AppController, action: String) {
        guard URLActions.ciActions else { return }
        switch action {
        case "popup": controller.previewNetworkPopup()
        case "open":
            present(controller)
            if window?.isVisible == true { AppLog.write("诊断窗口已显示") }
        case "cancel":
            report?.cancel()
            if report?.phase == nil && window != nil { AppLog.write("已取消诊断") }
        case "retry": report?.start()
        case "summary":
            guard let report, !report.lines.isEmpty else { return }
            let text = report.summary
            if text.contains("本机网络"), text.contains("代理内核"), text.contains("常用网站"),
               !text.contains("CI-"), !text.contains("127.0.0.1"), !text.contains("://"),
               !text.contains("google.com"), !text.contains("ci-password") {
                AppLog.write("诊断摘要仅含分类及计数")
            }
        case "close": window?.close()
        default: break
        }
    }

    func windowWillClose(_ notification: Notification) {
        report?.cancel()
        report = nil
        window = nil
    }
}

private struct DiagnosticContext: Equatable {
    let status: AppController.Status
    let network: NetworkFingerprint?
    let available: Bool?
    let link: String?
    let mode: String
    let tunnel: Bool
    let port: Int
    let profile: UUID?
    let merged: Bool
    let node: String?

    @MainActor init(_ controller: AppController) {
        status = controller.status
        network = controller.networkCurrent
        available = controller.networkAvailable
        link = controller.networkLink
        mode = controller.settings.mode
        tunnel = controller.settings.tunMode
        port = controller.settings.mixedPort
        profile = controller.selectedProfile?.id
        merged = controller.settings.mergeAllProfiles
        node = controller.snapshot.groups[Groups.select]?.now
    }
}

@MainActor
private final class DiagnosticReport: ObservableObject {
    let controller: AppController
    @Published var lines = [Diagnostics.Line]()
    @Published var phase: String?
    @Published var feedback = ""
    @Published var stale = false
    private var context: DiagnosticContext?
    private var findings: [DiagnosticFinding] { lines.map(\.finding) }
    var summary: String { DiagnosticFinding.summary(findings) }
    var advice: String? { DiagnosticFinding.advice(findings) }

    func checkContext() {
        guard let context, !stale, context != DiagnosticContext(controller) else { return }
        stale = true
        feedback = ""
        if phase != nil { cancel() }
    }
    private var task: Task<Void, Never>?

    init(_ controller: AppController) { self.controller = controller }

    func start() {
        guard task == nil else { return }
        context = DiagnosticContext(controller)
        stale = false
        feedback = ""
        lines = []
        phase = "准备检查"
        task = Task { [weak self, controller] in
            let results = await Diagnostics.run(controller: controller) { stage in
                if !Task.isCancelled { self?.phase = stage }
            }
            guard !Task.isCancelled, let self else { return }
            checkContext()
            guard !stale else { return }
            if URLActions.ciActions { AppLog.write("诊断窗口检查完成，结果数 \(results.count)") }
            lines = results
            phase = nil
            task = nil
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        phase = nil
    }

    func copy(full: Bool) {
        checkContext()
        guard !stale, !lines.isEmpty else { return }
        let text = full ? fullReport() : summary
        NSPasteboard.general.clearContents()
        feedback = NSPasteboard.general.setString(text, forType: .string)
            ? (full ? "已复制完整报告" : "已复制摘要") : "复制失败"
    }

    private func fullReport() -> String {
        let header = "KongPrism \(AppUpdater.version)（\(AppUpdater.build)） · macOS \(ProcessInfo.processInfo.operatingSystemVersionString)"
        let rows = lines.map { ($0.ok == false ? "❌ " : $0.ok == true ? "✅ " : "• ") + $0.text }
        return ([header] + rows).joined(separator: "\n")
    }
}

private struct DiagnosticView: View {
    @ObservedObject var report: DiagnosticReport
    @ObservedObject var controller: AppController
    @State private var issuesOnly = false
    private var issues: [Diagnostics.Line] { report.lines.filter { $0.ok == false } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                if let stage = report.phase {
                    ProgressView().controlSize(.small)
                    Text(stage).font(.headline)
                    Spacer()
                    Button("取消") { report.cancel() }
                } else {
                    Text(report.stale ? "检查结果已过期" : report.lines.isEmpty ? "检查已取消" : "需要关注 \(issues.count) 项 · 共 \(report.lines.count) 项").font(.headline)
                    Spacer()
                    Toggle("仅看异常", isOn: $issuesOnly).disabled(issues.isEmpty)
                    Button("重新检查") { issuesOnly = false; report.start() }
                }
            }
            if report.stale {
                Label("网络、代理或节点已变化，请重新检查后再复制。", systemImage: "arrow.clockwise.circle")
                    .foregroundStyle(.orange)
            } else if let advice = report.advice {
                Label(advice, systemImage: "lightbulb").foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array((issuesOnly ? issues : report.lines).enumerated()), id: \.offset) { _, line in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: line.ok == false ? "exclamationmark.triangle.fill" : line.ok == true ? "checkmark.circle.fill" : "info.circle")
                                .foregroundColor(line.ok == false ? .orange : line.ok == true ? .teal : .secondary)
                                .accessibilityLabel(line.ok == false ? "异常" : line.ok == true ? "通过" : "说明")
                            Text(line.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }.padding(12)
                        Divider()
                    }
                }
            }.background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            HStack {
                Text(report.feedback.isEmpty ? "摘要仅含分类和计数" : report.feedback).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("导出脱敏订阅样本…") { Diagnostics.exportSample(controller: report.controller) }
                    .disabled(report.phase != nil)
                Button("复制完整报告") { report.copy(full: true) }
                    .help("包含节点名、出口地址和日志等详细信息，请谨慎分享")
                    .disabled(report.lines.isEmpty || report.stale)
                Button("复制摘要") { report.copy(full: false) }
                    .buttonStyle(.borderedProminent)
                    .disabled(report.lines.isEmpty || report.stale)
            }
        }
        .padding(20).frame(minWidth: 650, minHeight: 420)
        .onChange(of: DiagnosticContext(controller)) { _ in report.checkContext() }
    }
}
