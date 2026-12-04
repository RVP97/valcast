import Contacts
import os

/// The address book, read once on first search and again only after Contacts reports a change.
@MainActor
@Observable
final class ContactsStore {
    enum Access: Sendable {
        case notDetermined
        case granted
        /// Denied or restricted: only System Settings can undo either.
        case denied
    }

    private(set) var cards: [ContactCard] = []
    private(set) var isLoaded = false
    private(set) var access = ContactsStore.currentAccess()
    @ObservationIgnored private var isStale = true
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var changeObserver: NotificationToken?

    nonisolated private static let logger = Logger(subsystem: "com.rovapin.valcast", category: "Contacts")

    /// TCC sends nothing when a grant changes in System Settings, so every use re-reads it.
    func refreshAccess() {
        access = Self.currentAccess()
    }

    func requestAccess() async -> Bool {
        let granted = await Self.request()
        refreshAccess()
        return granted
    }

    /// Loads the cards unless a load is running or nothing has changed since the last one.
    func loadIfNeeded() {
        refreshAccess()
        guard access == .granted, isStale, loading == nil else { return }
        observeChanges()
        isStale = false
        loading = Task {
            let cards = await Self.fetch()
            // `clear()` cancels on switch-off; resuming would read the address book back in.
            guard !Task.isCancelled else { return }
            loading = nil
            guard !isStale else { return loadIfNeeded() }
            self.cards = cards
            isLoaded = true
        }
    }

    /// Drops the copy when the feature is switched off, so no contact stays in memory.
    func clear() {
        loading?.cancel()
        loading = nil
        changeObserver = nil
        cards = []
        isLoaded = false
        isStale = true
    }

    private func observeChanges() {
        guard changeObserver == nil else { return }
        let token = NotificationCenter.default.addObserver(
            forName: .CNContactStoreDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.isStale = true }
        }
        changeObserver = NotificationToken(token, center: .default)
    }

    private static func currentAccess() -> Access {
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .authorized, .limited: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    @concurrent private static func request() async -> Bool {
        (try? await CNContactStore().requestAccess(for: .contacts)) ?? false
    }

    @concurrent private static func fetch() async -> [ContactCard] {
        let keys: [CNKeyDescriptor] = [
            CNContactFormatter.descriptorForRequiredKeys(for: .fullName),
            CNContactOrganizationNameKey as CNKeyDescriptor,
            CNContactEmailAddressesKey as CNKeyDescriptor,
            CNContactPhoneNumbersKey as CNKeyDescriptor,
        ]
        let request = CNContactFetchRequest(keysToFetch: keys)
        request.sortOrder = .userDefault
        var cards: [ContactCard] = []
        do {
            try CNContactStore().enumerateContacts(with: request) { contact, _ in
                if let card = card(contact) { cards.append(card) }
            }
        } catch {
            logger.error("Couldn't read contacts: \(error.localizedDescription, privacy: .public)")
        }
        return cards
    }

    nonisolated private static func card(_ contact: CNContact) -> ContactCard? {
        let fullName = CNContactFormatter.string(from: contact, style: .fullName) ?? ""
        let name = fullName.isEmpty ? contact.organizationName : fullName
        guard !name.isEmpty else { return nil }
        return ContactCard(
            id: contact.identifier, name: name,
            organization: fullName.isEmpty ? "" : contact.organizationName,
            emails: contact.emailAddresses.map { value(label: $0.label, String($0.value)) },
            phones: contact.phoneNumbers.map { value(label: $0.label, $0.value.stringValue) })
    }

    nonisolated private static func value(label: String?, _ value: String) -> ContactCard.Value {
        ContactCard.Value(label: label.map { CNLabeledValue<NSString>.localizedString(forLabel: $0) }, value: value)
    }
}
