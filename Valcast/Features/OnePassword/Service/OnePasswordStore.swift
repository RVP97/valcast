import Foundation

/// RAM-only store for 1Password item metadata; secrets are never persisted to disk.
@MainActor
@Observable
final class OnePasswordStore {
    enum Status: Equatable {
        case idle
        case loading
        case ready
        case missingCLI
        case needsAppIntegration
        case error(String)
    }

    private(set) var items: [OnePasswordItemSummary] = []
    private(set) var accounts: [OnePasswordAccount] = []
    private(set) var status: Status = .idle
    private(set) var cliVersion: String?
    private(set) var isAppInstalled = false
    private(set) var lastRefreshedAt: Date?

    var selectedVaultID: String?
    var selectedCategory: OnePasswordCategory?

    @ObservationIgnored private var loadTask: Task<Void, Never>?

    var vaults: [OnePasswordVault] {
        var seen: Set<String> = []
        var result: [OnePasswordVault] = []
        for item in items where seen.insert(item.vault.id).inserted {
            result.append(item.vault)
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var primaryAccountUUID: String? {
        accounts.first?.accountUUID
    }

    func probeEnvironment(customPath: String?) {
        isAppInstalled = OnePasswordClient.isDesktopAppInstalled
        guard let executable = OnePasswordClient.locateExecutable(customPath: customPath) else {
            cliVersion = nil
            status = .missingCLI
            return
        }
        Task { [weak self] in
            let version = await OnePasswordClient.cliVersion(executable: executable)
            let fetchedAccounts = try? await OnePasswordClient.listAccounts(executable: executable)
            guard let self else { return }
            self.cliVersion = version
            if let fetchedAccounts {
                self.accounts = fetchedAccounts
            }
        }
    }

    func loadIfNeeded(customPath: String?, force: Bool = false) {
        if !force, status == .ready, !items.isEmpty { return }
        if status == .loading && !force { return }
        isAppInstalled = OnePasswordClient.isDesktopAppInstalled
        guard let executable = OnePasswordClient.locateExecutable(customPath: customPath) else {
            cliVersion = nil
            status = .missingCLI
            return
        }
        loadTask?.cancel()
        status = .loading
        loadTask = Task { [weak self] in
            guard let self else { return }
            let version = await OnePasswordClient.cliVersion(executable: executable)
            guard !Task.isCancelled else { return }
            self.cliVersion = version
            do {
                let accs = (try? await OnePasswordClient.listAccounts(executable: executable)) ?? []
                guard !Task.isCancelled else { return }
                self.accounts = accs
                let accountFlag = accs.count == 1 ? accs[0].accountUUID : nil
                let fetched = try await OnePasswordClient.listItems(
                    executable: executable, account: accountFlag)
                guard !Task.isCancelled else { return }
                self.items = fetched
                self.lastRefreshedAt = .now
                self.status = .ready
            } catch let failure as OnePasswordClient.Failure {
                guard !Task.isCancelled else { return }
                switch failure {
                case .cliNotFound: self.status = .missingCLI
                case .appIntegrationDisabled: self.status = .needsAppIntegration
                default: self.status = .error(failure.localizedDescription)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.status = .error(error.localizedDescription)
            }
        }
    }

    /// Immediately clears all cached vault metadata from RAM.
    func clearAll() {
        loadTask?.cancel()
        loadTask = nil
        items = []
        selectedVaultID = nil
        selectedCategory = nil
        lastRefreshedAt = nil
        status = .idle
    }
}
