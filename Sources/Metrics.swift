import Foundation
import Darwin
import IOKit
import IOKit.ps

func systemInt(_ key: String) -> Int? {
    var value: Int32 = 0
    var size = MemoryLayout.size(ofValue: value)
    return sysctlbyname(key, &value, &size, nil, 0) == 0 ? Int(value) : nil
}

func ioProperties(_ name: String, _ visit: ([String: Any]) -> Void) {
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(name), &iterator) == KERN_SUCCESS else { return }
    defer { IOObjectRelease(iterator) }
    while case let entry = IOIteratorNext(iterator), entry != 0 {
        var properties: Unmanaged<CFMutableDictionary>?
        if IORegistryEntryCreateCFProperties(entry, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
           let values = properties?.takeRetainedValue() as? [String: Any] {
            visit(values)
        }
        IOObjectRelease(entry)
    }
}

func coreNamesFromDeviceTree() -> [Int: String] {
    let node = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
    guard node != 0 else { return [:] }
    defer { IOObjectRelease(node) }
    var iterator: io_iterator_t = 0
    guard IORegistryEntryGetChildIterator(node, "IODeviceTree", &iterator) == KERN_SUCCESS else { return [:] }
    defer { IOObjectRelease(iterator) }
    var cores: [Int: Character] = [:]
    while case let entry = IOIteratorNext(iterator), entry != 0 {
        defer { IOObjectRelease(entry) }
        guard let index = IORegistryEntryCreateCFProperty(entry, "logical-cpu-id" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber,
              let bytes = IORegistryEntryCreateCFProperty(entry, "cluster-type" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Data,
              let byte = bytes.first, byte == 69 || byte == 80 else { continue }
        cores[index.intValue] = Character(UnicodeScalar(byte))
    }
    var counts: [Character: Int] = [:]
    return Dictionary(uniqueKeysWithValues: cores.sorted { $0.key < $1.key }.map { index, kind in
        counts[kind, default: 0] += 1
        return (index, "\(kind)\(counts[kind, default: 0])")
    })
}

struct CoreReading {
    let name: String
    let load: Double
}

struct CPUReading {
    let total: Double
    let cores: [CoreReading]
}

final class CPUReader {
    private var previous: [[UInt32]] = []
    private let host = mach_host_self()
    private lazy var names = coreNamesFromDeviceTree()
    deinit { mach_port_deallocate(mach_task_self_, host) }

    func clear() { previous.removeAll(keepingCapacity: true) }

    func read(perCore: Bool) -> CPUReading? {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var words: mach_msg_type_number_t = 0
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &count, &info, &words) == KERN_SUCCESS,
              let info else { return nil }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)),
                          vm_size_t(Int(words) * MemoryLayout<integer_t>.stride))
        }
        let states = Int(CPU_STATE_MAX)
        guard Int(words) >= Int(count) * states else { return nil }
        let current = (0..<Int(count)).map { core in
            (0..<states).map { UInt32(bitPattern: info[core * states + $0]) }
        }
        let last = previous
        previous = current
        guard last.count == current.count, !last.isEmpty else { return nil }
        var allBusy = 0.0, allTicks = 0.0
        let loads = current.enumerated().map { index, ticks -> CoreReading in
            let deltas = zip(ticks, last[index]).map { Double($0 &- $1) }
            let total = deltas.reduce(0, +)
            let busy = total - deltas[Int(CPU_STATE_IDLE)]
            allBusy += busy
            allTicks += total
            let name = perCore ? (names[index] ?? "\(index + 1)") : ""
            return CoreReading(name: name, load: total > 0 ? busy / total * 100 : 0)
        }
        guard allTicks > 0 else { return nil }
        return CPUReading(total: allBusy / allTicks * 100, cores: perCore ? loads : [])
    }
}

struct MemoryReading {
    let total: Double, used: Double, free: Double, wired: Double, compressed: Double, cached: Double
    let swap: Double?
    var percent: Double { used / total * 100 }

    static func read() -> Self? {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let bytes = Double(ProcessInfo.processInfo.physicalMemory)
        let page = Double(vm_kernel_page_size)
        let free = Double(stats.free_count) * page
        let wired = Double(stats.wire_count) * page
        let compressed = Double(stats.compressor_page_count) * page
        let cached = Double(stats.external_page_count) * page + Double(stats.purgeable_count) * page
        let used = min(bytes, max(0, (Double(stats.internal_page_count) - Double(stats.purgeable_count)) * page + wired + compressed))
        var swap = xsw_usage()
        var swapSize = MemoryLayout.size(ofValue: swap)
        let swapBytes = sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 ? Double(swap.xsu_used) : nil
        return Self(total: bytes, used: used, free: free, wired: wired, compressed: compressed, cached: cached, swap: swapBytes)
    }
}

struct Rates {
    let first: Double, second: Double
}
struct RateCounter {
    private var last: (Double, UInt64, UInt64)?
    mutating func clear() { last = nil }
    mutating func read(_ first: UInt64, _ second: UInt64) -> Rates? {
        let now = ProcessInfo.processInfo.systemUptime
        let old = last
        last = (now, first, second)
        guard let old, now > old.0, first >= old.1, second >= old.2 else { return nil }
        return Rates(first: Double(first - old.1) / (now - old.0), second: Double(second - old.2) / (now - old.0))
    }
}

func diskCounters() -> (UInt64, UInt64)? {
    var result: (UInt64, UInt64)?
    ioProperties("IOBlockStorageDriver") { props in
        guard let stats = props["Statistics"] as? [String: NSNumber],
              let read = stats["Bytes (Read)"], let write = stats["Bytes (Write)"] else { return }
        result = ((result?.0 ?? 0) &+ read.uint64Value, (result?.1 ?? 0) &+ write.uint64Value)
    }
    return result
}

func networkCounters() -> (UInt64, UInt64)? {
    var received: UInt64 = 0, sent: UInt64 = 0
    return VitalsNetworkCounters(&received, &sent) ? (received, sent) : nil
}

final class TotalCPUReader {
    private let host = mach_host_self()
    private var previous: (UInt32, UInt32, UInt32, UInt32)?
    deinit { mach_port_deallocate(mach_task_self_, host) }

    func read() -> CPUReading? {
        var stats = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let current = stats.cpu_ticks
        let last = previous
        previous = current
        guard let last else { return nil }
        let idle = Double(current.2 &- last.2)
        let busy = Double(current.0 &- last.0) + Double(current.1 &- last.1) + Double(current.3 &- last.3)
        guard busy + idle > 0 else { return nil }
        return CPUReading(total: busy / (busy + idle) * 100, cores: [])
    }
}

struct Battery {
    var charge: Double?
    var cycles: Int?
    var watts: Double?
    var temperature: Double?
    var state = "н/д"

    static func read() -> Self {
        var result = Self()
        if let sourceInfo = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let sources = IOPSCopyPowerSourcesList(sourceInfo)?.takeRetainedValue() as? [CFTypeRef] {
            for source in sources {
                guard let props = IOPSGetPowerSourceDescription(sourceInfo, source)?.takeUnretainedValue() as? [String: Any],
                      props[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
                if let current = props[kIOPSCurrentCapacityKey] as? NSNumber,
                   let max = props[kIOPSMaxCapacityKey] as? NSNumber, max.doubleValue > 0 {
                    result.charge = current.doubleValue / max.doubleValue * 100
                }
                let charging = props[kIOPSIsChargingKey] as? Bool ?? false
                result.state = charging ? "Заряжается" : (props[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue ? "От адаптера" : "От батареи")
                break
            }
        }
        ioProperties("AppleSmartBattery") { props in
            result.cycles = (props["CycleCount"] as? NSNumber)?.intValue
            if let a = (props["InstantAmperage"] ?? props["Amperage"]) as? NSNumber,
               let v = props["Voltage"] as? NSNumber {
                result.watts = Double(Int32(truncatingIfNeeded: a.int64Value)) * v.doubleValue / 1_000_000
            }
            if let raw = (props["Temperature"] as? NSNumber)?.doubleValue {
                let t = [raw / 10 - 273.15, raw / 100].first { (15...80).contains($0) } ?? 0
                if t > 0 && t < 80 { result.temperature = t }
            }
        }
        return result
    }
}

struct Temperature: Identifiable {
    let id: String
    let celsius: Double
    var group: String {
        let key = id.lowercased()
        if id.hasPrefix("Tp") || key.contains("pacc") || key.contains("pcpu") { return "CPU · P-ядра" }
        if id.hasPrefix("Te") || key.contains("eacc") || key.contains("ecpu") { return "CPU · E-ядра" }
        if id == "TCMz" || id.hasPrefix("TC") && id != "TCMb" { return "CPU · чип" }
        if id.hasPrefix("TG") || id.hasPrefix("Tg") || key.contains("gpu") || key.contains("gacc") { return "GPU" }
        if id.hasPrefix("TH") || key.contains("nand") || key.contains("ssd") { return "SSD" }
        if id == "TCMb" || id.hasPrefix("Tm") || key.contains("dram") || key.contains("memory") { return "Память" }
        if id.hasPrefix("TB") || key.contains("battery") || key == "батарея" { return "Батарея" }
        if id.hasPrefix("Ts") || key.contains("tskin") || key.contains("skin") { return "Корпус" }
        return "Другие"
    }
}

final class ThermalReader {
    private var lastRead: Double = -.infinity
    private var lastWasFull = false
    private var readings: [Temperature] = []
    func read(full: Bool = true) -> [Temperature] {
        let now = ProcessInfo.processInfo.systemUptime
        guard (full && !lastWasFull) || now - lastRead >= (full ? 1.8 : 3.0) else { return readings }
        lastRead = now
        lastWasFull = full
        let hid = full ? (VitalsCopyTemperatures() as NSArray) as? [[String: Any]] ?? [] : []
        let smc = (VitalsCopySMCTemperatures(full) as NSArray) as? [[String: Any]] ?? []
        let raw = hid + smc
        var unique: [String: Double] = [:]
        for item in raw {
            guard let name = item["name"] as? String, let value = item["value"] as? Double else { continue }
            unique[name] = max(unique[name] ?? 0, value)
        }
        readings = unique.sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
            .map { Temperature(id: $0.key, celsius: $0.value) }
        return readings
    }
    static func cpuPeak(_ readings: [Temperature]) -> Double? {
        readings.filter { $0.group.hasPrefix("CPU") }.map(\.celsius).max()
    }
}

func gpuLoad() -> Double? {
    var result: Double?
    ioProperties("IOAccelerator") { props in
        guard let stats = props["PerformanceStatistics"] as? [String: NSNumber],
              let load = stats["Device Utilization %"]?.doubleValue, (0...100).contains(load) else { return }
        result = max(result ?? 0, load)
    }
    return result
}
