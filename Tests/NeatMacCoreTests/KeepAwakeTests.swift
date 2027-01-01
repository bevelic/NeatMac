import Foundation
import Testing
@testable import NeatMacCore

@Suite("KeepAwake Tests")
struct KeepAwakeTests {
    @Test("Power transition activates on charger connect, deactivates on disconnect and low battery")
    func powerTransitionDecisions() {
        var config = KeepAwakeConfig()
        config.activateOnChargerConnect = true
        config.deactivateOnChargerDisconnect = true
        config.deactivateOnLowBattery = true
        config.lowBatteryThreshold = 20

        let onBatteryHigh = PowerSourceStatus(hasBattery: true, isOnACPower: false, batteryPercentage: 65)
        let onACHigh = PowerSourceStatus(hasBattery: true, isOnACPower: true, batteryPercentage: 65)
        let onBatteryLow = PowerSourceStatus(hasBattery: true, isOnACPower: false, batteryPercentage: 18)
        let onACLow = PowerSourceStatus(hasBattery: true, isOnACPower: true, batteryPercentage: 15)

        // Charger plugged in -> activate
        let plugIn = KeepAwakeController.evaluatePowerTransition(
            previous: onBatteryHigh,
            current: onACHigh,
            isCurrentlyActive: false,
            config: config
        )
        #expect(plugIn.shouldActivate)
        #expect(!plugIn.shouldDeactivate)

        // Charger unplugged -> deactivate
        let unplug = KeepAwakeController.evaluatePowerTransition(
            previous: onACHigh,
            current: onBatteryHigh,
            isCurrentlyActive: true,
            config: config
        )
        #expect(!unplug.shouldActivate)
        #expect(unplug.shouldDeactivate)

        // Low battery while on battery -> deactivate
        let lowBatt = KeepAwakeController.evaluatePowerTransition(
            previous: onBatteryHigh,
            current: onBatteryLow,
            isCurrentlyActive: true,
            config: config
        )
        #expect(!lowBatt.shouldActivate)
        #expect(lowBatt.shouldDeactivate)

        // Low battery while plugged into AC -> should NOT deactivate
        let chargingLow = KeepAwakeController.evaluatePowerTransition(
            previous: onACLow,
            current: onACLow,
            isCurrentlyActive: true,
            config: config
        )
        #expect(!chargingLow.shouldDeactivate)
    }

    @Test("KeepAwakeConfigStore persists and reloads all settings")
    func configStorePersistence() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("KeepAwakeTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let url = tempDir.appendingPathComponent("keep_awake.json")
        let store = KeepAwakeConfigStore(fileURL: url)

        var config = KeepAwakeConfig()
        config.defaultDurationMinutes = 180
        config.allowDisplaySleep = true
        config.keepAwakeWhenLidClosed = true
        config.activateOnLaunch = true
        config.activateAfterWake = true
        config.activateOnChargerConnect = true
        config.deactivateOnChargerDisconnect = true
        config.deactivateOnLowBattery = true
        config.lowBatteryThreshold = 15
        config.triggerApps = [
            KeepAwakeAppTrigger(bundleIdentifier: "com.apple.FinalCut", displayName: "Final Cut Pro")
        ]

        store.save(config)
        let reloaded = KeepAwakeConfigStore(fileURL: url).load()
        #expect(reloaded == config)
    }
}
