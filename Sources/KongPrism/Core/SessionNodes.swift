import Foundation
import KongPrismCore

/// Freeze just the profile identities and names. The worker may reuse cached nodes,
/// but never writes a stale subscription ticket or cache entry back to the UI.
struct SessionNodes {
    let primary: [(id: UUID, name: String)]
    let backup: UUID?

    init(profiles: [Profile], selected: Profile?, merging: Bool, backupID: UUID?) {
        let sources = merging && profiles.count > 1 ? profiles : (selected.map { [$0] } ?? [])
        primary = sources.map { ($0.id, $0.name) }
        if !merging, let backupID, backupID != selected?.id, profiles.contains(where: { $0.id == backupID }) {
            backup = backupID
        } else {
            backup = nil
        }
    }

    func load(using cached: SubscriptionState<ProxyNode>) -> (primary: [ProxyNode], backup: [ProxyNode]) {
        var reader = cached
        func nodes(_ id: UUID) -> [ProxyNode] {
            reader.nodes(id, file: Store.nodesURL(id)) { Store.loadNodes(id) }
        }
        let merged: [ProxyNode]
        if primary.count > 1 {
            merged = NodeMerging.merge(primary.map { (name: $0.name, nodes: nodes($0.id)) })
        } else {
            merged = primary.first.map { nodes($0.id) } ?? []
        }
        return (merged, backup.map(nodes) ?? [])
    }
}
