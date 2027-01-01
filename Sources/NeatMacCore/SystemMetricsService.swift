import Darwin
import Foundation

public struct DiskSpaceInfo: Sendable {
    public let totalBytes: Int64
    public let availableBytes: Int64

    public var usedBytes: Int64 {
        max(0, totalBytes - availableBytes)
    }

    public var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(usedBytes) / Double(totalBytes)))
    }

    public init(totalBytes: Int64, availableBytes: Int64) {
        self.totalBytes = totalBytes
        self.availableBytes = availableBytes
    }
}

public struct MemoryUsageInfo: Sendable {
    public let totalBytes: Int64
    public let usedBytes: Int64
    public let activeBytes: Int64
    public let wiredBytes: Int64
    public let compressedBytes: Int64

    public var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(usedBytes) / Double(totalBytes)))
    }

    public init(totalBytes: Int64, usedBytes: Int64, activeBytes: Int64, wiredBytes: Int64, compressedBytes: Int64) {
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
        self.activeBytes = activeBytes
        self.wiredBytes = wiredBytes
        self.compressedBytes = compressedBytes
    }
}

public struct SystemMetricsSnapshot: Sendable {
    public let disk: DiskSpaceInfo
    public let memory: MemoryUsageInfo
    public let cpuUsageFraction: Double
    public let chipName: String
    public let macOSVersion: String
    public let uptimeSeconds: TimeInterval

    public init(
        disk: DiskSpaceInfo,
        memory: MemoryUsageInfo,
        cpuUsageFraction: Double,
        chipName: String,
        macOSVersion: String,
        uptimeSeconds: TimeInterval
    ) {
        self.disk = disk
        self.memory = memory
        self.cpuUsageFraction = cpuUsageFraction
        self.chipName = chipName
        self.macOSVersion = macOSVersion
        self.uptimeSeconds = uptimeSeconds
    }
}

public struct MemoryReclaimResult: Sendable, Equatable {
    public let beforeUsedBytes: Int64
    public let afterUsedBytes: Int64
    public let freedBytes: Int64
    public let totalBytes: Int64

    public init(beforeUsedBytes: Int64, afterUsedBytes: Int64, totalBytes: Int64) {
        self.beforeUsedBytes = beforeUsedBytes
        self.afterUsedBytes = afterUsedBytes
        self.freedBytes = max(0, beforeUsedBytes - afterUsedBytes)
        self.totalBytes = totalBytes
    }
}

/// Reads real-time macOS disk, memory, and CPU metrics using native Darwin / Foundation APIs.
public final class SystemMetricsService: @unchecked Sendable {
    private let lock = NSLock()
    private var previousCPUTicks: (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)?

    public init() {}

    public func captureSnapshot() -> SystemMetricsSnapshot {
        SystemMetricsSnapshot(
            disk: readDiskSpace(),
            memory: readMemoryUsage(),
            cpuUsageFraction: readCPUUsage(),
            chipName: readChipName(),
            macOSVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            uptimeSeconds: ProcessInfo.processInfo.systemUptime
        )
    }

    public func readDiskSpace(for url: URL = URL(fileURLWithPath: "/")) -> DiskSpaceInfo {
        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey
        ]
        guard let values = try? url.resourceValues(forKeys: keys) else {
            return DiskSpaceInfo(totalBytes: 0, availableBytes: 0)
        }
        let total = Int64(values.volumeTotalCapacity ?? 0)
        let available = values.volumeAvailableCapacityForImportantUsage ?? Int64(values.volumeAvailableCapacity ?? 0)
        return DiskSpaceInfo(totalBytes: total, availableBytes: available)
    }

    public func readMemoryUsage() -> MemoryUsageInfo {
        let total = Int64(ProcessInfo.processInfo.physicalMemory)
        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)

        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }

        guard result == KERN_SUCCESS else {
            return MemoryUsageInfo(totalBytes: total, usedBytes: 0, activeBytes: 0, wiredBytes: 0, compressedBytes: 0)
        }

        let pSize = Int64(pageSize)
        let active = Int64(vmStats.active_count) * pSize
        let wired = Int64(vmStats.wire_count) * pSize
        let compressed = Int64(vmStats.compressor_page_count) * pSize
        let used = min(total, active + wired + compressed)

        return MemoryUsageInfo(
            totalBytes: total,
            usedBytes: used,
            activeBytes: active,
            wiredBytes: wired,
            compressedBytes: compressed
        )
    }

    /// Gently nudges macOS VM to reclaim inactive and purgeable memory pages without requiring admin privileges.
    /// Caps temporary allocation strictly to avoid swap thrashing or UI stalls.
    public func reclaimMemory() -> MemoryReclaimResult {
        let before = readMemoryUsage()
        let total = before.totalBytes
        let freeableEstimate = max(0, total - before.wiredBytes - before.activeBytes)

        // Cap at the smallest of: 60% of freeable/inactive space, 22% of physical RAM, or 1.5 GB
        let hardCap: Int64 = 1_536 * 1024 * 1024
        let targetBytes = min(
            hardCap,
            min(Int64(Double(total) * 0.22), Int64(Double(freeableEstimate) * 0.60))
        )

        malloc_zone_pressure_relief(nil, 0)

        let chunkSize = 32 * 1024 * 1024 // 32 MB chunks
        let pageStride = 4096
        let chunkCount = Int(targetBytes / Int64(chunkSize))

        if chunkCount > 0 {
            var blocks: [UnsafeMutableRawPointer] = []
            blocks.reserveCapacity(chunkCount)
            for _ in 0..<chunkCount {
                guard let ptr = malloc(chunkSize) else { break }
                let bytePtr = ptr.assumingMemoryBound(to: UInt8.self)
                var offset = 0
                while offset < chunkSize {
                    bytePtr[offset] = 1
                    offset += pageStride
                }
                blocks.append(ptr)
            }
            for ptr in blocks {
                free(ptr)
            }
        }

        malloc_zone_pressure_relief(nil, 0)
        usleep(180_000)

        let after = readMemoryUsage()
        return MemoryReclaimResult(
            beforeUsedBytes: before.usedBytes,
            afterUsedBytes: after.usedBytes,
            totalBytes: total
        )
    }

    public func readCPUUsage() -> Double {
        var cpuInfo = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &cpuInfo) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, intPtr, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }

        let user = UInt64(cpuInfo.cpu_ticks.0)
        let system = UInt64(cpuInfo.cpu_ticks.1)
        let idle = UInt64(cpuInfo.cpu_ticks.2)
        let nice = UInt64(cpuInfo.cpu_ticks.3)

        lock.lock()
        let prev = previousCPUTicks
        previousCPUTicks = (user, system, idle, nice)
        lock.unlock()

        guard let prev else {
            let total = user + system + idle + nice
            guard total > 0 else { return 0 }
            return Double(user + system + nice) / Double(total)
        }

        let dUser = user >= prev.user ? user - prev.user : 0
        let dSystem = system >= prev.system ? system - prev.system : 0
        let dIdle = idle >= prev.idle ? idle - prev.idle : 0
        let dNice = nice >= prev.nice ? nice - prev.nice : 0
        let dTotal = dUser + dSystem + dIdle + dNice
        guard dTotal > 0 else { return 0 }
        return min(1.0, max(0.0, Double(dUser + dSystem + dNice) / Double(dTotal)))
    }

    private func readChipName() -> String {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        guard size > 0 else { return "Apple Silicon" }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0) == 0 else {
            return "Apple Silicon"
        }
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
