// CmdKForTmux: turns Cmd+K into Option+K while Terminal.app is frontmost.
//
// Terminal.app keeps Cmd+K for itself ("Clear to Start") and wipes the whole
// window; the key never reaches tmux. This helper rewrites the key event before
// Terminal sees it, so tmux gets Option+K (Meta-k) and clears just the current
// pane (see the M-k binding in tmux.conf).
//
// Needs Accessibility permission (System Settings > Privacy & Security >
// Accessibility). Runs as a LaunchAgent; see install.sh.

import AppKit
import ApplicationServices

let terminalBundleID = "com.apple.Terminal"
let kVK_ANSI_K: Int64 = 40

// Ask macOS for Accessibility permission (shows the system prompt once).
let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
// A running process keeps seeing "not trusted" even after the user grants it,
// so exit and let launchd (KeepAlive) start a fresh process that picks it up.
if !AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary) {
    FileHandle.standardError.write("CmdKForTmux: waiting for Accessibility permission…\n".data(using: .utf8)!)
    sleep(10)
    exit(1)
}

var tap: CFMachPort?

func handle(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    // macOS disables slow or idle taps; switch it back on.
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    guard type == .keyDown || type == .keyUp,
          event.getIntegerValueField(.keyboardEventKeycode) == kVK_ANSI_K,
          NSWorkspace.shared.frontmostApplication?.bundleIdentifier == terminalBundleID
    else { return Unmanaged.passUnretained(event) }

    // Only plain Cmd+K: leave Cmd+Shift+K, Cmd+Option+K etc. alone.
    let mods: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl]
    guard event.flags.intersection(mods) == .maskCommand else { return Unmanaged.passUnretained(event) }

    var flags = event.flags
    flags.remove(.maskCommand)
    flags.insert(.maskAlternate)
    event.flags = flags
    return Unmanaged.passUnretained(event)
}

let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
guard let created = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                      options: .defaultTap, eventsOfInterest: CGEventMask(mask),
                                      callback: handle, userInfo: nil) else {
    FileHandle.standardError.write("CmdKForTmux: could not create event tap (Accessibility permission?)\n".data(using: .utf8)!)
    exit(1)
}
tap = created
let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, created, 0)
CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
CGEvent.tapEnable(tap: created, enable: true)
FileHandle.standardError.write("CmdKForTmux: running\n".data(using: .utf8)!)
CFRunLoopRun()
