import SwiftUI
import UIKit

final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        let root = ShareImportView(items: items) { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
        }
        let controller = UIHostingController(rootView: root)
        addChild(controller)
        controller.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controller.view)
        NSLayoutConstraint.activate([
            controller.view.topAnchor.constraint(equalTo: view.topAnchor),
            controller.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            controller.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controller.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        controller.didMove(toParent: self)
    }
}

private func tr(_ dutch: String, _ english: String) -> String {
    Locale.preferredLanguages.first?.hasPrefix("nl") == true ? dutch : english
}

private let paskluisRed = Color(red: 213.0 / 255, green: 27.0 / 255, blue: 70.0 / 255)

private struct ShareImportView: View {
    let items: [NSExtensionItem]
    let close: () -> Void
    @State private var draft: SharedImportDraft?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image("paskluis")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 35, height: 35)
                    .accessibilityHidden(true)
                Text(tr("Bewaar in PasKluis", "Save to PasKluis"))
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(tr("Sluiten", "Close"))
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 7)
            Divider()
            if let draft {
                if draft.codes.isEmpty {
                    VStack(spacing: 20) {
                        Spacer()
                        Image(systemName: "qrcode.viewfinder")
                            .font(.largeTitle)
                            .accessibilityHidden(true)
                        Text(draft.readFailed
                             ? tr("Dit bestand kon niet worden gelezen.", "This file could not be read.")
                             : tr("Geen leesbare QR-code of barcode gevonden.", "No readable QR code or barcode was found."))
                            .multilineTextAlignment(.center)
                        Spacer()
                    }
                    .padding(22)
                    .frame(maxWidth: .infinity)
                } else {
                    ShareReview(draft: draft, close: close)
                }
            } else {
                VStack {
                    Spacer()
                    ProgressView(tr("Bestand lezen…", "Reading file…"))
                    Spacer()
                }
            }
        }
        .background(Color(uiColor: .systemBackground))
        .tint(paskluisRed)
        .task {
            guard draft == nil else { return }
            let result = await SharedFileReader.read(items)
            if !Task.isCancelled { draft = result }
        }
    }
}

private struct ShareReview: View {
    let draft: SharedImportDraft
    let close: () -> Void
    let isQR: Bool
    let codes: [SharedImportCode]
    @State private var selected: Set<Int>
    @State private var name: String
    @State private var date: String
    @State private var gift = false
    @State private var saved = false
    @State private var saveFailed = false

    init(draft: SharedImportDraft, close: @escaping () -> Void) {
        self.draft = draft
        self.close = close
        let hasQR = draft.codes.contains(where: \.isQR)
        isQR = hasQR
        let relevant = draft.codes.filter { $0.isQR == hasQR }
        codes = relevant
        _selected = State(initialValue: hasQR ? Set(relevant.indices) : [0])
        _name = State(initialValue: draft.name)
        _date = State(initialValue: draft.date)
    }

    var body: some View {
        if saved {
            confirmation
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    if !draft.fileName.isEmpty {
                        Label(draft.fileName, systemImage: "doc.text")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if draft.incomplete {
                        Text(tr(
                            "Een deel van het bestand kon niet worden gelezen. Controleer of alle tickets hieronder staan.",
                            "Part of the file could not be read. Check whether all your tickets are listed."
                        ))
                        .font(.footnote)
                    }
                    field(
                        isQR && selected.count > 1 ? tr("Naam QR-set", "QR set name") : tr("Naam", "Name"),
                        value: $name
                    )
                    if isQR {
                        field(tr("Voorgestelde datum", "Suggested date"), value: $date)
                    } else {
                        Picker(tr("Kaarttype", "Card type"), selection: $gift) {
                            Text(tr("Klantenkaart", "Loyalty card")).tag(false)
                            Text(tr("Cadeaukaart", "Gift card")).tag(true)
                        }
                        .pickerStyle(.segmented)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(foundLabel).font(.headline).padding(.bottom, 4)
                        ForEach(codes.indices, id: \.self) { index in
                            ticketRow(index)
                        }
                    }
                    if saveFailed {
                        Text(tr("Bewaren is niet gelukt. Probeer het opnieuw.", "Saving failed. Please try again."))
                            .foregroundStyle(paskluisRed)
                    }
                }
                .padding(18)
            }
            .safeAreaInset(edge: .bottom) {
                action(saveLabel, enabled: !selected.isEmpty, perform: save)
            }
        }
    }

    private var foundLabel: String {
        if !isQR { return tr("Kies de barcode van je kaart", "Choose the barcode for your card") }
        if codes.count == 1 { return tr("1 QR-code gevonden", "1 QR code found") }
        return tr("\(codes.count) QR-codes gevonden", "\(codes.count) QR codes found")
    }

    private var saveLabel: String {
        if gift { return tr("Zet cadeaukaart klaar", "Prepare gift card") }
        if !isQR { return tr("Bewaar kaart", "Save card") }
        if selected.isEmpty { return tr("Selecteer tickets", "Select tickets") }
        if selected.count == 1 { return tr("Bewaar ticket", "Save ticket") }
        return tr("Bewaar \(selected.count) tickets", "Save \(selected.count) tickets")
    }

    private func field(_ label: String, value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.footnote).foregroundStyle(.secondary)
            TextField(label, text: value)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(label)
        }
    }

    private func ticketRow(_ index: Int) -> some View {
        let code = codes[index]
        let active = selected.contains(index)
        return Button {
            if !isQR {
                selected = [index]
            } else if active {
                selected.remove(index)
            } else {
                selected.insert(index)
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: isQR ? "qrcode" : "barcode")
                    .foregroundStyle(paskluisRed)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(isQR ? tr("Ticket \(index + 1)", "Ticket \(index + 1)") : code.value)
                        .lineLimit(2)
                    if !code.seat.isEmpty || code.page > 0 {
                        Text(code.seat.isEmpty ? tr("Pagina \(code.page)", "Page \(code.page)") : code.seat)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: active ? "checkmark.square.fill" : "square")
                    .foregroundStyle(active ? paskluisRed : Color.secondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .foregroundStyle(Color.primary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func action(_ label: String, enabled: Bool = true, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(label)
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity, minHeight: 46)
        }
        .buttonStyle(.borderedProminent)
        .clipShape(Capsule())
        .disabled(!enabled)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(Color(uiColor: .systemBackground))
    }

    private var confirmation: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 44))
                .foregroundStyle(paskluisRed)
                .accessibilityHidden(true)
            Text(gift
                 ? tr("Cadeaukaart klaargezet", "Gift card ready")
                 : isQR && selected.count > 1
                 ? tr("QR-set bewaard", "QR set saved")
                 : isQR ? tr("Ticket bewaard", "Ticket saved") : tr("Kaart bewaard", "Card saved"))
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text(gift
                 ? tr("Open PasKluis om de cadeaukaart af te ronden.", "Open PasKluis to finish adding the gift card.")
                 : tr("Open PasKluis om je import te zien.", "Open PasKluis to see your import."))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 18)
            Spacer()
            action(tr("Gereed", "Done"), perform: close)
        }
    }

    private func save() {
        guard !selected.isEmpty else { return }
        var approvedDraft = draft
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        approvedDraft.name = title.isEmpty ? (isQR ? tr("Ticket", "Ticket") : tr("Kaart", "Card")) : String(title.prefix(80))
        approvedDraft.date = String(date.trimmingCharacters(in: .whitespacesAndNewlines).prefix(50))
        approvedDraft.codes = codes.indices.filter { selected.contains($0) }.map { codes[$0] }
        approvedDraft.approved = true
        approvedDraft.gift = gift
        do {
            try SharedImportInbox.save(approvedDraft)
            saved = true
        } catch {
            saveFailed = true
        }
    }
}
