import AppKit

enum VolumeService {
    @concurrent
    static func listMountedVolumes() async -> [MountedVolume] {
        let keys: [URLResourceKey] = [
            .volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey, .volumeIsEjectableKey, .volumeIsRemovableKey,
            .volumeIsInternalKey
        ]
        guard let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes])
        else { return [] }
        return urls.compactMap { url in
            guard url.path != "/" else { return nil }
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            let name = values.volumeName ?? url.lastPathComponent
            let capacity = values.volumeTotalCapacity.map(Int64.init)
            let available =
                values.volumeAvailableCapacityForImportantUsage
                ?? values.volumeAvailableCapacity.map(Int64.init)
            return MountedVolume(
                id: url.path,
                name: name,
                path: url.path,
                capacityBytes: capacity,
                availableBytes: available,
                isEjectable: values.volumeIsEjectable ?? false,
                isRemovable: values.volumeIsRemovable ?? false,
                isInternal: values.volumeIsInternal ?? true)
        }
    }

    @concurrent
    static func eject(path: String) async -> String? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        do {
            try NSWorkspace.shared.unmountAndEjectDevice(at: URL(fileURLWithPath: path))
            return nil
        } catch {
            // Sibling partitions vanish once an earlier partition on the same disk ejects.
            if !FileManager.default.fileExists(atPath: path) { return nil }
            return error.localizedDescription
        }
    }
}
