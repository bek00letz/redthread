import AppKit
import ProjectFile
import ProjectModel
import ProjectSession

/// Taking pictures out of the file for good. Deleting one in the text needs none of this: older versions keep it.
extension ProjectWindowController {
    /// One picture, wherever it is.
    @objc func removeFromAllVersions(_ sender: Any?) {
        guard let picture = (sender as? NSMenuItem)?.representedObject as? AssetName, window?.attachedSheet == nil else { return }
        split.editor?.finishTyping()
        Task {
            do throws(VersionFailure) {
                ask(try await session.use(of: picture), about: picture)
            } catch {
                explain(error, .removingPictures(1))
            }
        }
    }

    private func ask(_ use: PictureUse, about picture: AssetName) {
        guard let window, window.attachedSheet == nil else { return }
        let alert = use.question.alert
        alert.addButton(withTitle: "Remove").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1B}"
        // Return would be too quick for something that can't be undone.
        alert.buttons[0].keyEquivalent = ""
        alert.beginSheetModal(for: window) { [weak self] answer in
            guard answer == .alertFirstButtonReturn, let self else { return }
            Task {
                if await self.remove([picture], fromBook: true) { self.sayAloud(.pictureRemoved) }
            }
        }
    }

    /// The pictures that only older versions still show, to choose from.
    @objc func freeUpSpace(_ sender: Any?) {
        guard window?.attachedSheet == nil else { return }
        split.editor?.finishTyping()
        Task {
            do throws(VersionFailure) {
                let pictures = try await session.sparePictures()
                guard let window, window.attachedSheet == nil, isWriting else { return }
                if pictures.isEmpty { return [SparePicture].nothing.show(on: window) }
                let sheet = FreeUpSpace(pictures, in: session) { chosen in
                    guard await self.remove(Set(chosen.map(\.name)), fromBook: false) else { return false }
                    self.sayAloud(.madeRoom(chosen.bytes))
                    return true
                }
                split.presentAsSheet(sheet)
            } catch {
                explain(error, .lookingAtPictures)
            }
        }
    }

    /// - Returns: whether they are gone. If not, it was said why.
    private func remove(_ pictures: Set<AssetName>, fromBook: Bool) async -> Bool {
        guard !isRemovingPictures else { return false }
        isRemovingPictures = true
        defer { isRemovingPictures = false }
        do throws(VersionFailure) {
            try await session.removePictures(pictures, fromBook: fromBook)
            return true
        } catch {
            explain(error, .removingPictures(pictures.count))
            return false
        }
    }

    private func explain(_ failure: VersionFailure, _ attempt: VersionFailure.Attempt) {
        guard let window else { return }
        let words = failure.words(attempt, app: Product.name)
        // The list of pictures may still be up. What went wrong with it is said on it.
        words.show(on: window.attachedSheet ?? window)
    }

    private func sayAloud(_ message: Message) {
        say(message)
        NSAccessibility.post(element: window ?? NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: message.text, .priority: NSAccessibilityPriorityLevel.medium.rawValue,
        ])
    }
}
