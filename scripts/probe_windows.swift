#!/usr/bin/env swift
// Usage: swift scripts/probe_windows.swift <bundle-id>
// Run while the target app has ALL windows minimized.
// Requires: Terminal (or whatever runs this) must have Accessibility permission.
import Cocoa
import ApplicationServices

let bundleID = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "com.apple.TextEdit"

guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
    print("ERROR: '\(bundleID)' is not running")
    exit(1)
}

print("Target: \(app.localizedName ?? "?") (\(bundleID)) pid=\(app.processIdentifier)")
print(String(repeating: "-", count: 60))

let el = AXUIElementCreateApplication(app.processIdentifier)

func windowTitle(_ w: AXUIElement) -> String {
    var r: CFTypeRef?
    guard AXUIElementCopyAttributeValue(w, kAXTitleAttribute as CFString, &r) == .success,
          let s = r as? String else { return "<no title>" }
    return s.isEmpty ? "<empty>" : s
}

func windowMinimized(_ w: AXUIElement) -> String {
    var r: CFTypeRef?
    guard AXUIElementCopyAttributeValue(w, kAXMinimizedAttribute as CFString, &r) == .success,
          let val = r else { return "error" }
    if let n = val as? NSNumber { return n.boolValue ? "YES" : "NO" }
    if CFGetTypeID(val) == CFBooleanGetTypeID() {
        return CFBooleanGetValue(unsafeBitCast(val, to: CFBoolean.self)) ? "YES" : "NO"
    }
    return "unknown(\(CFGetTypeID(val)))"
}

func windowSubrole(_ w: AXUIElement) -> String {
    var r: CFTypeRef?
    guard AXUIElementCopyAttributeValue(w, "AXSubrole" as CFString, &r) == .success,
          let s = r as? String else { return "<none>" }
    return s
}

// ── kAXWindowsAttribute ──────────────────────────────────────────────────────
print("\n[1] kAXWindowsAttribute")
var ref: CFTypeRef?
let r1 = AXUIElementCopyAttributeValue(el, kAXWindowsAttribute as CFString, &ref)
if r1 == .success, let wins = ref as? [AXUIElement] {
    print("    count: \(wins.count)")
    for (i, w) in wins.enumerated() {
        print("    [\(i)] subrole=\(windowSubrole(w))  minimized=\(windowMinimized(w))  title=\(windowTitle(w))")
    }
} else {
    print("    FAILED (code \(r1.rawValue))")
}

// ── AXMinimizedWindows ───────────────────────────────────────────────────────
print("\n[2] AXMinimizedWindows")
var mref: CFTypeRef?
let r2 = AXUIElementCopyAttributeValue(el, "AXMinimizedWindows" as CFString, &mref)
if r2 == .success, let mwins = mref as? [AXUIElement] {
    print("    count: \(mwins.count)")
    for (i, w) in mwins.enumerated() {
        print("    [\(i)] subrole=\(windowSubrole(w))  title=\(windowTitle(w))")
    }
} else {
    print("    FAILED or not supported (code \(r2.rawValue))")
}

// ── Restore attempts ─────────────────────────────────────────────────────────
print("\n[3] Restore attempts — activate then try each method")
app.activate(options: [.activateIgnoringOtherApps])
Thread.sleep(forTimeInterval: 0.3)

// Re-fetch after activation
var ref2: CFTypeRef?
var testWins: [AXUIElement] = []
if AXUIElementCopyAttributeValue(el, "AXMinimizedWindows" as CFString, &ref2) == .success,
   let w2 = ref2 as? [AXUIElement], !w2.isEmpty {
    testWins = w2
    print("    using AXMinimizedWindows (\(testWins.count) windows)")
} else if AXUIElementCopyAttributeValue(el, kAXWindowsAttribute as CFString, &ref2) == .success,
          let w2 = ref2 as? [AXUIElement] {
    testWins = w2
    print("    using kAXWindowsAttribute (\(testWins.count) windows)")
} else {
    print("    no windows found — cannot test restore")
    exit(0)
}

for (i, w) in testWins.enumerated() {
    print("\n    window[\(i)] '\(windowTitle(w))'")

    let ra = AXUIElementPerformAction(w, kAXRaiseAction as CFString)
    print("      AXRaise action:              \(ra == .success ? "OK" : "FAILED(\(ra.rawValue))")")

    Thread.sleep(forTimeInterval: 0.2)

    let rb = AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
    print("      setMinimized=false:          \(rb == .success ? "OK" : "FAILED(\(rb.rawValue))")")

    Thread.sleep(forTimeInterval: 0.2)
    print("      minimized after:             \(windowMinimized(w))")
}

print("\n\(String(repeating: "-", count: 60))")
print("Done. Check which windows actually appeared on screen.")
