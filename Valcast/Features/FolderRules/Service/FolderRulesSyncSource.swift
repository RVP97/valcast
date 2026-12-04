import Foundation

extension RecordSyncSource where Record == WatchedFolder {
    /// Normalizes paths to `~/` so watched folders like `~/Downloads` port cleanly across Macs.
    static func folderRules(_ store: FolderRulesStore) -> Self {
        Self(
            .folderRules,
            records: {
                store.library.folders.map { folder in
                    var portable = folder
                    portable.path = (folder.expandedPath as NSString).abbreviatingWithTildeInPath
                    return portable
                }
            },
            save: { incoming in
                var folder = incoming
                folder.path = (incoming.expandedPath as NSString).abbreviatingWithTildeInPath
                if store.folder(id: folder.id) == nil {
                    store.addFolder(folder)
                } else {
                    store.updateFolder(folder)
                }
                return true
            },
            remove: { id in
                store.removeFolder(id: id)
                return true
            },
            isDuplicate: { $0.path == $1.path && $0.name == $1.name })
    }
}
