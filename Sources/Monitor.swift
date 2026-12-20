import AppKit
import Observation
import SwiftUI
import ServiceManagement

enum Metric: String, CaseIterable, Identifiable {
    case cpu = "CPU", gpu = "GPU", memory = "Память", disk = "Диск", network = "Сеть"
    case temperature = "Температуры", battery = "Батарея", fans = "Вентиляторы", power = "Питание"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .cpu: "cpu"
        case .gpu: "square.stack.3d.up"
        case .memory: "memorychip"
        case .disk: "internaldrive"
        case .network: "arrow.up.arrow.down"
        case .temperature: "thermometer.medium"
        case .battery: "battery.75percent"
        case .fans: "fan"
        case .power: "bolt"
        }
    }
}

enum MenuReadout: String, CaseIterable {
    case glance = "CPU и температура", cpu = "CPU", temperature = "Температура", memory = "Память", all = "Все три", icon = "Только значок"
    var showsCPU: Bool { self == .cpu || self == .all || self == .glance }
}

struct Sample {
    var cpu: CPUReading?
    var menuCPU: Double?
    var memory: MemoryReading?
    var temperatures: [Temperature] = []
    var gpu: Double?
    var disk: Rates?
    var network: Rates?
    var storage: (used: Double, total: Double)?
    var battery = Battery()
}

final class Sampler: @unchecked Sendable {
    private let queue = DispatchQueue(label: "Vitals.metrics", qos: .utility)
    private let cpu = CPUReader(), thermal = ThermalReader()
    private let totalCPU = TotalCPUReader()
    private var menuMemory: MemoryReading?
    private var lastMenuMemory: Double = -.infinity
    private var diskRate = RateCounter(), networkRate = RateCounter()
    private var lastStorage: Double = -.infinity
    private var storage: (used: Double, total: Double)?

    func collect(detail: Bool, label: MenuReadout, sections: Set<Metric>, result: @escaping @Sendable (Sample) -> Void) {
        queue.async { result(self.sample(detail: detail, label: label, sections: sections)) }
    }

    private func sample(detail: Bool, label: MenuReadout, sections: Set<Metric>) -> Sample {
        func wants(_ section: Metric) -> Bool { detail && sections.contains(section) }
        var result = Sample()
        if label.showsCPU { result.menuCPU = totalCPU.read()?.total }
        if wants(.cpu) { result.cpu = cpu.read(perCore: true) }
        else { cpu.clear() }
        let now = ProcessInfo.processInfo.systemUptime
        if wants(.memory) || label == .memory || label == .all {
            if wants(.memory) || now - lastMenuMemory >= 3.5 {
                menuMemory = MemoryReading.read()
                lastMenuMemory = now
            }
            result.memory = menuMemory
        }
        if wants(.temperature) || label == .temperature || label == .all || label == .glance { result.temperatures = thermal.read(full: wants(.temperature)) }
        if wants(.gpu) { result.gpu = gpuLoad() }
        if wants(.disk) {
            if let counts = diskCounters() { result.disk = diskRate.read(counts.0, counts.1) }
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastStorage > 8 {
                lastStorage = now
                if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
                   let total = (attrs[.systemSize] as? NSNumber)?.doubleValue,
                   let free = (attrs[.systemFreeSize] as? NSNumber)?.doubleValue {
                    storage = (max(0, total - free), total)
                }
            }
            result.storage = storage
        } else { diskRate.clear() }
        if wants(.network) {
            if let counts = networkCounters() { result.network = networkRate.read(counts.0, counts.1) }
        } else { networkRate.clear() }
        if wants(.battery) || wants(.power) || wants(.temperature) && !result.temperatures.contains(where: { $0.group == "Батарея" }) {
            result.battery = Battery.read()
            if let t = result.battery.temperature, wants(.temperature),
               !result.temperatures.contains(where: { $0.group == "Батарея" }) {
                result.temperatures.append(Temperature(id: "Батарея", celsius: t))
            }
        }
        return result
    }
}

struct SamplePoint: Identifiable {
    let second: Double
    let value: Double
    var id: Double { second }
}

@MainActor @Observable
final class Monitor {
    private let sampler = Sampler()
    private let defaults = UserDefaults.standard
    private var timer: Timer?
    private var pressureSource: DispatchSourceMemoryPressure?
    private var detailed = false
    private var sampling = false
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private(set) var status = StatusValues()
    @ObservationIgnored private var verifying = false
    @ObservationIgnored private var warmingCPU = false
    var onStatus: (() -> Void)?
    var sample = Sample()
    var cpuHistory: [SamplePoint] = []
    var gpuHistory: [SamplePoint] = []
    var heatHistory: [SamplePoint] = []
    var pressure = "н/д"
    var pressureColor = Color.secondary
    var settings = false
    var instant = 0.0
    var loginStatus: String?

    var sectionSet: Set<Metric> {
        didSet { if !verifying { defaults.set(sectionSet.map(\.rawValue), forKey: "sections") }; invalidateSample() }
    }
    var interval: Double {
        didSet { if !verifying { defaults.set(interval, forKey: "interval") }; schedule() }
    }
    var readout: MenuReadout {
        didSet { if !verifying { defaults.set(readout.rawValue, forKey: "readout") }; onStatus?(); schedule() }
    }
    var login: Bool { SMAppService.mainApp.status == .enabled }

    init() {
        let saved = defaults.double(forKey: "interval")
        interval = [0.5, 1, 2, 5].contains(saved) ? saved : 1
        readout = defaults.string(forKey: "readout").flatMap(MenuReadout.init(rawValue:)) ?? .glance
        sectionSet = defaults.stringArray(forKey: "sections")
            .map { Set($0.compactMap(Metric.init(rawValue:))) } ?? Set(Metric.allCases)
        refreshPressure()
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.refreshPressure(event: self?.pressureSource?.data) }
        }
        pressureSource = source
        source.resume()
    }

    func prepareVerification() {
        verifying = true
        sectionSet = Set(Metric.allCases)
        interval = 1
        readout = .all
    }

    func setDetailed(_ flag: Bool) {
        detailed = flag
        if !flag {
            sample = Sample()
            cpuHistory.removeAll()
            gpuHistory.removeAll()
            heatHistory.removeAll()
        }
        schedule()
    }

    private func invalidateSample() {
        generation += 1
        tick()
    }

    func schedule() {
        timer?.invalidate()
        generation += 1
        guard detailed || readout != .icon else { timer = nil; return }
        let period = detailed ? interval : max(interval, 2)
        let timer = Timer(timeInterval: period, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = period * 0.15
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        tick()
    }

    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginStatus = SMAppService.mainApp.status == .requiresApproval ? "Подтвердите запуск в настройках macOS." : nil
        } catch { loginStatus = error.localizedDescription }
    }

    private func refreshPressure(event: DispatchSource.MemoryPressureEvent? = nil) {
        let level = systemInt("kern.memorystatus_vm_pressure_level")
        if event?.contains(.critical) == true || (event == nil && level == 4) {
            pressure = "Критическая"; pressureColor = .red
        } else if event?.contains(.warning) == true || (event == nil && level == 2) {
            pressure = "Повышенная"; pressureColor = .orange
        } else if event?.contains(.normal) == true || level == 1 {
            pressure = "Нормальная"; pressureColor = .green
        }
    }

    private func tick() {
        guard !sampling else { return }
        guard detailed || readout != .icon else { return }
        sampling = true
        let ticket = generation
        sampler.collect(detail: detailed, label: readout, sections: sectionSet) { [weak self] value in
            Task { @MainActor in
                guard let self else { return }
                self.sampling = false
                guard self.generation == ticket else { self.tick(); return }
                let peak = ThermalReader.cpuPeak(value.temperatures)
                self.status.update(cpu: value.menuCPU, temperature: peak, ram: value.memory?.percent)
                if self.readout.showsCPU, self.status.cpu == nil, !self.warmingCPU {
                    self.warmingCPU = true
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(for: .milliseconds(250))
                        self?.tick()
                    }
                }
                self.onStatus?()
                guard self.detailed else { return }
                self.sample = value
                let t = ProcessInfo.processInfo.systemUptime
                self.instant = t
                Self.record(value.cpu?.total, at: t, in: &self.cpuHistory)
                Self.record(value.gpu, at: t, in: &self.gpuHistory)
                Self.record(peak, at: t, in: &self.heatHistory)
            }
        }
    }

    private static func record(_ value: Double?, at t: Double, in history: inout [SamplePoint]) {
        history.removeAll { $0.second < t - 60 }
        if let value { history.append(SamplePoint(second: t, value: value)) }
    }
}
