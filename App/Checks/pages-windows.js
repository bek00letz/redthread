// Says when an app with one of the given identifiers has a window on screen, until it is stopped. For pages-trial.sh.
// It reads which app a window belongs to, where it is and how solid it is. No titles and no pictures, so macOS has
// nothing to ask about.
//
//   there 123               a window that was there from the start
//   ready                   from here on, others are told
//   seen 456 2.31 800x600   its number, the seconds since the start, its size
ObjC.import("AppKit")
ObjC.import("CoreGraphics")

function run(wanted) {
  const out = $.NSFileHandle.fileHandleWithStandardOutput
  const say = line => out.writeData($(line + "\n").dataUsingEncoding($.NSUTF8StringEncoding))
  const owners = {}
  const owner = id => {
    if (!(id in owners)) {
      const app = $.NSRunningApplication.runningApplicationWithProcessIdentifier(id)
      owners[id] = app.isNil() || app.bundleIdentifier.isNil() ? "" : app.bundleIdentifier.js
    }
    return owners[id]
  }
  // Windows count from the top of the first screen, screens from its bottom.
  const screens = () => {
    const all = $.NSScreen.screens, found = []
    const height = all.objectAtIndex(0).frame.size.height
    for (let index = 0; index < all.count; index++) {
      const frame = all.objectAtIndex(index).frame
      found.push({ x: frame.origin.x, y: height - frame.origin.y - frame.size.height, w: frame.size.width, h: frame.size.height })
    }
    return found
  }
  const onScreen = $.kCGWindowListOptionOnScreenOnly | $.kCGWindowListExcludeDesktopElements
  const windows = () => {
    const list = ObjC.castRefToObject($.CGWindowListCopyWindowInfo(onScreen, 0)), found = [], places = screens()
    if (list.isNil() || list.count == 0) throw new Error("The window list can't be read")
    for (let index = 0; index < list.count; index++) {
      const window = list.objectAtIndex(index), value = key => window.objectForKey(key).js
      if (!wanted.includes(owner(value("kCGWindowOwnerPID"))) || value("kCGWindowAlpha") == 0) continue
      const bounds = window.objectForKey("kCGWindowBounds"), side = key => bounds.objectForKey(key).js
      const x = side("X"), y = side("Y"), w = side("Width"), h = side("Height")
      if (places.some(p => x < p.x + p.w && x + w > p.x && y < p.y + p.h && y + h > p.y)) {
        found.push({ number: value("kCGWindowNumber"), size: Math.round(w) + "x" + Math.round(h) })
      }
    }
    return found
  }
  const start = Date.now(), before = new Set(windows().map(window => window.number))
  before.forEach(number => say("there " + number))
  say("ready")
  // Whoever started it stops it. This is for when that never happens.
  while (Date.now() - start < 30 * 60 * 1000) {
    for (const window of windows()) {
      if (!before.has(window.number)) say("seen " + window.number + " " + ((Date.now() - start) / 1000).toFixed(2) + " " + window.size)
    }
    delay(0.05)
  }
}
