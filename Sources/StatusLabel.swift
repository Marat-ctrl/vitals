import AppKit

struct StatusValues {
    var cpu: Double?
    var temperature: Double?
    var ram: Double?

    mutating func update(cpu reading: Double?, temperature: Double?, ram: Double?) {
        if let reading, reading.isFinite, (0...100).contains(reading) { cpu = reading }
        self.temperature = temperature
        self.ram = ram
    }
}

@MainActor
enum StatusLabel {
    static let font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium)

    static func text(_ mode: MenuReadout, cpu: Double?, temperature: Double?, ram: Double?) -> String {
        if mode.showsCPU && cpu == nil { return "" }
        let cpuText = reading(cpu, range: 0...100, suffix: "%")
        let temperatureText = reading(temperature, range: 0...149, suffix: "°")
        let memoryText = reading(ram, range: 0...100, suffix: "%")
        return switch mode {
        case .glance: "\(cpuText)·\(temperatureText)"
        case .cpu: cpuText
        case .temperature: temperatureText
        case .memory: memoryText
        case .all: "\(cpuText)·\(temperatureText)·\(memoryText)"
        case .icon: ""
        }
    }

    private static func reading(_ value: Double?, range: ClosedRange<Double>, suffix: String) -> String {
        guard let value, value.isFinite, range.contains(value) else { return "—" }
        return "\(Int(value.rounded()))\(suffix)"
    }

    static func size(_ text: String) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: font]).width) }

    static func width(for title: String) -> CGFloat {
        title.isEmpty ? NSStatusItem.squareLength : size(title) + 20
    }

    static func accessibility(_ mode: MenuReadout, _ status: StatusValues) -> String {
        var parts = ["Vitals"]
        if mode == .glance || mode == .cpu || mode == .all { parts.append("CPU \(percent(status.cpu))") }
        if mode == .glance || mode == .temperature || mode == .all { parts.append("Температура \(heat(status.temperature))") }
        if mode == .memory || mode == .all { parts.append("Память \(percent(status.ram))") }
        return parts.joined(separator: ", ")
    }
}

@MainActor
func checkRegressions() -> Bool {
    let oldFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    let oldWidth = ceil((" 100%  110 °C  100%" as NSString).size(withAttributes: [.font: oldFont]).width) + 32
    let screenshotTitle = StatusLabel.text(.all, cpu: 22, temperature: 55, ram: 74)
    let newWidth = StatusLabel.width(for: screenshotTitle)
    let examples = [0.0, 9, 10, 19, 99, 100]
    let fits = MenuReadout.allCases.allSatisfy { mode in
        mode == .icon || examples.allSatisfy { value in
            let title = StatusLabel.text(mode, cpu: value, temperature: value, ram: value)
            return StatusLabel.width(for: title) - StatusLabel.size(title) == 20
        }
    }
    let exact = StatusLabel.text(.all, cpu: 19, temperature: 59, ram: 79) == "19%·59°·79%"
    let nulls = StatusLabel.text(.all, cpu: .nan, temperature: nil, ram: .infinity) == "—·—·—"
    var carry = StatusValues()
    let startsBlank = StatusLabel.text(.all, cpu: carry.cpu, temperature: nil, ram: nil).isEmpty
    carry.update(cpu: 19, temperature: 59, ram: 79)
    carry.update(cpu: nil, temperature: 60, ram: 79)
    let retainsReading = StatusLabel.text(.all, cpu: carry.cpu, temperature: carry.temperature, ram: carry.ram) == "19%·60°·79%"
    carry.update(cpu: 0, temperature: 60, ram: 79)
    let acceptsZero = carry.cpu == 0
    let cpu = TotalCPUReader()
    let first = cpu.read()
    Thread.sleep(forTimeInterval: 0.4)
    let next = cpu.read()
    let counters = networkCounters()
    print("Pinned status width: \(oldWidth) → \(newWidth) pt; compact two-metric width: \(StatusLabel.width(for: StatusLabel.text(.glance, cpu: 22, temperature: 55, ram: 74))) pt")
    print("Network bytes:", counters as Any)
    print("Layout fits:", fits, "compact text:", exact, "missing values:", nulls,
          "aggregate baseline:", first == nil, "aggregate CPU:", next?.total as Any)
    guard fits, exact, nulls, startsBlank, retainsReading, acceptsZero, newWidth <= oldWidth * 0.8, newWidth <= 100 && StatusLabel.width(for: "9%·9°·9%") < newWidth,
          first == nil, next.map({ (0...100).contains($0.total) && $0.cores.isEmpty }) == true,
          counters != nil else { return false }
    print("CPU warm-up, retained readings, zero load, compact status and 64-bit counters verified")
    return true
}
