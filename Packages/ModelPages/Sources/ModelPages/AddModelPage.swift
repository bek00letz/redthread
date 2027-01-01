import AppKit
import OnlineModels
import ProjectEditor
import SwiftUI

/// Adding a model: a list of services, then the key and the model on one page.
public struct AddModelPage: View {
    @Bindable var adding: Adding
    @FocusState private var focus: Place?
    @Environment(\.wordScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var isMotionReduced

    /// The fields see to themselves.
    private enum Place { case firstService, main }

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
                if adding.appleUse != nil || !adding.programs.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        // A program here can have models that run elsewhere, and those ask like everybody online.
                        Heading(adding.programs.isEmpty ? "On this Mac. Nothing leaves it." : "On this Mac. You are asked before anything leaves it.")
                        Rows(haveSigns: true) {
                            if let use = adding.appleUse {
                                HStack(spacing: 12) {
                                    Sign(name: "desktopcomputer")
                                    TwoLines(title: "Apple’s model", below: "Comes with macOS. Good for names and short passages.")
                                    Spacer(minLength: 8)
                                    Text(use).words(.callout).foregroundStyle(Color.quiet)
                                }
                                .accessibilityElement(children: .combine)
                            }
                            ForEach(adding.programs, id: \.service.address) { program in
                                ProgramRow(service: program.service, standing: program.standing) { adding.press(program.service) }
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Heading("Online, with a key of your own. You are asked before a book is sent.")
                    Rows(haveSigns: true) {
                        ForEach(adding.services, id: \.address) { service in
                            ServiceRow(sign: "network", name: service.name, below: service.words?.models ?? "") { adding.choose(service) }
                                .focused($focus, equals: service.address == adding.services.first?.address ? .firstService : nil)
                        }
                        ServiceRow(sign: "ellipsis.circle", name: "Another service", below: "Most others work too, with their address and a key") { adding.choose(nil) }
                    }
                }
            }
        } foot: {
            Spacer()
            Button("Cancel", role: .cancel) { adding.cancel() }.buttonStyle(QuietButtonStyle()).keyboardShortcut(.cancelAction)
        }
        .begins($focus, at: .firstService)
        .task { await adding.lookAround() }
    }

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
                        row("Name") { field("Name", $adding.name, "Shown in the app", start: 0) }
                        row("Address") {
                            VStack(alignment: .leading, spacing: 4) {
                                field("Address", $adding.address, "https://models.example/v1")
                                if !adding.address.isEmpty, adding.currentService == nil { note("Only secure addresses work. They begin with https.") }
                            }
                        }
                    }
                    if !adding.isProgram { row("Key") {
                        if adding.usesKeptKey {
                            HStack {
                                Text("In your Mac’s keychain")
                                Spacer()
                                Button("Use another") { adding.useAnotherKey() }.buttonStyle(WordsButtonStyle())
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 4) {
                                // Dots from the first letter on. It is emptied when it was kept, and never filled again.
                                field("Key", $adding.key, "Paste it here", isSecret: true, start: adding.keyStart)
                                note("Kept in your Mac’s keychain. Never in a book.")
                            }
                        }
                    } }
                    if !adding.found.isEmpty, !adding.isReplacing { row("Model") { modelMenu } }
                }
                if let words = adding.words { result(words).transition(.opacity) }
            }
        } foot: {
            if !adding.isReplacing { Button("Back") { adding.back() }.buttonStyle(QuietButtonStyle()).disabled(adding.isAdding) }
            Spacer()
            Button("Cancel", role: .cancel) { adding.cancel() }.buttonStyle(QuietButtonStyle()).keyboardShortcut(.cancelAction)
            Button(mainButton) { adding.go() }.buttonStyle(MainButtonStyle()).keyboardShortcut(.defaultAction).disabled(!canGo).focused($focus, equals: .main)
        }
        // Without a field there is only the button. It can't have the keyboard while it is looked at, so it gets it back after.
        .onChange(of: hasNoField && canGo, initial: true) { if hasNoField, canGo { DispatchQueue.main.async { focus = .main } } }
    }

    private var hasNoField: Bool { adding.usesKeptKey || adding.isProgram }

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
        if adding.isProgram { return "Pick a model you have there. It is loaded when you press Check, and nothing is downloaded." }
        return "Make a key on \(service.name)’s site and paste it here. \(service.words?.cost ?? "It is paid by use.")"
    }

    private func row(_ name: String, @ViewBuilder _ content: () -> some View) -> some View {
        GridRow {
            Text(name).gridColumnAlignment(.trailing).accessibilityHidden(true)
            content().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var canGo: Bool { adding.canAdd || adding.canCheck }

    private func field(_ name: String, _ text: Binding<String>, _ prompt: String, isSecret: Bool = false, start: Int? = nil) -> some View {
        TypingField(
            name, text: text, prompt: prompt, isSecret: isSecret, start: start, size: (NSFont.preferredFont(forTextStyle: .body).pointSize * scale).rounded(),
            onReturn: { adding.go() }, onEscape: { adding.cancel() }
        )
    }

    private func note(_ words: String) -> some View {
        Text(words).words(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
    }

    /// The Mac's own menu: with forty in it, typing the first letters finds one. As wide as the field, and a longer name is cut in
    /// its middle, where the names of models differ least.
    private var modelMenu: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("Model", selection: Binding(get: { adding.chosen?.id ?? "" }, set: { adding.choose($0) })) {
                ForEach(adding.found, id: \.id) { card in Text(adding.isProgram ? "\(card.title) (\(card.short(memory: adding.memory)))" : card.title).tag(card.id) }
            }
            .labelsHidden()
            .truncationMode(.middle)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(adding.chosen?.title ?? "")
            if let service = adding.service, adding.isProgram {
                if let card = adding.chosen { note(card.long(service, memory: adding.memory)) }
            } else { note(adding.found.count == 1 ? "The only one with this key." : "\(adding.found.count.formatted()) models with this key, the newest first.") }
        }
    }

    private func result(_ words: (title: String, text: String)) -> some View {
        Rows(haveSigns: true) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                switch adding.check {
                case .looking, .trying: AfterAMoment { ProgressView().controlSize(.small) }.frame(width: 24)
                case .works(let result): Sign(name: result.isGoodForChapters ? "checkmark.circle.fill" : "checkmark.circle")
                default: Sign(name: "exclamationmark.circle")
                }
                VStack(alignment: .leading, spacing: 8) {
                    TwoLines(title: words.title, below: words.text)
                    if case .problem = adding.check {
                        HStack(spacing: 16) {
                            if adding.check == .problem(.notOpen), let service = adding.service { Button("Open \(service.name)") { adding.openAndTry() } }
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

/// A program on this Mac that may have models, and what to do if it has none.
private struct ProgramRow: View {
    let service: Service, standing: Standing
    let onPress: () -> Void
    @State private var isPointedAt = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        switch standing {
        case .looking, .opening, .problem: row(nil).accessibilityElement(children: .combine)
        case .models: pressed("chevron.forward", onPress)
        case .empty, .closed: pressed("arrow.up.forward.app", onPress).accessibilityHint("Opens \(service.name)")
        case .missing: pressed("arrow.up.forward", { if let page = service.program?.page { openURL(page) } }).accessibilityHint("Opens their site")
        }
    }

    private func pressed(_ sign: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { row(sign) }.buttonStyle(.plain).opacity(isPointedAt ? 0.75 : 1).onHover { isPointedAt = $0 }
    }

    private func row(_ sign: String?) -> some View {
        HStack(spacing: 12) {
            Sign(name: "shippingbox")
            TwoLines(title: service.name, below: below)
            Spacer(minLength: 8)
            if let sign { Image(systemName: sign).words(.caption1, .semibold).foregroundStyle(Color.quiet).accessibilityHidden(true) }
        }
        .frame(minHeight: 24)
        .contentShape(.rect)
    }

    private var below: String {
        switch standing {
        case .looking: return "Looking whether it is open…"
        case .models(let cards):
            func counted(_ count: Int) -> String { "\(count.formatted()) \(count == 1 ? "model" : "models")" }
            let here = cards.filter { $0.place == .thisMac }.count, online = cards.count - here
            return here == 0 ? "\(counted(online)), online" : online == 0 ? counted(here) : "\(counted(here)), and \(online.formatted()) online"
        case .empty: return service.program?.empty ?? ""
        case .closed: return "It isn’t open. Open it to see its models."
        case .opening: return "Opening…"
        case .missing: return "Runs models on this Mac. It wasn’t found here, and you can get it on their site."
        case .problem(let problem): return problem.words(service, model: "").text
        }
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
