import AppKit
import ImageIO
import Observation
import ProjectFile
import ProjectModel
import ProjectSession
import SwiftUI

/// The pictures that are not in the book any more, to choose which ones the file should let go of.
final class FreeUpSpace: NSHostingController<SparePicturesView> {
    /// - Parameter remove: takes the chosen ones out of the file. If that fails it says why and returns false.
    init(_ pictures: [SparePicture], in session: ProjectSession, remove: @escaping ([SparePicture]) async -> Bool) {
        let model = SparePicturesModel(pictures, session.packageOfPictures, remove)
        super.init(rootView: SparePicturesView(model: model))
        sizingOptions = .preferredContentSize
        model.onDone = { [weak self] in self?.dismiss(nil) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

@Observable
final class SparePicturesModel {
    let pictures: [SparePicture]
    /// Nothing at first, because removing can't be undone.
    var chosen: Set<AssetName> = []
    private(set) var isBusy = false
    /// Only after a moment, so that nothing flashes.
    private(set) var showsBusySign = false
    @ObservationIgnored var onDone: () -> Void = {}
    @ObservationIgnored private let package: ProjectPackage
    @ObservationIgnored private let onRemove: ([SparePicture]) async -> Bool

    init(_ pictures: [SparePicture], _ package: ProjectPackage, _ onRemove: @escaping ([SparePicture]) async -> Bool) {
        self.pictures = pictures
        self.package = package
        self.onRemove = onRemove
    }

    var chosenPictures: [SparePicture] { pictures.filter { chosen.contains($0.name) } }

    var isEveryChosen: Bool {
        get { chosen.count == pictures.count }
        set { chosen = newValue ? Set(pictures.map(\.name)) : [] }
    }

    subscript(name: AssetName) -> Bool {
        get { chosen.contains(name) }
        set { if newValue { chosen.insert(name) } else { chosen.remove(name) } }
    }

    func remove() {
        guard !isBusy, !chosen.isEmpty else { return }
        isBusy = true
        let sign = Task {
            try await Task.sleep(for: .milliseconds(700))
            showsBusySign = true
        }
        Task {
            let isDone = await onRemove(chosenPictures)
            sign.cancel()
            if isDone { return onDone() }
            showsBusySign = false
            isBusy = false
        }
    }

    /// Small, and read away from the main thread. Nil if it can't be read.
    func preview(_ name: AssetName) async -> CGImage? {
        struct Loaded: @unchecked Sendable { var image: CGImage? }
        let package = package
        return await Task.detached(priority: .userInitiated) {
            guard let data = try? package.picture(name), let source = CGImageSourceCreateWithData(data as CFData, nil) else { return Loaded() }
            return Loaded(image: CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 144,
            ] as CFDictionary))
        }.value.image
    }
}

struct SparePicturesView: View {
    @Bindable var model: SparePicturesModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Free up space").font(.headline)
                Text("These pictures aren’t in the book any more. The project’s file still has them.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(model.pictures) { picture in
                        SparePictureRow(picture: picture, model: model)
                            .overlay(alignment: .bottom) {
                                if picture.id != model.pictures.last?.id { Divider().padding(.leading, SparePictureRow.textStart) }
                            }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            // Up to five are shown whole, and more can be scrolled.
            .frame(height: CGFloat(min(model.pictures.count, 5)) * SparePictureRow.height)
            .background(.quinary)
            .clipShape(.rect(cornerRadius: 10, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.separator, lineWidth: 0.5) }
            HStack {
                Toggle("Choose all", isOn: $model.isEveryChosen)
                Spacer()
                Text(sum).foregroundStyle(.secondary).monospacedDigit()
            }
            .disabled(model.isBusy)
            Text("The older versions keep the captions and show a note in place of each picture. This can’t be undone.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                ProgressView().controlSize(.small).opacity(model.showsBusySign ? 1 : 0).accessibilityHidden(!model.showsBusySign)
                Spacer()
                Button("Cancel", role: .cancel) { model.onDone() }.keyboardShortcut(.cancelAction).disabled(model.isBusy)
                Button(title, role: .destructive) { model.remove() }.disabled(model.chosen.isEmpty || model.isBusy)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private var title: String {
        switch model.chosen.count {
        case 0: "Remove"
        case 1: "Remove 1 picture"
        case let count: "Remove \(count) pictures"
        }
    }

    private var sum: String {
        model.chosen.isEmpty ? "Nothing chosen" : "Frees \(model.chosenPictures.bytes.formatted(.byteCount(style: .file)))"
    }
}

private struct SparePictureRow: View {
    let picture: SparePicture
    let model: SparePicturesModel
    @State private var preview: CGImage?
    @State private var isRead = false
    @Environment(\.accessibilityReduceMotion) private var isMotionReduced

    static let height: CGFloat = 56
    /// Where the words begin: the edge, the checkbox, the picture and the space between them.
    static let textStart: CGFloat = 12 + 16 + 12 + 48 + 12

    var body: some View {
        HStack(spacing: 12) {
            // The words beside it belong to the row, or the checkbox would keep to their first line.
            Toggle(spoken, isOn: Bindable(model)[picture.name]).toggleStyle(.checkbox).labelsHidden().frame(width: 16)
            HStack(spacing: 12) {
                thumbnail
                Text(picture.versionWords).lineLimit(2)
                Spacer(minLength: 0)
                Text(size).foregroundStyle(.secondary).monospacedDigit()
            }
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .frame(height: Self.height)
        .contentShape(.rect)
        .onTapGesture { if !model.isBusy { model[picture.name].toggle() } }
        .disabled(model.isBusy)
        .help(picture.allVersions())
        .task {
            let found = await model.preview(picture.name)
            withAnimation(isMotionReduced ? nil : .spring(duration: 0.25)) {
                preview = found
                isRead = true
            }
        }
    }

    private var size: String { picture.bytes.formatted(.byteCount(style: .file)) }
    private var spoken: String { "Picture, \(size), \(picture.versionWords)" }

    private var thumbnail: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.quaternary)
            if let preview {
                Image(decorative: preview, scale: 2).resizable().scaledToFill().transition(.opacity)
            } else if isRead {
                Image(systemName: "photo").foregroundStyle(.secondary)
            }
        }
        .frame(width: 48, height: 40)
        .clipShape(.rect(cornerRadius: 6, style: .continuous))
    }
}
