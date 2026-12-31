#!/usr/bin/env python3
"""Run with: python3 Tools/PackageChecks/test_off_screen.py"""
import unittest

from off_screen import looked_at, problems

TEST = "Packages/A/Tests/ATests/A.swift"


class OffScreen(unittest.TestCase):
    def test_what_could_be_seen_or_felt_is_found(self):
        for line in [
            "window.orderFrontRegardless()", "window.orderBack(nil)", "window.order(.above, relativeTo: 0)",
            "window.makeKeyAndOrderFront(nil)", "let window = NSWindow(contentRect: .zero)", "let panel = NSPanel()",
            "let popover = NSPopover()", "NSAlert().runModal()", "window.beginSheet(other)", "menu.popUp(positioning: nil, at: .zero, in: nil)",
            "NSApp.setActivationPolicy(.regular)", "NSApplication.shared.activate()", "window.makeKey()", "struct Try: App {",
            "NSApplication.shared.run()", "let board = NSPasteboard.general", "page.readSelection(from: .general)",
            "NSPasteboard(name: .find)", "[window orderFront:nil];", "NSWorkspace.shared.open(url)",
        ]:
            self.assertEqual([number for number, _ in problems(TEST, "import AppKit\n" + line)][:1], [2], line)
        for line in ["osascript -e 'beep'", "open -a TextEdit", "echo x | pbcopy", "screencapture x.png"]:
            self.assertTrue(problems("Tools/a.sh", line), line)

    def test_everything_else_is_left_alone(self):
        for line in [
            "// window.orderFrontRegardless()", "let window = NSWindow.forTest(size)", "func look(_ window: NSWindow) {",
            "NSLayoutConstraint.activate([])", "Notification(name: NSPopover.willCloseNotification, object: popover)",
            "SystemLanguageModel(useCase: .general)", "NSPasteboard(name: .init(\"mine\"))", "page.readSelection(from: .ofTests)",
            "#expect(names.sorted(by: order))",
        ]:
            self.assertEqual(problems(TEST, line), [], line)
        self.assertEqual(problems("Tools/a.py", "with open(path) as file:\n# pbcopy"), [])

    def test_a_comment_over_several_lines_keeps_the_count(self):
        self.assertEqual([number for number, _ in problems(TEST, "/* a\n b */\nwindow.orderFront(nil)")], [3])

    def test_a_window_on_a_screen_has_to_be_announced(self):
        self.assertTrue(problems(TEST, "window.bringOntoScreen()"))
        self.assertEqual(problems(TEST, "@Suite(.needsScreen)\nwindow.bringOntoScreen()"), [])

    def test_tests_and_programs_are_looked_at_and_the_app_is_not(self):
        paths = [
            TEST, "Packages/A/Sources/A/A.swift", "Packages/A/Sources/TryA/main.swift", "Packages/A/Sources/TryA/Other.swift",
            "Packages/A/Sources/Tool/Tool.swift", "Tools/Reading/main.swift", "Tools/check.py", "Packages/A/Tests/ATests/a.json",
            "Packages/ProjectEditor/Tests/OffScreen/OffScreen.m",
        ]
        self.assertEqual(looked_at(paths, lambda path: path.endswith("/Tool.swift")), [
            TEST, "Packages/A/Sources/TryA/main.swift", "Packages/A/Sources/TryA/Other.swift", "Packages/A/Sources/Tool/Tool.swift",
            "Tools/Reading/main.swift", "Tools/check.py",
        ])


if __name__ == "__main__":
    unittest.main()
