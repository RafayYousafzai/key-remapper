import Foundation
@preconcurrency import CoreFoundation
@preconcurrency import CoreGraphics
import AppKit

/// Thread-safe capture state shared between SwiftUI recorder buttons and the CGEventTap callback.
private final class CaptureBox: @unchecked Sendable {
    private let lock = NSLock()
    private var handler: (@Sendable (InputTrigger) -> Void)?
    private var pendingStandaloneModifier: UInt16?

    var isCapturing: Bool {
        lock.lock()
        defer { lock.unlock() }
        return handler != nil
    }

    func arm(_ callback: @escaping @Sendable (InputTrigger) -> Void) {
        lock.lock()
        handler = callback
        pendingStandaloneModifier = nil
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        handler = nil
        pendingStandaloneModifier = nil
        lock.unlock()
    }

    func setPendingModifier(_ keyCode: UInt16?) {
        lock.lock()
        pendingStandaloneModifier = keyCode
        lock.unlock()
    }

    func consumePendingModifier() -> UInt16? {
        lock.lock()
        defer { lock.unlock() }
        let code = pendingStandaloneModifier
        pendingStandaloneModifier = nil
        return code
    }

    func complete(with trigger: InputTrigger) -> Bool {
        lock.lock()
        let cb = handler
        handler = nil
        pendingStandaloneModifier = nil
        lock.unlock()
        guard let cb else { return false }
        cb(trigger)
        return true
    }
}

/// Tracks active physical down -> remapped target states and enforces a timeout circuit breaker.
private final class ActiveRemapTracker: @unchecked Sendable {
    private let lock = NSLock()
    struct ActiveRemap {
        let action: MappingAction
        let passThrough: Bool
    }

    private var activeBySource: [TriggerInput: ActiveRemap] = [:]
    private var pressedModifiers: Set<UInt16> = []
    private var lastScrollFireTime: [ScrollDirection: CFAbsoluteTime] = [:]
    private var recentTimeoutTimestamps: [CFAbsoluteTime] = []

    func recordDown(source: TriggerInput, action: MappingAction, passThrough: Bool) {
        lock.lock()
        activeBySource[source] = ActiveRemap(action: action, passThrough: passThrough)
        lock.unlock()
    }

    func consumeUp(source: TriggerInput) -> ActiveRemap? {
        lock.lock()
        defer { lock.unlock() }
        return activeBySource.removeValue(forKey: source)
    }

    /// Clears all state and returns the remaps that were still held down, so they can be released.
    @discardableResult
    func clearAll() -> [ActiveRemap] {
        lock.lock()
        let held = Array(activeBySource.values)
        activeBySource.removeAll()
        pressedModifiers.removeAll()
        lastScrollFireTime.removeAll()
        lock.unlock()
        return held
    }

    /// Circuit breaker: returns `true` if safe to re-enable after a macOS timeout,
    /// or `false` if >= 2 timeouts occurred within 3 seconds (preventing any freeze loop).
    func shouldRecoverFromTimeout() -> Bool {
        let now = CFAbsoluteTimeGetCurrent()
        lock.lock()
        defer { lock.unlock() }
        recentTimeoutTimestamps.removeAll { (now - $0) > 3.0 }
        recentTimeoutTimestamps.append(now)
        return recentTimeoutTimestamps.count < 2
    }

    func updateModifierPressState(keyCode: UInt16, flags: CGEventFlags) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        let flagIsPresent: Bool
        switch keyCode {
        case 54, 55: flagIsPresent = flags.contains(.maskCommand)
        case 56, 60: flagIsPresent = flags.contains(.maskShift)
        case 58, 61: flagIsPresent = flags.contains(.maskAlternate)
        case 59, 62: flagIsPresent = flags.contains(.maskControl)
        case 57:     flagIsPresent = flags.contains(.maskAlphaShift)
        case 63:     flagIsPresent = flags.contains(.maskSecondaryFn)
        default:     flagIsPresent = false
        }

        if !pressedModifiers.contains(keyCode) && flagIsPresent {
            pressedModifiers.insert(keyCode)
            return true
        } else if pressedModifiers.contains(keyCode) {
            pressedModifiers.remove(keyCode)
            return false
        } else {
            return flagIsPresent
        }
    }

    func shouldFireScroll(direction: ScrollDirection, isContinuous: Bool) -> Bool {
        guard isContinuous else { return true }
        let now = CFAbsoluteTimeGetCurrent()
        lock.lock()
        defer { lock.unlock() }
        if let last = lastScrollFireTime[direction], (now - last) < 0.20 {
            return false
        }
        lastScrollFireTime[direction] = now
        return true
    }
}

public final class EventTapEngine: ObservableObject, @unchecked Sendable {
    @MainActor @Published public private(set) var isTapActive: Bool = false
    @MainActor @Published public private(set) var lastStatusMessage: String = "Idle"

    private let snapshotBox: RuleSnapshotBox
    private let actionExecutor: ActionExecutor
    private let logger: ActivityLogger
    private let captureBox = CaptureBox()
    private let tracker = ActiveRemapTracker()
    public var onPanicTriggered: (@Sendable () -> Void)?
    /// macOS switched the tap off because the Accessibility permission is gone.
    public var onPermissionLost: (@Sendable () -> Void)?

    private let tapLock = NSLock()
    fileprivate var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var tapRunLoop: CFRunLoop?
    private var tapThread: Thread?
    private var currentMask: CGEventMask = 0
    private var terminationObserver: NSObjectProtocol?
    private var sigtermSource: DispatchSourceSignal?
    private var sigintSource: DispatchSourceSignal?

    public init(
        snapshotBox: RuleSnapshotBox,
        actionExecutor: ActionExecutor,
        logger: ActivityLogger
    ) {
        self.snapshotBox = snapshotBox
        self.actionExecutor = actionExecutor
        self.logger = logger
        installTerminationSafetyHooks()
    }

    deinit {
        if let obs = terminationObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        sigtermSource?.cancel()
        sigintSource?.cancel()
        stop()
    }

    /// Ensures the CGEventTap Mach port is immediately invalidated before the process exits
    /// so WindowServer never waits on a dying or terminated process.
    private func installTerminationSafetyHooks() {
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.stop()
        }

        signal(SIGTERM, SIG_IGN)
        let termSrc = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global(qos: .userInteractive))
        termSrc.setEventHandler { [weak self] in
            self?.stop()
            exit(0)
        }
        termSrc.resume()
        self.sigtermSource = termSrc

        signal(SIGINT, SIG_IGN)
        let intSrc = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global(qos: .userInteractive))
        intSrc.setEventHandler { [weak self] in
            self?.stop()
            exit(0)
        }
        intSrc.resume()
        self.sigintSource = intSrc
    }

    /// Synchronizes the hardware event tap with the current rule snapshot and capture state:
    /// - Completely disables/stops the tap when paused or when 0 rules are enabled (and not recording).
    /// - Never intercepts `leftMouseDown`/`leftMouseUp` unless an enabled rule explicitly maps Left Click.
    /// - Runs on an isolated high-priority background RunLoop so UI thread work can never stall input.
    @MainActor
    @discardableResult
    public func syncWithRules() -> Bool {
        let snapshot = snapshotBox.read()
        let isCapturing = captureBox.isCapturing
        let hasActiveRules = snapshot.isEnabled && !snapshot.rulesByTrigger.isEmpty
        let trusted = AXIsProcessTrusted()
        let shouldRunTap = trusted && (hasActiveRules || isCapturing)

        guard shouldRunTap else {
            stop()
            let message: String
            if !trusted {
                message = "Waiting for Accessibility permission"
            } else if !snapshot.isEnabled {
                message = "Paused — zero input overhead"
            } else {
                message = "Standby — enable a shortcut to activate"
            }
            setStatus(active: trusted, message: message)
            return trusted
        }

        let mask = Self.eventMask(for: snapshot, capturing: isCapturing)

        tapLock.lock()
        let existingTap = eventTap
        let maskChanged = (existingTap != nil) && (mask != currentMask)
        tapLock.unlock()

        if maskChanged {
            stop()
        }

        return startTapIfNeeded(mask: mask)
    }

    /// Only subscribe to what the enabled rules need. Keyboard events are always included
    /// (for the ⌃⌥⌘⎋ panic shortcut); mouse buttons and the scroll wheel only when a rule uses them,
    /// so trackpad scrolling never passes through this process unless it has to.
    static func eventMask(for snapshot: RuleSnapshot, capturing: Bool) -> CGEventMask {
        var types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        var needsLeft = false, needsRight = false, needsOther = false, needsScroll = capturing
        if capturing {
            needsRight = true
            needsOther = true
        }
        for trigger in snapshot.rulesByTrigger.keys {
            switch trigger.input {
            case .key: break
            case .mouseButton(let n):
                if n == 0 { needsLeft = true } else if n == 1 { needsRight = true } else { needsOther = true }
            case .scrollWheel:
                needsScroll = true
            }
        }
        if needsLeft { types += [.leftMouseDown, .leftMouseUp] }
        if needsRight { types += [.rightMouseDown, .rightMouseUp] }
        if needsOther { types += [.otherMouseDown, .otherMouseUp] }
        if needsScroll { types.append(.scrollWheel) }
        return types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
    }

    @MainActor
    @discardableResult
    public func start() -> Bool {
        syncWithRules()
    }

    @MainActor
    private func startTapIfNeeded(mask eventMask: CGEventMask) -> Bool {
        tapLock.lock()
        if let tap = eventTap {
            if !CGEvent.tapIsEnabled(tap: tap) {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            tapLock.unlock()
            setStatus(active: true, message: "Active")
            return true
        }
        tapLock.unlock()

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: eventTapCallback,
            userInfo: refcon
        ) else {
            setStatus(active: false, message: "Waiting for Accessibility permission")
            return false
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            setStatus(active: false, message: lastStatusMessage)
            return false
        }

        // Publish the tap before enabling it, so a timeout right after enabling can re-enable it.
        tapLock.lock()
        self.eventTap = tap
        self.runLoopSource = source
        self.currentMask = eventMask
        tapLock.unlock()

        // Spin up dedicated real-time background thread for the CGEventTap RunLoop
        let readySemaphore = DispatchSemaphore(value: 0)
        var createdRunLoop: CFRunLoop?

        let thread = Thread {
            let rl = CFRunLoopGetCurrent()!
            CFRunLoopAddSource(rl, source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            createdRunLoop = rl
            readySemaphore.signal()
            CFRunLoopRun()
        }
        thread.name = "com.rafaykhan.KeyRemapper.EventTap"
        thread.qualityOfService = .userInteractive
        thread.start()

        _ = readySemaphore.wait(timeout: .now() + 1.0)

        tapLock.lock()
        self.tapRunLoop = createdRunLoop
        self.tapThread = thread
        tapLock.unlock()

        setStatus(active: true, message: "Active")
        return true
    }

    /// Assigns published state only when it changes, so SwiftUI isn't invalidated needlessly.
    @MainActor
    private func setStatus(active: Bool, message: String) {
        if isTapActive != active { isTapActive = active }
        if lastStatusMessage != message { lastStatusMessage = message }
    }

    public func stop() {
        // Release anything still held down through a remap, so no key or button stays stuck.
        for held in tracker.clearAll() {
            switch held.action {
            case .remapKey(let key, let mods):
                EventSynthesizer.postKey(keyCode: key, modifiers: mods, isDown: false)
            case .remapMouseButton(let button, let mods):
                EventSynthesizer.postMouseButton(buttonNumber: button, modifiers: mods, isDown: false)
            default:
                break
            }
        }

        tapLock.lock()
        let tap = eventTap
        let source = runLoopSource
        let rl = tapRunLoop
        let thread = tapThread

        eventTap = nil
        runLoopSource = nil
        tapRunLoop = nil
        tapThread = nil
        currentMask = 0
        tapLock.unlock()

        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let rl, let source {
            CFRunLoopRemoveSource(rl, source, .commonModes)
            CFRunLoopStop(rl)
        }
        thread?.cancel()
    }

    /// Captures the next physical key, combo, standalone modifier, mouse click, or scroll gesture.
    public func startCapturingInput(_ completion: @escaping @Sendable (InputTrigger) -> Void) {
        captureBox.arm { [weak self] captured in
            completion(captured)
            Task { @MainActor [weak self] in
                self?.syncWithRules()
            }
        }
        Task { @MainActor [weak self] in
            self?.syncWithRules()
        }
    }

    public func cancelCapturingInput() {
        let wasCapturing = captureBox.isCapturing
        captureBox.cancel()
        if wasCapturing {
            Task { @MainActor [weak self] in
                self?.syncWithRules()
            }
        }
    }

    fileprivate func handleEvent(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // 1. Timeout safety circuit breaker: never enter an infinite re-enable freeze loop!
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // Without the permission, switching the tap back on would only be refused again and again,
            // and could hold up all input. Let go of it instead.
            if type == .tapDisabledByUserInput, !AXIsProcessTrusted() {
                stop()
                onPermissionLost?()
                return Unmanaged.passUnretained(event)
            }
            // ByUserInput (e.g. Secure Input) is not a fault: simply re-enable.
            if type == .tapDisabledByUserInput || tracker.shouldRecoverFromTimeout() {
                tapLock.lock()
                if let tap = eventTap {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
                tapLock.unlock()
            } else {
                // Trip circuit breaker: stop tap immediately so macOS keyboard & mouse stay 100% responsive
                stop()
                onPanicTriggered?()
            }
            return Unmanaged.passUnretained(event)
        }

        // 2. Ignore events synthesized by KeyRemapper itself (prevents recursive remap loops)
        if EventSynthesizer.isSynthesized(event) {
            return Unmanaged.passUnretained(event)
        }

        // 3. Parse incoming physical event
        let modifiers = ModifierMask(cgFlags: event.flags)

        switch type {
        case .keyDown:
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            let trigger = InputTrigger(input: .key(keyCode: keyCode), modifiers: modifiers)

            // Hardcoded emergency panic switch: Ctrl + Option + Cmd + Escape
            if trigger.isPanicShortcut {
                captureBox.cancel()
                stop()
                onPanicTriggered?()
                return nil
            }

            if captureBox.isCapturing {
                if !isRepeat {
                    _ = captureBox.complete(with: trigger)
                }
                return nil
            }

            return processTriggerDown(
                trigger: trigger,
                source: .key(keyCode: keyCode),
                isRepeat: isRepeat,
                originalEvent: event
            )

        case .keyUp:
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            if captureBox.isCapturing {
                return nil
            }
            return processTriggerUp(source: .key(keyCode: keyCode), originalEvent: event)

        case .flagsChanged:
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            let isDown = tracker.updateModifierPressState(keyCode: keyCode, flags: event.flags)

            if captureBox.isCapturing {
                if isDown {
                    captureBox.setPendingModifier(keyCode)
                } else if let pending = captureBox.consumePendingModifier(), pending == keyCode {
                    let trigger = InputTrigger(input: .key(keyCode: keyCode), modifiers: modifiers)
                    _ = captureBox.complete(with: trigger)
                    return nil
                }
                return Unmanaged.passUnretained(event)
            }

            let trigger = InputTrigger(input: .key(keyCode: keyCode), modifiers: modifiers)
            if isDown {
                return processTriggerDown(
                    trigger: trigger,
                    source: .key(keyCode: keyCode),
                    isRepeat: false,
                    originalEvent: event
                )
            } else {
                return processTriggerUp(source: .key(keyCode: keyCode), originalEvent: event)
            }

        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            let buttonNumber = Self.mouseButtonNumber(for: type, event: event)
            let trigger = InputTrigger(input: .mouseButton(buttonNumber: buttonNumber), modifiers: modifiers)

            if captureBox.isCapturing {
                if buttonNumber != 0 || !modifiers.isEmpty {
                    _ = captureBox.complete(with: trigger)
                    return nil
                }
                return Unmanaged.passUnretained(event)
            }

            return processTriggerDown(
                trigger: trigger,
                source: .mouseButton(buttonNumber: buttonNumber),
                isRepeat: false,
                originalEvent: event
            )

        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            let buttonNumber = Self.mouseButtonNumber(for: type, event: event)
            return processTriggerUp(source: .mouseButton(buttonNumber: buttonNumber), originalEvent: event)

        case .scrollWheel:
            guard let direction = Self.scrollDirection(from: event) else {
                return Unmanaged.passUnretained(event)
            }
            let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
            let trigger = InputTrigger(input: .scrollWheel(direction: direction), modifiers: modifiers)

            if captureBox.isCapturing {
                _ = captureBox.complete(with: trigger)
                return nil
            }

            let snapshot = snapshotBox.read()
            guard snapshot.isEnabled, let rule = snapshot.rulesByTrigger[trigger] else {
                return Unmanaged.passUnretained(event)
            }

            if tracker.shouldFireScroll(direction: direction, isContinuous: isContinuous) {
                executeDiscreteTrigger(rule: rule)
            }
            return rule.passThroughOriginal ? Unmanaged.passUnretained(event) : nil

        default:
            return Unmanaged.passUnretained(event)
        }
    }

    private func processTriggerDown(
        trigger: InputTrigger,
        source: TriggerInput,
        isRepeat: Bool,
        originalEvent: CGEvent
    ) -> Unmanaged<CGEvent>? {
        let snapshot = snapshotBox.read()
        guard snapshot.isEnabled, let rule = snapshot.rulesByTrigger[trigger] else {
            return Unmanaged.passUnretained(originalEvent)
        }

        switch rule.action {
        case .remapKey(let targetKey, let targetMods):
            if !isRepeat {
                tracker.recordDown(source: source, action: rule.action, passThrough: rule.passThroughOriginal)
                logDirectRemap(rule: rule)
            }
            EventSynthesizer.postKey(keyCode: targetKey, modifiers: targetMods, isDown: true, isRepeat: isRepeat)
            return rule.passThroughOriginal ? Unmanaged.passUnretained(originalEvent) : nil

        case .remapMouseButton(let targetBtn, let targetMods):
            if !isRepeat {
                tracker.recordDown(source: source, action: rule.action, passThrough: rule.passThroughOriginal)
                logDirectRemap(rule: rule)
                EventSynthesizer.postMouseButton(
                    buttonNumber: targetBtn, modifiers: targetMods, isDown: true, at: originalEvent.location
                )
            }
            return rule.passThroughOriginal ? Unmanaged.passUnretained(originalEvent) : nil

        default:
            if !isRepeat {
                actionExecutor.executeQuickAction(for: rule)
            }
            return rule.passThroughOriginal ? Unmanaged.passUnretained(originalEvent) : nil
        }
    }

    private func processTriggerUp(
        source: TriggerInput,
        originalEvent: CGEvent
    ) -> Unmanaged<CGEvent>? {
        guard let active = tracker.consumeUp(source: source) else {
            return Unmanaged.passUnretained(originalEvent)
        }
        // If the down was passed through, the up must be too, or the original key stays held.
        let original: Unmanaged<CGEvent>? = active.passThrough ? Unmanaged.passUnretained(originalEvent) : nil

        switch active.action {
        case .remapKey(let targetKey, let targetMods):
            EventSynthesizer.postKey(keyCode: targetKey, modifiers: targetMods, isDown: false)
            return original
        case .remapMouseButton(let targetBtn, let targetMods):
            EventSynthesizer.postMouseButton(
                buttonNumber: targetBtn, modifiers: targetMods, isDown: false, at: originalEvent.location
            )
            return original
        default:
            return Unmanaged.passUnretained(originalEvent)
        }
    }

    private func executeDiscreteTrigger(rule: MappingRule) {
        switch rule.action {
        case .remapKey(let targetKey, let targetMods):
            EventSynthesizer.postKeyTap(keyCode: targetKey, modifiers: targetMods)
            logDirectRemap(rule: rule)
        case .remapMouseButton(let targetBtn, let targetMods):
            EventSynthesizer.postMouseClick(buttonNumber: targetBtn, modifiers: targetMods)
            logDirectRemap(rule: rule)
        default:
            actionExecutor.executeQuickAction(for: rule)
        }
    }

    private func logDirectRemap(rule: MappingRule) {
        Task { @MainActor [logger] in
            logger.log(ActivityLogEntry(
                ruleName: rule.displayTitle,
                triggerDisplay: rule.trigger.displayString,
                actionSummary: rule.action.summary
            ))
        }
    }

    private static func mouseButtonNumber(for type: CGEventType, event: CGEvent) -> Int32 {
        switch type {
        case .leftMouseDown, .leftMouseUp:
            return 0
        case .rightMouseDown, .rightMouseUp:
            return 1
        default:
            return Int32(event.getIntegerValueField(.mouseEventButtonNumber))
        }
    }

    private static func scrollDirection(from event: CGEvent) -> ScrollDirection? {
        let dy = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        let dx = event.getIntegerValueField(.scrollWheelEventDeltaAxis2)
        if dy == 0 && dx == 0 { return nil }
        if abs(dy) >= abs(dx) {
            return dy > 0 ? .up : .down
        } else {
            return dx > 0 ? .left : .right
        }
    }
}

private func eventTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else {
        return Unmanaged.passUnretained(event)
    }
    let engine = Unmanaged<EventTapEngine>.fromOpaque(userInfo).takeUnretainedValue()
    return engine.handleEvent(proxy: proxy, type: type, event: event)
}
