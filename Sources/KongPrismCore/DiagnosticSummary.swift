/// A shareable report has no field for arbitrary text. Raw errors, addresses,
/// subscription labels, URLs and logs belong only to the detailed report.
public struct DiagnosticFinding: Equatable {
    public enum Check: String, CaseIterable {
        case network = "本机网络"
        case engine = "代理内核"
        case conflict = "其他代理程序"
        case system = "系统代理与路由"
        case profiles = "订阅和节点配置"
        case direct = "直接访问"
        case domestic = "代理端口访问国内网站"
        case foreign = "代理端口访问境外网站"
        case nodes = "节点选择与测速"
        case exit = "出口查询"
        case services = "服务分流"
        case sites = "常用网站"
        case history = "历史日志"
        case other = "其他说明"
    }

    public let check: Check
    public let ok: Bool?
    public init(_ check: Check, _ ok: Bool?) {
        self.check = check
        self.ok = ok
    }

    public static func engine(running: Bool, expected: Bool) -> Bool? {
        if running { return true }
        return expected ? false : nil
    }

    public static func summary(_ rows: [Self]) -> String {
        var output = ["KongPrism · 诊断摘要", "共 \(rows.count) 项，需关注 \(rows.filter { $0.ok == false }.count) 项"]
        for check in Check.allCases {
            let group = rows.filter { $0.check == check }
            guard !group.isEmpty else { continue }
            let issues = group.filter { $0.ok == false }.count
            let passed = group.filter { $0.ok == true }.count
            let notes = group.count - issues - passed
            var counts = [String]()
            if issues > 0 { counts.append("需关注 \(issues)") }
            if passed > 0 { counts.append("通过 \(passed)") }
            if notes > 0 { counts.append("说明 \(notes)") }
            output.append(check.rawValue + " · " + counts.joined(separator: "，"))
        }
        return output.joined(separator: "\n")
    }

    public static func advice(_ rows: [Self]) -> String? {
        let issues = Set(rows.filter { $0.ok == false }.map(\.check))
        if issues.contains(.network) { return "先恢复 Wi-Fi 或有线连接，再重新检查。" }
        if issues.contains(.engine) { return "请检查代理是否启动成功，再查看内核日志。" }
        if issues.contains(.system) || issues.contains(.conflict) { return "请检查系统代理设置，以及其他网络软件是否同时接管流量。" }
        if issues.contains(.profiles) { return "请在订阅页检查更新时间、剩余流量和节点数量。" }
        if issues.contains(.nodes) || issues.contains(.foreign) { return "请核对分流方式和当前节点，测速后再试。" }
        if issues.contains(.direct) || issues.contains(.domestic) { return "请分别检查本机网络与目标网站的可用性。" }
        if issues.contains(.sites) || issues.contains(.services) || issues.contains(.exit) { return "请核对受影响网站的分流规则和出口。" }
        if issues.contains(.history) { return "日志包含历史失败记录，请结合当前测速结果判断。" }
        return nil
    }
}
