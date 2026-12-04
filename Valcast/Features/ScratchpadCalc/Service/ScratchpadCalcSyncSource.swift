import Foundation

extension RecordSyncSource where Record == ScratchpadSheet {
    static func scratchpadCalc(_ store: ScratchpadCalcStore, isActive: @escaping () -> Bool) -> Self {
        Self(
            .scratchpadCalc,
            records: {
                guard isActive() else { return nil }
                store.ensureLoaded()
                return store.sheets
            },
            save: { sheet in
                guard isActive() else { return false }
                store.upsertSynced(sheet)
                return true
            },
            remove: { id in
                guard isActive() else { return false }
                store.removeSynced(id: id)
                return true
            },
            isDuplicate: { $0.title == $1.title && $0.content == $1.content })
    }
}
