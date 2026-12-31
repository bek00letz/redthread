import OnlineModels
import SwiftUI

/// Adding a model: a list of services, then the key and the model on one page.
public struct AddModelPage: View {
    @Bindable var adding: Adding
    @FocusState private var focus: Field?
    @Environment(\.accessibilityReduceMotion) private var isMotionReduced

    private enum Field { case name, address, key }

    public init(_ adding: Adding) { self.adding = adding }

    public var body: some View {
        Group {
            switch adding.stage {
            case .services: services
            case .details: details
            }
        }
        .animation(isMotionReduced ? nil : .spring(duration: 0.3), value: adding.stage)
        .animation(isMotionReduced ? nil : .spring(duration: 0.3), value: adding.words?.title)
        .onDisappear { adding.clear() }
    }

    // MARK: Which service

    private var services: some View {
        Sheet {
            VStack(alignment: .leading, spacing: 16) {
                SheetTitle(title: "Add a model", below: "A model reads along and suggests. You decide, and nothing here needs one.")
                if let use = adding.appleUse {
                    VStack(alignment: .leading, spacing: 6) {
                        Heading("On this Mac. Nothing leaves it.")
                        Rows(haveSigns: true) {
                            HStack(spacing: 12) {
                                Sign(name: "desktopcomputer")
                                TwoLines(title: "Apple’s model", below: "Comes with macOS. Good for names and short passages.")
                                Spacer(minLength: 8)
                                Text(use).words(.callout).foregroundStyle(Color.quiet)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Heading("Online, with a key of your own. You are asked before a book is sent.")
                    Rows(haveSigns: true) {
                        ForEach(adding.services, id: \.address) { service in
                            ServiceRow(sign: "network", name: service.name, below: Self.models[service.address] ?? "") { adding.choose(service) }
                        }
                        ServiceRow(sign: "ellipsis.circle", name: "Another service", below: "Most others work too, with their address and a key") { adding.choose(nil) }
                    }
                }
            }
        } foot: {
            Spacer()
            Button("Cancel", role: .cancel) { adding.cancel() }.buttonStyle(QuietButtonStyle()).keyboardShortcut(.cancelAction)
        }
    }

    /// What people know them by.
    private static let models = Dictionary(uniqueKeysWithValues: zip(Service.known.map(\.address), ["Claude", "GPT"]))

    // MARK: The key and the model

    private var details: some View {
        Sheet {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    SheetTitle(title: title, below: introduction)
                    if let page = adding.service?.keysPage { Link("Open the page for keys", destination: page).buttonStyle(WordsButtonStyle()) }
                }
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 10) {
                    if adding.isOther {
                        row("Name") { TextField("Name", text: $adding.name, prompt: Text("Shown in the app")).focused($focus, equals: .name) }
                        row("Address") {
                            VStack(alignment: .leading, spacing: 4) {
                                TextField("Address", text: $adding.address, prompt: Text(verbatim: "https://models.example/v1")).focused($focus, equals: .address)
                                if !adding.address.isEmpty, adding.currentService == nil { note("Only secure addresses work. They begin with https.") }
                            }
                        }
                    }
                    row("Key") {
                        if adding.usesKeptKey {
                            HStack {
                                Text("In your Mac’s keychain")
                                Spacer()
                                Button("Use another") { adding.useAnotherKey(); focus = .key }.buttonStyle(WordsButtonStyle())
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 4) {
                                // Dots from the first letter on. It is emptied when it was kept, and never filled again.
                                SecureField("Key", text: $adding.key, prompt: Text("Paste it here")).focused($focus, equals: .key).onSubmit { adding.go() }
                                note("Kept in your Mac’s keychain. Never in a book.")
                            }
                        }
                    }
                    if !adding.found.isEmpty, !adding.isReplacing { row("Model") { modelMenu } }
                }
                .textFieldStyle(.roundedBorder)
                if let words = adding.words { result(words).transition(.opacity) }
            }
        } foot: {
            if !adding.isReplacing { Button("Back") { adding.back() }.buttonStyle(QuietButtonStyle()).disabled(adding.isAdding) }
            Spacer()
            Button("Cancel", role: .cancel) { adding.cancel() }.buttonStyle(QuietButtonStyle()).keyboardShortcut(.cancelAction)
            Button(mainButton) { adding.go() }.buttonStyle(MainButtonStyle()).keyboardShortcut(.defaultAction).disabled(!adding.canAdd && !adding.canCheck)
        }
        .onAppear { focus = adding.isOther ? .name : .key }
    }

    /// Nothing goes anywhere before it is pressed, so it says what it does next.
    private var mainButton: String {
        guard case .works = adding.check else { return "Check" }
        return adding.isReplacing ? "Replace" : "Add"
    }

    private var title: String {
        if adding.isReplacing { return "Another key for \(adding.service?.name ?? "")" }
        return adding.service?.name ?? "Another service"
    }

    private var introduction: String {
        if adding.isReplacing { return "It takes the place of the one in your keychain as soon as it works." }
        guard let service = adding.service else { return "Its address stands in the service’s own instructions, often as “base URL”. The key goes only there." }
        // The two things people pay for have one name, and only one of them works here.
        let apart = service.address == Service.known[0].address ? "a Claude subscription" : "a ChatGPT subscription"
        return "Make a key on \(service.name)’s site and paste it here. It is paid by use, apart from \(apart)."
    }

    private func row(_ name: String, @ViewBuilder _ content: () -> some View) -> some View {
        GridRow {
            Text(name).gridColumnAlignment(.trailing).accessibilityHidden(true)
            content().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func note(_ words: String) -> some View {
        Text(words).words(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
    }

    /// The Mac's own menu: with forty in it, typing the first letters finds one. As wide as the field, and a longer name is cut in
    /// its middle, where the names of models differ least.
    private var modelMenu: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("Model", selection: Binding(get: { adding.chosen?.id ?? "" }, set: { adding.choose($0) })) {
                ForEach(adding.found, id: \.id) { Text($0.name).tag($0.id) }
            }
            .labelsHidden()
            .truncationMode(.middle)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(adding.chosen?.name ?? "")
            note(adding.found.count == 1 ? "The only one with this key." : "\(adding.found.count.formatted()) models with this key, the newest first.")
        }
    }

    private func result(_ words: (title: String, text: String)) -> some View {
        Rows(haveSigns: true) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                switch adding.check {
                case .looking, .trying: AfterAMoment { ProgressView().controlSize(.small) }.frame(width: 24)
                case .works(let result): Sign(name: result.isGoodForTies ? "checkmark.circle.fill" : "checkmark.circle")
                default: Sign(name: "exclamationmark.circle")
                }
                VStack(alignment: .leading, spacing: 8) {
                    TwoLines(title: words.title, below: words.text)
                    if case .problem = adding.check {
                        HStack(spacing: 16) {
                            if let page = adding.page { Link("Open their site", destination: page) }
                            Button("Try again") { adding.again() }
                        }
                        .buttonStyle(WordsButtonStyle())
                    }
                    if case .keyOf(let owner) = adding.check, !adding.isReplacing {
                        Button("Use it for \(owner.name)") { adding.chooseOwner() }.buttonStyle(WordsButtonStyle())
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .onChange(of: words.title, initial: true) { AccessibilityNotification.Announcement("\(words.title). \(words.text)").post() }
    }
}

private struct ServiceRow: View {
    let sign: String, name: String, below: String
    let onPress: () -> Void
    @State private var isPointedAt = false

    var body: some View {
        Button(action: onPress) {
            HStack(spacing: 12) {
                Sign(name: sign)
                TwoLines(title: name, below: below)
                Spacer(minLength: 8)
                Image(systemName: "chevron.forward").words(.caption1, .semibold).foregroundStyle(Color.quiet).accessibilityHidden(true)
            }
            // 24 for the words and 10 above and below, which `Rows` adds, make a target of 44.
            .frame(minHeight: 24)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .opacity(isPointedAt ? 0.75 : 1)
        .onHover { isPointedAt = $0 }
    }
}
