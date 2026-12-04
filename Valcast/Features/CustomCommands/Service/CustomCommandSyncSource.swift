import Foundation

extension RecordSyncSource where Record == CustomCommand {
    static func customCommands(_ store: CustomCommandStore) -> Self {
        Self(
            .customCommands,
            records: { store.commands },
            save: { command in
                do {
                    if store.command(id: command.id) == nil {
                        _ = try store.add(command)
                    } else {
                        try store.update(command)
                    }
                    return true
                } catch {
                    return true
                }
            },
            remove: { store.remove(id: $0) != nil },
            isDuplicate: { $0.name == $1.name && $0.command == $1.command })
    }
}
