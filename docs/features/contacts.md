# Contacts

Search Contacts finds a person and emails, calls, FaceTimes or messages them, or copies an address or
number. It has its own Settings pane.

## Invariants

- **Off by default, and the switch is consent.** `contactsEnabled` hides the command while off, is
  never carried by a backup or `settings.json`, and switching it off drops every card from memory.
- **Access is asked for only once the feature is on**: when the switch is turned on, or on the first
  search if macOS still has no answer. Denied, the command explains and offers System Settings.
- **The address book is read once and kept until Contacts reports a change**
  (`CNContactStoreDidChange`); a search filters the copy in memory and never queries again.
- **Nothing leaves the Mac.** The actions only hand `mailto:`, `tel:`, `facetime:`, `imessage:` or
  `addressbook://` URLs to macOS.
- **`Model/` stays Foundation-only**; `ContactsTests` compiles it.

## Behaviour

Rows show the name and the organization (or the first address). ↵ writes to the first email, or calls
the first number when there is none; ⌘↵ opens the card in Contacts; ⌘K lists each email and number
with its own actions. Ranking puts name prefixes first, then word prefixes, then anywhere in the name,
then organization, email, and phone digits (three or more).

With **Show in launcher** on (`contactsShowInLauncher`, off by default), a launcher summon loads the
cards if access is already granted (it never asks), and a query of two characters or more adds a
**Contacts** section of up to three hits after Files. ↵, ⌘↵ and ⌘K behave as on Search Contacts.
Contact rows are not `AppEntry`s, so they carry no alias, learned ranking or Hide from Search.

## Layout

| Path                                  | Role                                      |
| ------------------------------------- | ----------------------------------------- |
| `Model/ContactCard.swift`             | The card, ranking, and the action URLs    |
| `Service/ContactsStore.swift`         | Access, the cached fetch, change tracking |
| `UI/ContactsCoordinator.swift`        | Feature gate, permission flow, actions    |
| `UI/ContactsScreen.swift`             | The palette screen                        |
| `Settings/ContactsSettingsView.swift` | The switch, access status, commands       |
