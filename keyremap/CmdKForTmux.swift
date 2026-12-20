// CmdKForTmux: makes Terminal.app gestures and keys reach tmux.
//
//  * Cmd+K  -> Option+K. Terminal.app keeps Cmd+K for itself ("Clear to Start")
//    and wipes the whole window; tmux never sees it. tmux binds M-k to clear
//    just the current pane.
//  * Trackpad pinch out -> zoom the current tmux pane to fill the window.
//    Pinch in -> back to the normal grid of panes.
//
// Only in a Terminal.app tab that is running tmux. In any other tab (or app)
// every key and gesture is left alone, so Terminal keeps its normal behaviour:
// Cmd+K clears the window as usual. To find out, it asks Terminal for the front
// tab's tty and checks whether a tmux client is attached to it.
//
// Needs Accessibility permission (to see keys) and Automation permission for
// Terminal (to ask for the front tab's tty). Runs as a LaunchAgent; see install.sh.

import AppKit
import ApplicationServices

let terminalBundleID = "com.apple.Terminal"
let kVK_ANSI_K: Int64 = 40
let tmuxPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/opt/homebrew/bin/tmux"
let pinchThreshold: CGFloat = 0.12   // total magnification needed to count as a pinch

func log(_ s: String) { FileHandle.standardError.write("\(Date()) CmdKForTmux: \(s)\n".data(using: .utf8)!) }

// A running process keeps seeing "not trusted" even after the user grants it,
// so exit and let launchd (KeepAlive) start a fresh process that picks it up.
let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
if !AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary) {
    log("waiting for Accessibility permission…")
    sleep(10)
    exit(1)
}

func terminalIsFront() -> Bool {
    NSWorkspace.shared.frontmostApplication?.bundleIdentifier == terminalBundleID
}

@discardableResult
func tmux(_ args: [String], wait: Bool = false) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: tmuxPath)
    p.arguments = args
    let out = Pipe()
    p.standardOutput = wait ? out : FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return "" }
    guard wait else { return "" }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}

// The tty of Terminal.app's front tab, e.g. "/dev/ttys003".
let frontTTYScript = NSAppleScript(source: "tell application \"Terminal\" to get tty of selected tab of front window")!
var warnedAutomation = false

func frontTabTTY() -> String? {
    var err: NSDictionary?
    let result = frontTTYScript.executeAndReturnError(&err)
    if let err {
        if !warnedAutomation {
            warnedAutomation = true
            log("can't ask Terminal for the front tab (\(err[NSAppleScript.errorNumber] ?? "?")); allow CmdKForTmux under System Settings > Privacy & Security > Automation > Terminal. Until then keys pass through untouched.")
        }
        return nil
    }
    return result.stringValue
}

// The tmux pane shown in Terminal's front tab, or nil if that tab isn't running
// tmux. When in doubt this says nil, so Terminal keeps its normal behaviour.
func tmuxPaneInFrontTab() -> String? {
    guard let tty = frontTabTTY() else { return nil }
    for line in tmux(["list-clients", "-F", "#{client_tty} #{pane_id}"], wait: true).split(separator: "\n") {
        let parts = line.split(separator: " ")
        if parts.count == 2 && parts[0] == tty { return String(parts[1]) }
    }
    return nil
}

// Pinch state: add up one gesture's magnification and act once per gesture,
// on the tmux pane that was in front when the gesture began (nil: not tmux).
var pinchTotal: CGFloat = 0
var pinchFired = false
var pinchPane: String?
var pinchLooked = false   // looked up pinchPane for the current gesture
var lastPinchEvent = Date.distantPast

// Pinches reach an event tap as generic gesture events (type 29) or as
// magnify events (type 30); NSEvent turns either into .magnify.
let gestureTypes: Set<UInt32> = [29, UInt32(NSEvent.EventType.magnify.rawValue)]

func handlePinch(_ event: CGEvent) {
    guard let ns = NSEvent(cgEvent: event) else { return }
    guard ns.type == .magnify else { return }
    if ns.phase.contains(.ended) || ns.phase.contains(.cancelled) {
        pinchTotal = 0; pinchFired = false; pinchLooked = false
        return
    }
    // First event of a gesture (or after a gap, in case its end was missed):
    // find the tmux pane in front (nil: not tmux).
    if Date().timeIntervalSince(lastPinchEvent) > 0.5 { pinchLooked = false }
    lastPinchEvent = Date()
    if !pinchLooked {
        pinchLooked = true; pinchTotal = 0; pinchFired = false
        pinchPane = tmuxPaneInFrontTab()
    }
    guard let pane = pinchPane else { return }
    pinchTotal += ns.magnification
    if !pinchFired && abs(pinchTotal) >= pinchThreshold {
        pinchFired = true
        let zoom = "resize-pane -Z -t \(pane)"
        if pinchTotal > 0 {   // pinch out: zoom in on the active pane
            tmux(["if", "-F", "-t", pane, "#{window_zoomed_flag}", "", zoom])
        } else {              // pinch in: back to the grid
            tmux(["if", "-F", "-t", pane, "#{window_zoomed_flag}", zoom, ""])
        }
    }
}

var tap: CFMachPort?
// Decided on Cmd+K's key-down and reused for its repeats and key-up.
var remapK = false

func handle(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    // macOS disables slow or idle taps; switch it back on.
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        log("tap was disabled by macOS; re-enabling")
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    guard terminalIsFront() else { return Unmanaged.passUnretained(event) }

    if gestureTypes.contains(type.rawValue) {
        handlePinch(event)
        return Unmanaged.passUnretained(event)
    }

    guard type == .keyDown || type == .keyUp,
          event.getIntegerValueField(.keyboardEventKeycode) == kVK_ANSI_K
    else { return Unmanaged.passUnretained(event) }

    // Only plain Cmd+K: leave Cmd+Shift+K, Cmd+Option+K etc. alone.
    let mods: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl]
    guard event.flags.intersection(mods) == .maskCommand else { return Unmanaged.passUnretained(event) }

    if type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
        remapK = tmuxPaneInFrontTab() != nil
    }
    guard remapK else { return Unmanaged.passUnretained(event) }   // not tmux: Terminal clears as usual

    var flags = event.flags
    flags.remove(.maskCommand)
    flags.insert(.maskAlternate)
    event.flags = flags
    return Unmanaged.passUnretained(event)
}

let mask: UInt64 = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
                 | (1 << 29) | (1 << UInt64(NSEvent.EventType.magnify.rawValue))
guard let created = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                      options: .defaultTap, eventsOfInterest: CGEventMask(mask),
                                      callback: handle, userInfo: nil) else {
    log("could not create event tap (Accessibility permission?)")
    exit(1)
}
tap = created
let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, created, 0)
CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
CGEvent.tapEnable(tap: created, enable: true)

// Watchdog: macOS can switch the tap off (sleep/wake, permission changes)
// without telling us. Re-enable it, and restart if permission was revoked.
Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
    if !AXIsProcessTrusted() { log("Accessibility permission lost; restarting"); exit(1) }
    if !CGEvent.tapIsEnabled(tap: created) {
        log("tap found disabled; re-enabling")
        CGEvent.tapEnable(tap: created, enable: true)
    }
}

log("running (tmux: \(tmuxPath))")
CFRunLoopRun()
