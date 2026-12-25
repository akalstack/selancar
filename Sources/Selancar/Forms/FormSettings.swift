import SelancarEngine
import SwiftUI

/// What is filled into forms. Part of Settings > Passwords. Nothing here is ever given to AI.
struct FormSettings: View {
    let engine: any FormEngine
    @State private var forms = SavedForms()
    @State private var address: SavedAddress?
    @State private var card: SavedCard?

    var body: some View {
        Section {
            ForEach(forms.addresses) { item in
                SavedFormRow(symbol: "house", title: item.title, detail: item.title == item.place ? "" : item.place) {
                    address = item
                } delete: {
                    delete(item.id)
                }
            }
            SettingRow(say("Addresses"), say("With phone and email. Offered in forms, and saved only after you say yes")) {
                Button(say("Add…")) { address = SavedAddress() }.accessibilityLabel(say("Add an address"))
            }
        } header: {
            Text(say("Addresses"))
        }
        .task { await refresh() }
        .sheet(item: $address) { item in AddressEditor(engine: engine, address: item) { await refresh() } }
        Section {
            ForEach(forms.cards) { item in
                SavedFormRow(symbol: "creditcard", title: item.title, detail: Self.detail(of: item)) {
                    card = item
                } delete: {
                    delete(item.id)
                }
            }
            SettingRow(
                say("Payment cards"), say("Touch ID or the password of the Mac each time. The code on the back is never saved")
            ) {
                Button(say("Add…")) { card = Self.newCard() }.accessibilityLabel(say("Add a payment card"))
            }
        } header: {
            Text(say("Payment cards"))
        }
        .sheet(item: $card) { item in CardEditor(engine: engine, card: item) { await refresh() } }
    }

    static func detail(of card: SavedCard) -> String {
        [card.holder, String(format: "%02d/%d", card.month, card.year)].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private static func newCard() -> SavedCard {
        var card = SavedCard()
        card.year = Calendar(identifier: .gregorian).component(.year, from: .now) + 1
        return card
    }

    private func refresh() async { forms = (try? await engine.savedForms()) ?? SavedForms() }

    private func delete(_ id: String?) {
        guard let id else { return }
        engine.deleteForm(id)
        forms.addresses.removeAll { $0.id == id }
        forms.cards.removeAll { $0.id == id }
    }
}

private struct SavedFormRow: View {
    let symbol: String
    let title: String
    let detail: String
    let edit: () -> Void
    let delete: () -> Void
    @State private var isAsking = false

    var body: some View {
        HStack(spacing: 10) {
            Sign(symbol).foregroundStyle(Theme.symbol).frame(width: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Theme.ink).lineLimit(1)
                if !detail.isEmpty { Text(detail).words(12).foregroundStyle(Theme.quiet).lineLimit(1) }
            }
            Spacer(minLength: 0)
            Button(say("Edit…"), action: edit).accessibilityLabel(say("Edit \(title)"))
            Button(say("Delete…")) { isAsking = true }.accessibilityLabel(say("Delete \(title)"))
        }
        .confirmationDialog(say("Delete \(title)?"), isPresented: $isAsking) {
            Button(say("Delete"), role: .destructive, action: delete)
        } message: {
            Text(say("This cannot be undone."))
        }
    }
}

private struct AddressEditor: View {
    let engine: any FormEngine
    @State var address: SavedAddress
    let saved: () async -> Void
    @State private var problem: String?
    @State private var isBusy = false
    @Environment(\.dismiss) private var dismiss

    private static let countries: [(code: String, name: String)] = Locale.Region.isoRegions
        .filter { $0.identifier.count == 2 && $0.subRegions.isEmpty }
        .compactMap { region in Locale.current.localizedString(forRegionCode: region.identifier).map { (region.identifier, $0) } }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

    var body: some View {
        SheetForm(title: address.id == nil ? say("Add an address") : say("Change the address"), width: 440) {
            Section {
                SettingField(say("Name"), text: $address.name)
                SettingField(say("Company"), text: $address.company)
                SettingField(say("Street and number"), text: $address.street)
                SettingField(say("Postal code"), text: $address.postal).autocorrectionDisabled()
                SettingField(say("City"), text: $address.city)
                SettingField(say("State or province"), text: $address.state)
                SettingPicker(say("Country"), selection: $address.country) {
                    ForEach(Self.countries, id: \.code) { Text($0.name).tag($0.code) }
                }
                SettingField(say("Phone"), text: $address.phone).autocorrectionDisabled()
                SettingField(say("Email"), text: $address.email).autocorrectionDisabled()
            } footer: {
                if let problem { Text(problem).modifier(SettingsFooter()).foregroundStyle(Theme.warning) }
            }
        } buttons: {
            Spacer()
            Button(say("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            Button(say("Save")) { save() }.buttonStyle(.main).keyboardShortcut(.defaultAction).disabled(isBusy)
        }
        .onAppear { if address.country.isEmpty { address.country = Locale.current.region?.identifier ?? "US" } }
    }

    private func save() {
        isBusy = true
        Task {
            do throws(PageControlError) {
                try await engine.save(address)
                await saved()
                dismiss()
            } catch { problem = error.reason }
            isBusy = false
        }
    }
}

private struct CardEditor: View {
    let engine: any FormEngine
    @State var card: SavedCard
    let saved: () async -> Void
    @State private var number = ""
    @State private var problem: String?
    @State private var isBusy = false
    @Environment(\.dismiss) private var dismiss

    private var isNew: Bool { card.id == nil }

    var body: some View {
        let now = Calendar(identifier: .gregorian).component(.year, from: .now)
        SheetForm(title: isNew ? say("Add a payment card") : card.title, width: 440) {
            Section {
                if isNew { SettingField(say("Card number"), text: $number).autocorrectionDisabled() }
                SettingField(say("Name on the card"), text: $card.holder).autocorrectionDisabled()
                SettingPicker(say("Month"), selection: $card.month) {
                    ForEach(1...12, id: \.self) { Text(String(format: "%02d", $0)).tag($0) }
                }
                SettingPicker(say("Year"), selection: $card.year) {
                    ForEach(min(card.year, now)...(now + 20), id: \.self) { Text(String($0)).tag($0) }
                }
            } footer: {
                Text(problem ?? say("Do not write down the code on the back here. Selancar never asks for it."))
                    .modifier(SettingsFooter()).foregroundStyle(problem == nil ? Theme.quiet : Theme.warning)
            }
        } buttons: {
            Spacer()
            Button(say("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            Button(say("Save")) { save() }.buttonStyle(.main).keyboardShortcut(.defaultAction)
                .disabled(isBusy || (isNew && number.isEmpty))
        }
        // Neither a recording nor a shared screen shows the number.
        .background(HiddenFromRecording(isHidden: isNew))
    }

    private func save() {
        isBusy = true
        Task {
            do throws(PageControlError) {
                try await engine.save(card, number: isNew ? Secret(number.filter(\.isNumber)) : nil)
                await saved()
                dismiss()
            } catch { problem = error.reason }
            isBusy = false
        }
    }
}
