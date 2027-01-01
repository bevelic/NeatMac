import AppKit
import Foundation
import IOKit.ps
import IOKit.pwr_mgt

/// Event-driven macOS power-assertion controller backed by IOKit (`IOPMAssertionCreateWithName`)
/// and `IOPSNotificationCreateRunLoopSource` with zero background polling.
public final class KeepAwakeController: @unchecked Sendable {
    public typealias StateHandler = @Sendable (KeepAwakeRuntimeState) -> Void

    private let queue = DispatchQueue(label: "com.neatmac.keepawake.controller", qos: .utility)
    private var config: KeepAwakeConfig
    private var onStateChange: StateHandler?

    private var assertionID: IOPMAssertionID = 0
    private var hasActiveAssertion = false
    private var lidAssertionID: IOPMAssertionID = 0
    private var hasLidAssertion = false

    private var isManuallyActive = false
    private var activeTriggerAppName: String? = nil
    private var expiresAt: Date? = nil
    private var expirationTimer: DispatchSourceTimer?
    private var lastPowerStatus: PowerSourceStatus
    private var lastReason: String? = nil

    private var powerRunLoopSource: CFRunLoopSource?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var isObservingSystem = false

    public init(config: KeepAwakeConfig = KeepAwakeConfig(), onStateChange: StateHandler? = nil) {
        self.config = config
        self.onStateChange = onStateChange
        self.lastPowerStatus = Self.readCurrentPowerStatus()
    }

    deinit {
        stopAll()
    }

    public func setStateHandler(_ handler: StateHandler?) {
        queue.async { [weak self] in
            guard let self else { return }
            self.onStateChange = handler
            self.emitState()
        }
    }

    public func startObservingSystem() {
        queue.async { [weak self] in
            guard let self, !self.isObservingSystem else { return }
            self.isObservingSystem = true
            self.registerWorkspaceObservers()
            self.registerPowerSourceObserver()
            self.evaluateInitialConditions()
        }
    }

    public func stopAll() {
        queue.sync {
            expirationTimer?.cancel()
            expirationTimer = nil
            releaseAssertions()
            isManuallyActive = false
            activeTriggerAppName = nil
            expiresAt = nil
            unregisterWorkspaceObservers()
            unregisterPowerSourceObserver()
            isObservingSystem = false
        }
    }

    public func updateConfig(_ newConfig: KeepAwakeConfig) {
        queue.async { [weak self] in
            guard let self else { return }
            let assertionOptionsChanged =
                self.config.allowDisplaySleep != newConfig.allowDisplaySleep
                || self.config.keepAwakeWhenLidClosed != newConfig.keepAwakeWhenLidClosed
            self.config = newConfig

            self.evaluateTriggerApps()
            if assertionOptionsChanged && self.effectiveIsActive {
                self.acquireAssertions()
            }
            self.evaluateLowBatteryGuard(current: self.lastPowerStatus)
            self.emitState()
        }
    }

    /// Manually activates keep-awake for the given duration (nil = use config default; 0 = indefinite).
    public func activate(durationMinutes: Int? = nil) {
        queue.async { [weak self] in
            guard let self else { return }
            let minutes = durationMinutes ?? self.config.defaultDurationMinutes
            self.lastPowerStatus = Self.readCurrentPowerStatus()

            if self.shouldBlockForLowBattery(status: self.lastPowerStatus) {
                self.lastReason = L10n.t("电量低于 \(self.config.lowBatteryThreshold)%，已跳过开启", "Battery below \(self.config.lowBatteryThreshold)%")
                self.emitState()
                return
            }

            self.isManuallyActive = true
            self.lastReason = nil
            self.scheduleExpiration(minutes: minutes)
            self.acquireAssertions()
            self.emitState()
        }
    }

    public func deactivate(reason: String? = nil) {
        queue.async { [weak self] in
            guard let self else { return }
            self.isManuallyActive = false
            self.expiresAt = nil
            self.expirationTimer?.cancel()
            self.expirationTimer = nil
            self.lastReason = reason

            if self.activeTriggerAppName == nil {
                self.releaseAssertions()
            }
            self.emitState()
        }
    }

    public func currentState() -> KeepAwakeRuntimeState {
        queue.sync {
            makeRuntimeState()
        }
    }

    /// Pure decision helper for unit testing power transitions and low-battery rules.
    public static func evaluatePowerTransition(
        previous: PowerSourceStatus,
        current: PowerSourceStatus,
        isCurrentlyActive: Bool,
        config: KeepAwakeConfig
    ) -> (shouldActivate: Bool, shouldDeactivate: Bool, reason: String?) {
        // Low battery guard takes highest priority when on battery power
        if config.deactivateOnLowBattery,
           current.hasBattery,
           !current.isOnACPower,
           let pct = current.batteryPercentage,
           pct < config.lowBatteryThreshold {
            if isCurrentlyActive {
                return (false, true, L10n.t("电量低于 \(config.lowBatteryThreshold)%，已自动停止", "Stopped: battery below \(config.lowBatteryThreshold)%"))
            }
            return (false, false, nil)
        }

        // Charger connected transition
        if !previous.isOnACPower && current.isOnACPower && config.activateOnChargerConnect && !isCurrentlyActive {
            return (true, false, L10n.t("已连接电源，自动开启保持唤醒", "Activated on power connect"))
        }

        // Charger disconnected transition
        if previous.isOnACPower && !current.isOnACPower && config.deactivateOnChargerDisconnect && isCurrentlyActive {
            return (false, true, L10n.t("已断开电源，自动停止保持唤醒", "Stopped on power disconnect"))
        }

        return (false, false, nil)
    }

    public static func readCurrentPowerStatus() -> PowerSourceStatus {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef],
              !list.isEmpty else {
            return .desktopAC
        }

        var hasBattery = false
        var isOnAC = true
        var percentage: Int? = nil

        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            let type = desc[kIOPSTypeKey as String] as? String
            if type == (kIOPSInternalBatteryType as String) {
                hasBattery = true
                let state = desc[kIOPSPowerSourceStateKey as String] as? String
                isOnAC = (state == (kIOPSACPowerValue as String))
                if let current = desc[kIOPSCurrentCapacityKey as String] as? Int,
                   let maxCap = desc[kIOPSMaxCapacityKey as String] as? Int,
                   maxCap > 0 {
                    percentage = Int((Double(current) / Double(maxCap) * 100.0).rounded())
                }
            }
        }

        return PowerSourceStatus(hasBattery: hasBattery, isOnACPower: isOnAC, batteryPercentage: percentage)
    }

    // MARK: - Private Implementation

    private var effectiveIsActive: Bool {
        isManuallyActive || activeTriggerAppName != nil
    }

    private func shouldBlockForLowBattery(status: PowerSourceStatus) -> Bool {
        guard config.deactivateOnLowBattery,
              status.hasBattery,
              !status.isOnACPower,
              let pct = status.batteryPercentage else {
            return false
        }
        return pct < config.lowBatteryThreshold
    }

    private func evaluateInitialConditions() {
        lastPowerStatus = Self.readCurrentPowerStatus()
        evaluateTriggerApps()

        if config.activateOnLaunch && !shouldBlockForLowBattery(status: lastPowerStatus) {
            isManuallyActive = true
            scheduleExpiration(minutes: config.defaultDurationMinutes)
            acquireAssertions()
        } else if config.activateOnChargerConnect && lastPowerStatus.isOnACPower && lastPowerStatus.hasBattery {
            isManuallyActive = true
            scheduleExpiration(minutes: config.defaultDurationMinutes)
            acquireAssertions()
        } else if activeTriggerAppName != nil && !shouldBlockForLowBattery(status: lastPowerStatus) {
            acquireAssertions()
        }
        emitState()
    }

    private func scheduleExpiration(minutes: Int) {
        expirationTimer?.cancel()
        expirationTimer = nil

        guard minutes > 0 else {
            expiresAt = nil
            return
        }

        let targetDate = Date().addingTimeInterval(TimeInterval(minutes * 60))
        expiresAt = targetDate

        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .seconds(minutes * 60), leeway: .seconds(1))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.isManuallyActive = false
            self.expiresAt = nil
            self.expirationTimer?.cancel()
            self.expirationTimer = nil
            self.lastReason = L10n.t("定时已结束", "Timer finished")
            if self.activeTriggerAppName == nil {
                self.releaseAssertions()
            }
            self.emitState()
        }
        timer.resume()
        expirationTimer = timer
    }

    private func acquireAssertions() {
        releaseAssertions()

        let assertionType: CFString = config.allowDisplaySleep
            ? (kIOPMAssertionTypePreventUserIdleSystemSleep as CFString)
            : (kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString)

        var newID: IOPMAssertionID = 0
        let status = IOPMAssertionCreateWithName(
            assertionType,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "NeatMac Keep Awake" as CFString,
            &newID
        )
        if status == kIOReturnSuccess {
            assertionID = newID
            hasActiveAssertion = true
        }

        if config.keepAwakeWhenLidClosed {
            var lidID: IOPMAssertionID = 0
            let lidStatus = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventSystemSleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "NeatMac Keep Awake (Lid Closed)" as CFString,
                &lidID
            )
            if lidStatus == kIOReturnSuccess {
                lidAssertionID = lidID
                hasLidAssertion = true
            }
        }
    }

    private func releaseAssertions() {
        if hasActiveAssertion {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
            hasActiveAssertion = false
        }
        if hasLidAssertion {
            IOPMAssertionRelease(lidAssertionID)
            lidAssertionID = 0
            hasLidAssertion = false
        }
    }

    private func evaluateTriggerApps() {
        guard !config.triggerApps.isEmpty else {
            if activeTriggerAppName != nil {
                activeTriggerAppName = nil
                if !isManuallyActive {
                    releaseAssertions()
                }
            }
            return
        }

        let triggerIDs = Set(config.triggerApps.map { $0.bundleIdentifier.lowercased() })
        let running = NSWorkspace.shared.runningApplications
        let matched = running.first { app in
            guard let bid = app.bundleIdentifier?.lowercased() else { return false }
            return triggerIDs.contains(bid)
        }

        let newMatchName = matched?.localizedName ?? matched?.bundleIdentifier
        if newMatchName != activeTriggerAppName {
            activeTriggerAppName = newMatchName
            if effectiveIsActive && !shouldBlockForLowBattery(status: lastPowerStatus) {
                acquireAssertions()
            } else if !effectiveIsActive {
                releaseAssertions()
            }
        }
    }

    private func evaluateLowBatteryGuard(current: PowerSourceStatus) {
        if effectiveIsActive && shouldBlockForLowBattery(status: current) {
            isManuallyActive = false
            expiresAt = nil
            expirationTimer?.cancel()
            expirationTimer = nil
            releaseAssertions()
            lastReason = L10n.t("电量低于 \(config.lowBatteryThreshold)%，已自动停止", "Stopped: battery below \(config.lowBatteryThreshold)%")
        }
    }

    private func handlePowerSourceChanged() {
        let previous = lastPowerStatus
        let current = Self.readCurrentPowerStatus()
        lastPowerStatus = current

        let decision = Self.evaluatePowerTransition(
            previous: previous,
            current: current,
            isCurrentlyActive: effectiveIsActive,
            config: config
        )

        if decision.shouldDeactivate {
            isManuallyActive = false
            expiresAt = nil
            expirationTimer?.cancel()
            expirationTimer = nil
            releaseAssertions()
            lastReason = decision.reason
        } else if decision.shouldActivate {
            isManuallyActive = true
            scheduleExpiration(minutes: config.defaultDurationMinutes)
            acquireAssertions()
            lastReason = decision.reason
        }

        emitState()
    }

    private func registerWorkspaceObservers() {
        let nc = NSWorkspace.shared.notificationCenter

        let wakeObs = nc.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            guard let controller = self else { return }
            controller.queue.async {
                controller.lastPowerStatus = Self.readCurrentPowerStatus()
                if controller.config.activateAfterWake && !controller.shouldBlockForLowBattery(status: controller.lastPowerStatus) {
                    controller.isManuallyActive = true
                    controller.scheduleExpiration(minutes: controller.config.defaultDurationMinutes)
                    controller.acquireAssertions()
                    controller.lastReason = L10n.t("唤醒后已自动开启", "Activated after wake")
                }
                controller.emitState()
            }
        }

        let launchObs = nc.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            guard let controller = self else { return }
            controller.queue.async {
                controller.evaluateTriggerApps()
                controller.emitState()
            }
        }

        let terminateObs = nc.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            guard let controller = self else { return }
            controller.queue.async {
                controller.evaluateTriggerApps()
                controller.emitState()
            }
        }

        workspaceObservers = [wakeObs, launchObs, terminateObs]
    }

    private func unregisterWorkspaceObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers {
            nc.removeObserver(obs)
        }
        workspaceObservers.removeAll()
    }

    private func registerPowerSourceObserver() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { rawContext in
            guard let rawContext else { return }
            let controller = Unmanaged<KeepAwakeController>.fromOpaque(rawContext).takeUnretainedValue()
            controller.queue.async {
                controller.handlePowerSourceChanged()
            }
        }

        guard let runLoopSource = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() else {
            return
        }
        powerRunLoopSource = runLoopSource
        DispatchQueue.main.async {
            CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .defaultMode)
        }
    }

    private func unregisterPowerSourceObserver() {
        guard let source = powerRunLoopSource else { return }
        powerRunLoopSource = nil
        CFRunLoopSourceInvalidate(source)
        if Thread.isMainThread {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
        } else {
            DispatchQueue.main.async {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
            }
        }
    }

    private func makeRuntimeState() -> KeepAwakeRuntimeState {
        KeepAwakeRuntimeState(
            isActive: effectiveIsActive && hasActiveAssertion,
            expiresAt: isManuallyActive ? expiresAt : nil,
            activeTriggerAppName: activeTriggerAppName,
            powerStatus: lastPowerStatus,
            lastReason: lastReason
        )
    }

    private func emitState() {
        let state = makeRuntimeState()
        onStateChange?(state)
    }
}
