#!/usr/bin/env python3
"""Finds closures of the main actor that the system may call on a thread of its own, which ends the app there.

    called_by_system.py <folder with the built modules, such as .../Build/Products/Debug>

A closure written in code of the main actor belongs to it, also when it is handed to a function that says nothing about
threads. Swift can only look when it is called, and ends the app if that is anywhere else. So this asks the compiler
which closures belong to the main actor and follows each to the system function it goes to. Only functions known to call
back on the main thread are fine, and MAIN names them. Used by .github/workflows/app.yml after the app was built.

It doesn't follow a closure that is kept in a property and handed over from there, unless it is handed over as a C
function: those are found wherever they go. Where a function promises Swift what it does, Swift has looked by itself.
"""
import re
import subprocess
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TARGET = "arm64-apple-macos26"

# System functions that call back on the main thread when they are used from there. Look it up in Apple's documentation
# before adding one, and say how it is known.
MAIN = {
    "CATransaction.setCompletionBlock": "runs on the main thread",
    "NSAlert.beginSheetModal": "a sheet is answered on the main thread",
    "NSSavePanel.beginSheetModal": "a sheet is answered on the main thread",
    "NSAnimationContext.runAnimationGroup": "changes are made at once, and the end comes on the main thread",
    "NSDocument.performActivity": "documents wait for each other on the main thread",
    "NSDocument.save": "says it is done on the main thread",
    "NSDocument.autosave": "says it is done on the main thread",
    "NSDocumentController.openDocument": "says it is done on the main thread",
    "NSDocumentController.beginOpenPanel": "a panel is answered on the main thread",
    "NSEvent.addLocalMonitorForEvents": "events are handed out on the main thread",
    "NSLayoutManager.enumerateLineFragments": "calls before it returns",
    "NSLayoutManager.enumerateEnclosingRects": "calls before it returns",
    # The one that can't be seen from here: whoever makes one on the main actor has to give it to DispatchQueue.main.
    "DispatchWorkItem.__allocating_init": "runs on the queue it is given to",
}
ADVICE = ("Write { @Sendable ... in } there, and hop to the main actor inside if it is needed. "
          "If it always calls on the main thread, add it to MAIN in Tools/PackageChecks/called_by_system.py.")

VALUE = re.compile(r"%\d+")
# What hands a function on without calling it.
SAME = re.compile(r"(?:copy_block|copy_value|begin_borrow|move_value|convert_function|thin_to_thick_function|enum|mark_dependence|unchecked_\w+)\b")
# Called before the system function returns, so on the same thread.
AT_ONCE = re.compile(r"(?:convert_escape_to_noescape|copy_block_without_escaping)\b")
THUNK = re.compile(r"T[Rr]\w*$")
APPLY = re.compile(r"\b(?:try_)?apply (?:\[\w+\] )*(%\d+)(?:<.*?>)?\((.*?)\) : (.*)")


class Function:
    def __init__(self, about):
        # Such as: closure #1 in A.b(), loc "/folder/A.swift":12:34, scope 5
        self.name, _, place = (about[0][3:] if about else "?").partition(', loc "')
        self.place = re.sub(r'":(\d+).*', r":\1", place)
        self.is_main = any(line.startswith("// Isolation: global_actor. type: MainActor") for line in about)
        self.inputs, self.values, self.names = [], {}, {}
        self.blocks, self.applies = defaultdict(list), []


def read(text):
    """The functions of a listing by the compiler (-emit-silgen), by their symbols."""
    found, about, now, called = {}, [], None, ""
    for line in text.splitlines():
        if now is None:
            if line.startswith("//"):
                about.append(line)
                continue
            head = re.match(r"sil .*?@(\S+) : .*\{$", line)
            if head:
                now = found[head[1]] = Function(about)
            about = []
            continue
        if line.startswith("}"):
            now = None
            continue
        code = line.partition(', loc "')[0]
        if line.startswith("bb0("):
            now.inputs = re.findall(r"(%\d+) : ", code)
        elif note := re.match(r"\s+// function_ref (.*)", line):
            called = note[1].partition(', loc "')[0]
        elif value := re.match(r"\s+(%\d+) = (.*)", code):
            now.values[value[1]] = value[2]
            if value[2].startswith("function_ref"):
                now.names[value[1]] = called
        elif stored := re.match(r"\s+store (%\d+) to \[\w+\] (%\d+)", code):
            now.blocks[stored[2]].append(stored[1])
        if applied := APPLY.search(code):
            values = VALUE.findall(applied[2])
            takes = parameters(applied[3])
            # What it gives back through memory comes first among the values, and is no parameter.
            now.applies.append((applied[1], [(value, takes[at] if (at := index + len(takes) - len(values)) >= 0 else "") for index, value in enumerate(values)]))
    return found


def parameters(kind):
    """The parameters in the type of a function: $@convention(c) (A, @guaranteed (B, C) -> D) -> E."""
    start = re.match(r"\$(?:@\w+(?:\(.*?\))? )*(?:<.*?> )?\(", kind)
    if not start:
        return []
    found, depth, now = [], 0, ""
    for index in range(start.end(), len(kind)):
        letter = kind[index]
        if letter == ")" and depth == 0:
            break
        if letter == "," and depth == 0:
            found.append(now.strip())
            now = ""
            continue
        depth += letter in "(<[" or -(letter in ")]" or letter == ">" and kind[index - 1] != "-")
        now += letter
    return [*found, now.strip()] if now.strip() else found


def origins(function, value, seen=None):
    """Where a function that is handed over comes from: symbols, and inputs of the function it is handed over in."""
    seen = set() if seen is None else seen
    if value in seen:
        return set()
    seen.add(value)
    if value in function.inputs:
        return {function.inputs.index(value)}
    made = function.values.get(value, "")
    if symbol := re.match(r"function_ref @(\S+) :", made):
        return {symbol[1]}
    parts = VALUE.findall(made)
    if made.startswith("init_block_storage_header"):
        kept = [value for value, made in function.values.items() if re.match(rf"project_block_storage {parts[0]}\b", made)]
        return set().union(*(origins(function, inside, seen) for place in kept for inside in function.blocks[place]))
    if made.startswith("partial_apply") and parts:
        what = origins(function, parts[0], seen)
        # One that only changes the shape of another.
        if any(isinstance(one, str) and THUNK.search(one) for one in what):
            return set().union(*(origins(function, inside, seen) for inside in parts[1:]))
        return what
    if SAME.match(made) and parts:
        return origins(function, parts[0], seen)
    return set()


def api(function, callee):
    """The name of a system function, such as NSAlert.beginSheetModal."""
    made = function.values.get(callee, "")
    if method := re.match(r"(?:objc|class|objc_super|super|witness)_method .*?#([\w.]+)", made):
        return method[1]
    return re.sub(r"^@(?:objc|nonobjc) ", "", function.names.get(callee, "")).split("(")[0]


def problems(functions):
    """(place, closure, system function) for each closure of the main actor that could be called anywhere."""
    # Functions of ours that hand a closure on to the system, with the input it comes in by.
    hands_on, found = {}, {}

    def own(symbol):
        # The entry for C, and what is behind it.
        return functions.get(symbol.removesuffix("To")) or functions.get(symbol)

    def goes_to(function, callee, index, value, takes):
        made = function.values.get(callee, "")
        symbol = re.match(r"function_ref @(\S+) :", made)
        if symbol and symbol[1] in functions:
            return hands_on.get((symbol[1], index), set())
        # Only blocks and C functions. Swift's own closures say themselves what they do with threads.
        is_foreign = "@convention(block)" in takes or "@convention(c)" in takes
        return {api(function, callee)} if made and is_foreign and "@Sendable" not in takes else set()

    changed = True
    while changed:
        changed = False
        for symbol, function in functions.items():
            for callee, values in function.applies:
                for index, (value, takes) in enumerate(values):
                    if AT_ONCE.match(function.values.get(value, "")):
                        continue
                    names = goes_to(function, callee, index, value, takes) - MAIN.keys()
                    if not names:
                        continue
                    for origin in origins(function, value):
                        if isinstance(origin, int):
                            known = hands_on.setdefault((symbol, origin), set())
                            if not names <= known:
                                known |= names
                                changed = True
                        elif (closure := own(origin)) and closure.is_main and "closure #" in closure.name:
                            found.setdefault((closure.place, closure.name), set()).update(names)
    # As a C function it can be called from anywhere, however it gets there.
    for function in functions.values():
        for value, made in function.values.items():
            symbol = re.match(r"function_ref @(\S+)To : \$@convention\(c\)", made)
            if symbol and (closure := functions.get(symbol[1])) and closure.is_main and "closure #" in closure.name:
                handed = [api(function, callee) for callee, values in function.applies if any(symbol[1] + "To" in origins(function, one) for one, _ in values)]
                if not handed or set(handed) - MAIN.keys():
                    found.setdefault((closure.place, closure.name), set()).update(set(handed) - MAIN.keys())
    return sorted((place, name, sorted(names)) for (place, name), names in found.items())


def listing(module, sources, built, *options):
    command = ["xcrun", "swiftc", "-emit-silgen", "-wmo", "-Onone", "-D", "DEBUG", "-swift-version", "6", "-target", TARGET, "-I", str(built),
               "-module-name", module, "-Xllvm", "-sil-print-debuginfo", *options, *map(str, sources)]
    done = subprocess.run(command, capture_output=True, text=True, errors="replace")
    if done.returncode:
        raise SystemExit(f"The compiler could not list {module}:\n" + "\n".join([line for line in done.stderr.splitlines() if "error:" in line][:5]))
    return done.stdout


def modules(built):
    """What the app is made of: each module with its sources and options."""
    for folder in sorted(ROOT.glob("Packages/*/Sources/*")):
        if (built / f"{folder.name}.swiftmodule").exists():
            package = folder.parents[1]
            options = ["-parse-as-library", "-package-name", package.name.lower()]
            if "defaultIsolation(MainActor" in (package / "Package.swift").read_text():
                options += ["-default-isolation", "MainActor"]
            yield folder.name, sorted(folder.rglob("*.swift")), options
    yield "AppShell", sorted((ROOT / "App/Sources").rglob("*.swift")), ["-default-isolation", "MainActor"]


def main(built):
    parts, functions = list(modules(built)), {}
    if len(parts) < 2:
        raise SystemExit(f"No built modules in {built}")
    for name, sources, options in parts:
        functions |= read(listing(name, sources, built, *options))
    found = problems(functions)
    for place, closure, handed in found:
        file, _, line = place.rpartition(":")
        file = file.removeprefix(f"{ROOT}/")
        what = f"{closure} belongs to the main actor and is called by {', '.join(handed) or 'whoever gets this C function'} on any thread. {ADVICE}"
        print(f"{file}:{line}: {what}")
        print(f"::error file={file},line={line}::{what}")
    print(f"{len(parts)} modules and {sum(one.is_main for one in functions.values())} functions of the main actor looked at, {len(found)} problems")
    return 1 if found else 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    sys.exit(main(Path(sys.argv[1]).resolve()))
