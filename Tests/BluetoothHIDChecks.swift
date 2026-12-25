import AppKit
import Foundation

@main
private enum BluetoothHIDChecks {
    static func main() {
        checkReportMapsAndPayloads()
        checkControlLayoutAndKeyboard()
        checkConnectionState()
        checkHostRegistry()
        checkDeviceSwitching()
        checkReconnectTracker()
        print("PASS Bluetooth HID reports, coordinate layout, keyboard map, connection state, host registry, and reconnect tracker")
    }

    private static func checkReportMapsAndPayloads() {
        precondition(HIDReportMap.primaryReports == [.keyboard, .relativeMouse, .consumer])
        precondition(HIDReportMap.absoluteReports == [.absolutePointer])
        precondition(
            HIDReportMap.descriptor(for: HIDReportMap.primaryReports)
                == HIDReportMap.keyboard + HIDReportMap.relativeMouse + HIDReportMap.consumer)
        precondition(HIDReportMap.descriptor(for: HIDReportMap.absoluteReports) == HIDReportMap.absolutePointer)
        precondition(HIDReportID.keyboard.rawValue == 1 && HIDReportID.keyboard.reportLength == 8)
        precondition(HIDReportID.absolutePointer.rawValue == 2 && HIDReportID.absolutePointer.reportLength == 5)
        precondition(HIDReportID.relativeMouse.rawValue == 3 && HIDReportID.relativeMouse.reportLength == 4)
        precondition(HIDReportID.consumer.rawValue == 4 && HIDReportID.consumer.reportLength == 2)

        precondition(HIDReportPayload.relativeMouse(buttons: 1, dx: -300, dy: 300, wheel: -200) == [1, 129, 127, 129])
        precondition(HIDReportPayload.relativeMouse(buttons: 0, dx: -2, dy: 3, wheel: 1) == [0, 254, 3, 1])
        precondition(HIDReportPayload.absolutePointer(buttons: 1, normalizedX: 0, normalizedY: 1) == [1, 0, 0, 0xFF, 0x7F])
        precondition(HIDReportPayload.absolutePointer(buttons: 0, normalizedX: 1, normalizedY: 0) == [0, 0xFF, 0x7F, 0, 0])
        precondition(HIDReportPayload.keyboard(modifiers: 0x08, code: 0x19) == [0x08, 0, 0x19, 0, 0, 0, 0, 0])
        precondition(HIDReportPayload.consumer(HIDReportPayload.consumerHome) == [0x23, 0x02])
    }

    private static func checkControlLayoutAndKeyboard() {
        let layout = MirrorControlLayout(
            videoSize: CGSize(width: 900, height: 1800),
            bounds: CGRect(x: 0, y: 0, width: 600, height: 600))!
        precondition(abs(layout.imageRect.origin.x - 150) < 0.01 && abs(layout.imageRect.width - 300) < 0.01)
        precondition(layout.normalizedPoint(CGPoint(x: 50, y: 300), clamp: false) == nil)
        let clamped = layout.normalizedPoint(CGPoint(x: 50, y: 600), clamp: true)!
        precondition(abs(clamped.x - 0) < 0.001 && abs(clamped.y - 0) < 0.001)
        let bottomRight = layout.normalizedPoint(CGPoint(x: 450, y: 0), clamp: true)!
        precondition(abs(bottomRight.x - 1) < 0.001 && abs(bottomRight.y - 1) < 0.001)

        precondition(HIDKeyboardMap.stroke(for: "a") == .init(code: 0x04, modifiers: 0))
        precondition(HIDKeyboardMap.stroke(for: "A") == .init(code: 0x04, modifiers: HIDKeyboardMap.shift))
        precondition(HIDKeyboardMap.stroke(for: "!") == .init(code: 0x1E, modifiers: HIDKeyboardMap.shift))
        precondition(HIDKeyboardMap.code(for: "enter") == 0x28)
        precondition(HIDKeyboardMap.modifierMask(for: ["cmd", "shift"]) == 0x0A)

        let paste = MirrorKeyboardEvent(
            keyCode: 0x09, modifierFlags: [.command, .shift], characters: "V", charactersIgnoringModifiers: "v")
        precondition(paste.command == .key("v", modifiers: ["cmd"]))
        let enter = MirrorKeyboardEvent(keyCode: 0x24)
        precondition(enter.command == .key("enter", modifiers: []))
        let typed = MirrorKeyboardEvent(keyCode: 0x00, modifierFlags: [.shift], characters: "A", charactersIgnoringModifiers: "a")
        precondition(typed.command == .text("A", modifiers: []))
    }

    private static func checkConnectionState() {
        let phone = UUID()
        let watch = UUID()
        var state = BluetoothHIDConnectionState()

        state.subscribe(.report(.keyboard), host: watch)
        state.subscribe(.report(.keyboard), host: phone)
        state.subscribe(.report(.absolutePointer), host: phone)
        precondition(state.preferredInputHost() == phone, "Host with AssistiveTouch absolute pointer must be preferred")

        let session = state.sessions[phone]!
        precondition(state.isReady(report: .absolutePointer, host: phone, session: session))
        precondition(!state.isReady(report: .relativeMouse, host: phone, session: session))

        // Idle hover coalesces; button press and held drags do not.
        state.enqueue(.report(.absolutePointer), data: Data([0, 1, 0, 1, 0]), host: phone, session: session)
        state.enqueue(.report(.absolutePointer), data: Data([0, 2, 0, 2, 0]), host: phone, session: session)
        state.enqueue(.report(.absolutePointer), data: Data([1, 2, 0, 2, 0]), host: phone, session: session)
        state.enqueue(.report(.absolutePointer), data: Data([1, 3, 0, 3, 0]), host: phone, session: session)
        precondition(state.pending.map(\.data) == [
            Data([0, 2, 0, 2, 0]),
            Data([1, 2, 0, 2, 0]),
            Data([1, 3, 0, 3, 0]),
        ])

        // Excluding a backpressured host must still drain another subscribed host.
        let watchSession = state.sessions[watch]!
        state.enqueue(.report(.keyboard), data: Data([0, 0, 4, 0, 0, 0, 0, 0]), host: watch, session: watchSession)
        let nextWatch = state.nextPendingReportIndex(excludingHosts: [phone])!
        precondition(nextWatch.report.host == watch)
        state.removePending(at: nextWatch.index)

        // Drain phone reports and verify absolute release reuses last accepted BLE position.
        while let next = state.nextPendingReportIndex() {
            state.removePending(at: next.index)
        }
        state.enqueue(
            .report(.absolutePointer),
            data: Data([0, 99, 0, 99, 0]),
            host: phone,
            session: session,
            absoluteRelease: true)
        let release = state.nextPendingReportIndex()!
        precondition(release.report.data == Data([0, 3, 0, 3, 0]))
        state.removePending(at: release.index)

        // Excluding a host bound to another device prevents misrouting input.
        let excludedPick = state.preferredInputHost(excluding: [phone])
        precondition(excludedPick == watch)
        let excludedAll = state.preferredInputHost(excluding: [phone, watch])
        precondition(excludedAll == nil)

        // Disconnect invalidates old session token.
        state.unsubscribe(.report(.keyboard), host: phone)
        precondition(state.sessions[phone] == session)
        state.unsubscribe(.report(.absolutePointer), host: phone)
        precondition(state.sessions[phone] == nil)
        state.subscribe(.report(.absolutePointer), host: phone)
        let newSession = state.sessions[phone]!
        precondition(newSession != session)
        state.enqueue(.report(.absolutePointer), data: Data([0, 5, 0, 5, 0]), host: phone, session: session)
        precondition(state.pending.isEmpty, "Stale session reports must be ignored")
    }

    private static func checkHostRegistry() {
        let iphoneAirPlay = "AA:BB:CC:DD:EE:01"
        let ipadAirPlay = "AA:BB:CC:DD:EE:02"
        let iphoneBLE = UUID()
        let ipadBLE = UUID()

        // 1. Legacy single-host UUID must NOT auto-wake when mirroring an unknown iPad,
        // and an unbound host must NEVER be blocked just because its GAP name is generic ("iPhone"/"iPad").
        var registry = BluetoothHIDHostRegistry(hostsByDevice: [:], legacyHostID: iphoneBLE)
        registry.setMirroredDevice(id: ipadAirPlay, name: "M'PAD")
        registry.setHostName("iPad", for: ipadBLE)
        precondition(registry.expectedHostID == nil, "Unknown iPad must not wake legacy iPhone UUID")

        var connections = BluetoothHIDConnectionState()
        connections.subscribe(.report(.absolutePointer), host: ipadBLE)
        let ipadSelected = registry.selectInputHost(in: connections)
        precondition(ipadSelected.selected == ipadBLE && ipadSelected.mismatched == nil)
        precondition(registry.noteInputSubscription(host: ipadBLE, reports: [.absolutePointer]))
        precondition(registry.hostsByDevice[ipadAirPlay] == ipadBLE)
        precondition(registry.legacyHostID == iphoneBLE)

        // The old single-host setting has no AirPlay identity. Confirm it once.
        connections.subscribe(.report(.absolutePointer), host: iphoneBLE)
        registry.setMirroredDevice(id: iphoneAirPlay, name: "LingMacker")
        registry.setHostName("iPhone", for: iphoneBLE)
        let iphoneSelected = registry.selectInputHost(in: connections)
        precondition(iphoneSelected.selected == nil && iphoneSelected.dismissed == iphoneBLE)
        precondition(!registry.noteInputSubscription(host: iphoneBLE, reports: [.absolutePointer]))
        precondition(registry.bindHostToCurrentDevice(iphoneBLE))
        precondition(registry.hostsByDevice[iphoneAirPlay] == iphoneBLE)
        precondition(registry.legacyHostID == nil)

        // 3. Switching back to the iPad excludes the already-bound iPhone even if the iPad isn't connected yet.
        connections.unsubscribe(.report(.absolutePointer), host: ipadBLE)
        registry.setMirroredDevice(id: ipadAirPlay, name: "M'PAD")
        precondition(registry.expectedHostID == ipadBLE)
        let onlyIphoneConnected = registry.selectInputHost(in: connections)
        precondition(onlyIphoneConnected.selected == nil && onlyIphoneConnected.mismatched == iphoneBLE)

        // A stale action cannot steal the iPhone binding while waiting for the iPad.
        precondition(!registry.bindHostToCurrentDevice(iphoneBLE))
        precondition(registry.hostsByDevice[iphoneAirPlay] == iphoneBLE)

        connections.subscribe(.report(.absolutePointer), host: ipadBLE)
        precondition(registry.forgetCurrentHost(activeHosts: Set(connections.sessions.keys)))
        precondition(registry.hostsByDevice == [iphoneAirPlay: iphoneBLE])
        let afterForget = registry.selectInputHost(in: connections)
        precondition(afterForget.selected == nil && afterForget.dismissed == ipadBLE)
        precondition(!registry.noteInputSubscription(host: ipadBLE, reports: [.absolutePointer]))
        precondition(registry.bindHostToCurrentDevice(ipadBLE))
        precondition(registry.selectInputHost(in: connections).selected == ipadBLE)

        // BLE can arrive before AirPlay; never silently adopt that session on a new mirror.
        let unknown = UUID()
        connections.subscribe(.report(.absolutePointer), host: unknown)
        registry.setMirroredDevice(id: "new", name: "iPad", activeHosts: Set(connections.sessions.keys))
        precondition(registry.selectInputHost(in: connections).dismissed == unknown)
        precondition(!registry.noteInputSubscription(host: unknown, reports: [.absolutePointer]))
        registry.noteHostUnsubscribed(unknown)
        precondition(registry.noteInputSubscription(host: unknown, reports: [.absolutePointer]))
    }

    private static func checkDeviceSwitching() {
        let phone = UUID(), pad = UUID(), other = UUID()
        var registry = BluetoothHIDHostRegistry()
        var connections = BluetoothHIDConnectionState()
        registry.setMirroredDevice(id: "phone", name: "iPhone")
        connections.subscribe(.report(.absolutePointer), host: phone)
        precondition(registry.noteInputSubscription(host: phone, reports: [.absolutePointer]))

        registry.setMirroredDevice(id: nil, name: nil)
        precondition(registry.expectedHostID == nil, "Do not wake the last phone between AirPlay sessions")
        precondition(registry.selectInputHost(in: connections).selected == nil)
        registry.setMirroredDevice(id: "pad", name: "iPad")
        precondition(registry.selectInputHost(in: connections).selected == nil)
        connections.subscribe(.report(.relativeMouse), host: pad)
        precondition(registry.noteInputSubscription(host: pad, reports: [.relativeMouse]))

        // A late subscription must not replace a saved binding, even with more reports.
        connections.subscribe(.report(.absolutePointer), host: other)
        precondition(!registry.noteInputSubscription(host: other, reports: [.absolutePointer]))
        let saved = ["phone": phone, "pad": pad]
        precondition(registry.hostsByDevice == saved)
        registry = BluetoothHIDHostRegistry(hostsByDevice: registry.hostsByDevice)
        for id in ["pad", "phone", "pad"] {
            registry.setMirroredDevice(id: id, name: id)
            precondition(registry.expectedHostID == saved[id])
            precondition(registry.selectInputHost(in: connections).selected == saved[id])
        }
        connections.unsubscribe(.report(.relativeMouse), host: pad)
        precondition(registry.selectInputHost(in: connections).selected == nil, "Wait for iPad, never fall through")
        precondition(registry.expectedHostID == pad)
        connections.subscribe(.report(.relativeMouse), host: pad)
        precondition(registry.selectInputHost(in: connections).selected == pad)

        var tracker = BluetoothHIDReconnectTracker()
        _ = tracker.updateTargets([phone], activeSessions: [], resetExhausted: true)
        _ = tracker.beginConnecting(phone)
        tracker.noteSessionEstablished(phone)
        let cancelled = tracker.updateTargets([pad], activeSessions: [phone], resetExhausted: true)
        precondition(cancelled == [phone], "Release our old wake connection even if inbound HID stays active")
        precondition(tracker.connectableHosts(activeSessions: [phone]) == [pad])
        _ = tracker.updateTargets([phone], activeSessions: [], resetExhausted: true)
        precondition(tracker.handleTermination(host: phone, hasActiveSession: false) == .retryNow)
    }

    private static func checkReconnectTracker() {
        let host = UUID()
        var tracker = BluetoothHIDReconnectTracker()
        precondition(tracker.updateTargets([host], activeSessions: [], resetExhausted: true).isEmpty)
        precondition(tracker.connectableHosts(activeSessions: []) == [host])

        let attempt1 = tracker.beginConnecting(host)
        precondition(tracker.markTimedOut(host: host, attempt: attempt1, hasActiveSession: false))
        precondition(tracker.updateTargets([host], activeSessions: [], resetExhausted: true).isEmpty)
        precondition(tracker.connectableHosts(activeSessions: []).isEmpty)
        precondition(tracker.handleTermination(host: host, hasActiveSession: false) == .retryNow)

        let attempt2 = tracker.beginConnecting(host)
        precondition(attempt2 != attempt1)
        tracker.noteSessionEstablished(host)
        precondition(tracker.attemptsUsed[host] == 0)
        precondition(tracker.reconnectingHosts(activeSessions: [host]).isEmpty)

        // Mid-session disconnect cancels stale central link and retries cleanly.
        precondition(tracker.updateTargets([host], activeSessions: [], resetExhausted: false) == [host])
        precondition(tracker.handleTermination(host: host, hasActiveSession: false) == .retryNow)
    }
}
