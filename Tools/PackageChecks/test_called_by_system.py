#!/usr/bin/env python3
"""Run with: python3 Tools/PackageChecks/test_called_by_system.py

Has the compiler list a small sample, so a new version of Swift that writes its listing differently is noticed here."""
import tempfile
import unittest
from pathlib import Path

from called_by_system import listing, parameters, problems, read

SAMPLE = """
import AppKit

@MainActor final class Page {
    var count = 0
    func show(_ promise: NSFilePromiseReceiver, _ folder: URL, _ memory: UnsafeMutableRawPointer, _ window: NSWindow, _ text: NSAttributedString) {
        _ = CGDataProvider(dataInfo: nil, data: memory, size: 1, releaseData: { _, _, _ in }) // found: CGDataProviderRef.init
        let letGo: CGDataProviderReleaseDataCallback = { _, _, _ in } // found: CGDataProviderRef.init
        _ = CGDataProvider(dataInfo: nil, data: memory, size: 1, releaseData: letGo)
        promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: OperationQueue()) { _, _ in } // found: NSFilePromiseReceiver.receivePromisedFiles
        _ = NSImage(size: .zero, flipped: false) { [weak self] _ in self != nil } // found: NSImage.init
        later(promise, folder) { _, _ in print("done") } // found: NSFilePromiseReceiver.receivePromisedFiles

        promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: OperationQueue()) { @Sendable _, _ in }
        _ = NSImage(size: .zero, flipped: false) { @Sendable _ in true }
        NSAlert().beginSheetModal(for: window) { [weak self] _ in self?.count += 1 }
        DispatchQueue.main.async { self.count += 1 }
        DispatchQueue.global().async { print("elsewhere") }
        text.enumerateAttributes(in: NSRange(location: 0, length: 1)) { _, _, _ in count += 1 }
        _ = [1, 2].map { $0 + count }
        kept { self.count += 1 }
    }

    func later(_ promise: NSFilePromiseReceiver, _ folder: URL, _ done: @escaping (URL, (any Error)?) -> Void) {
        promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: OperationQueue(), reader: done)
    }

    private var all: [() -> Void] = []
    func kept(_ what: @escaping () -> Void) { all.append(what) }
}

func fromNowhere(_ promise: NSFilePromiseReceiver, _ folder: URL) {
    promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: OperationQueue()) { _, _ in }
}
"""


class CalledBySystem(unittest.TestCase):
    def test_the_sample(self):
        for options in [[], ["-default-isolation", "MainActor"]]:
            with tempfile.TemporaryDirectory() as folder:
                file = Path(folder, "Sample.swift")
                file.write_text(SAMPLE)
                found = [(int(place.split(":")[-1]), names) for place, _, names in problems(read(listing("Sample", [file], folder, "-parse-as-library", *options)))]
            wanted = [(number, [line.split("// found: ")[1]]) for number, line in enumerate(SAMPLE.splitlines(), 1) if "// found: " in line]
            if options:
                # There the function outside belongs to the main actor too.
                wanted.append((len(SAMPLE.splitlines()) - 1, ["NSFilePromiseReceiver.receivePromisedFiles"]))
            self.assertEqual(sorted(found), wanted)

    def test_parameters(self):
        for kind, wanted in [
            ("$@convention(c) () -> ()", []),
            ("$@convention(thin) <A, B> (@guaranteed A, @convention(block) (Int, Int) -> B) -> @out B", ["@guaranteed A", "@convention(block) (Int, Int) -> B"]),
            ("$@convention(method) (@callee_guaranteed (Dictionary<A, B>) -> (), C) -> D", ["@callee_guaranteed (Dictionary<A, B>) -> ()", "C"]),
        ]:
            self.assertEqual(parameters(kind), wanted)


if __name__ == "__main__":
    unittest.main()
