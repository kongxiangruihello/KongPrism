import SwiftUI
import KongPrismCore

struct OverviewView: View {
    @ObservedObject var selection: TabSelection
    @EnvironmentObject private var controller: AppController

    private var running: Bool { controller.status.isRunning }
    private var busy: Bool { controller.status == .starting }
    private var title: String {
        switch controller.status {
        case .running: return "代理已开启"
        case .starting: return "正在连接"
        case .failed: return "连接失败"
        case .stopped: return "代理未开启"
        }
    }
    private var tint: Color {
        if case .failed = controller.status { return .orange }
        return running ? .teal : (busy ? .blue : .secondary)
    }
    private var node: String {
        guard running else { return "未连接" }
        guard let group = controller.snapshot.groups[Groups.select]?.now else { return "等待内核响应" }
        return controller.snapshot.groups[group]?.now ?? group
    }
    private var latency: String {
        if controller.testing { return "测速中…" }
        guard running, let ms = controller.snapshot.delays[node], ms > 0 else { return "暂无记录" }
        return "\(ms) ms"
    }

    private var usage: String {
        if controller.settings.mergeAllProfiles { return "请按订阅查看用量" }
        return controller.selectedProfile?.usage?.summary ?? "订阅未提供用量信息"
    }

    private var route: String {
        ["rule": "规则", "direct": "直连", "global": "全局"][controller.settings.mode.lowercased()] ?? controller.settings.mode
    }

    private var mode: String {
        let method = controller.settings.tunMode ? "增强模式" : (controller.settings.setSystemProxy ? "系统代理" : "手动代理")
        return method + "  ·  端口 \(controller.settings.mixedPort)"
    }
    private var subscription: String {
        controller.settings.mergeAllProfiles ? "合并订阅 · \(controller.profiles.count) 个" : controller.selectedProfile?.name ?? "尚未添加"
    }
    private var network: String {
        guard let available = controller.networkAvailable else { return "识别中" }
        return available ? (controller.networkLink ?? "系统网络可用") : "网络已断开"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 16) {
                    Image(systemName: running ? "checkmark.circle.fill" : "power.circle.fill")
                        .font(.system(size: 42)).foregroundStyle(tint)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(title).font(.title2.bold())
                        Text(mode).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if busy { ProgressView().controlSize(.small) }
                    Button(running ? "关闭代理" : busy ? "取消连接" : controller.profiles.isEmpty ? "添加订阅" : "开启代理") {
                        if !busy && !running && controller.profiles.isEmpty { selection.tab = .profiles }
                        else { controller.toggle() }
                    }.buttonStyle(.borderedProminent).controlSize(.large)
                }
                .padding(20)
                .background(LinearGradient(colors: [tint.opacity(0.16), tint.opacity(0.035)], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 15))

                if case .failed(let message) = controller.status {
                    Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled)
                } else if let notice = controller.nodeNotice ?? controller.networkNotice ?? controller.usageWarning {
                    Label(notice, systemImage: "info.circle").foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    tile("本机网络", network, "network", .network)
                    tile("当前订阅", subscription, "tray.full", .profiles)
                }
                HStack(spacing: 12) {
                    tile("当前节点", node, "point.3.connected.trianglepath.dotted", .nodes)
                    tile("分流设置", route, "arrow.triangle.branch", .rules)
                }
                VStack(spacing: 10) {
                    HStack {
                        Label("最近节点延迟", systemImage: "waveform.path.ecg").foregroundStyle(.secondary)
                        Text(latency).monospacedDigit()
                        Spacer()
                        Button("查看流量统计") { selection.tab = .stats }.buttonStyle(.link)
                    }
                    Divider()
                    HStack {
                        Label("订阅用量", systemImage: "chart.pie").foregroundStyle(.secondary)
                        Spacer()
                        Text(usage).lineLimit(1).truncationMode(.middle).help(usage)
                    }
                }
                .padding(16)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                HStack {
                    Text(running ? "内核已配置 \(controller.configNodeCount) 个节点" : "通过菜单栏顶部的状态行可回到概览")
                        .font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("节点测速") { controller.testLatency() }.disabled(!running || controller.testing)
                    Button("诊断连接…") { Diagnostics.show(controller: controller) }
                }
            }
            .padding(20)
        }
        .task { await controller.refreshSnapshot() }
    }

    private func tile(_ name: String, _ value: String, _ symbol: String, _ tab: SettingsTab) -> some View {
        Button { selection.tab = tab } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(name, systemImage: symbol).foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
                Text(value).font(.headline).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).help("打开" + tab.title + " · " + value)
            .accessibilityLabel(name + "，" + value + "，打开" + tab.title)
    }
}
