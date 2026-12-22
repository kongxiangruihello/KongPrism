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
            let host = NSHostingController(rootView: DiagnosticView(report: model))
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
        case "open":
            present(controller)
            if window?.isVisible == true { AppLog.write("诊断窗口已显示") }
        case "cancel":
            report?.cancel()
            if report?.phase == nil && window != nil { AppLog.write("已取消诊断") }
        case "retry": report?.start()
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

@MainActor
private final class DiagnosticReport: ObservableObject {
    let controller: AppController
    @Published var lines = [Diagnostics.Line]()
    @Published var phase: String?
    @Published var copied = false
    private var task: Task<Void, Never>?

    init(_ controller: AppController) { self.controller = controller }

    func start() {
        guard task == nil else { return }
        copied = false
        lines = []
        phase = "准备检查"
        task = Task { [weak self, controller] in
            let results = await Diagnostics.run(controller: controller) { stage in
                if !Task.isCancelled { self?.phase = stage }
            }
            guard !Task.isCancelled, let self else { return }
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

    func copy() {
        let header = "KongPrism \(AppUpdater.version)（\(AppUpdater.build)） · macOS \(ProcessInfo.processInfo.operatingSystemVersionString)"
        let rows = lines.map { ($0.ok == false ? "❌ " : $0.ok == true ? "✅ " : "• ") + $0.text }
        NSPasteboard.general.clearContents()
        copied = NSPasteboard.general.setString(([header] + rows).joined(separator: "\n"), forType: .string)
    }
}

private struct DiagnosticView: View {
    @ObservedObject var report: DiagnosticReport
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
                    Text(report.lines.isEmpty ? "检查已取消" : "需要关注 \(issues.count) 项 · 共 \(report.lines.count) 项").font(.headline)
                    Spacer()
                    Toggle("仅看异常", isOn: $issuesOnly).disabled(issues.isEmpty)
                    Button("重新检查") { issuesOnly = false; report.start() }
                }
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
                Text("复制的完整报告可能包含节点名及出口地址。").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("导出脱敏订阅样本…") { Diagnostics.exportSample(controller: report.controller) }
                    .disabled(report.phase != nil)
                Button(report.copied ? "已复制" : "复制完整报告") { report.copy() }
                    .disabled(report.lines.isEmpty)
            }
        }
        .padding(20).frame(minWidth: 620, minHeight: 390)
    }
}
