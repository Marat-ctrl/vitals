import AppKit
import SwiftUI

@MainActor
final class MenuController: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let monitor = Monitor()
    private let popover = NSPopover()
    private var item: NSStatusItem!
    private var keyMonitor: Any?
    private var statusText: String?
    private var statusMode: MenuReadout?
    private var renderedCPU = false
    private var blankAfterReading = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "waveform.path.ecg", accessibilityDescription: "Vitals")?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
        item.button?.imagePosition = .imageLeft
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.toolTip = "Vitals"
        let verifying = CommandLine.arguments.contains("--verify-panel")
        popover.behavior = verifying ? .applicationDefined : .transient
        popover.contentSize = NSSize(width: 380, height: 526)
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.delegate = self
        monitor.onStatus = { [weak self] in self?.updateStatus() }
        updateStatus()
        monitor.schedule()
        if verifying {
            monitor.prepareVerification()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self else { exit(2) }
                self.toggle()
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.1) {
                    let visible = self.popover.isShown && self.popover.contentViewController?.view.window?.isVisible == true
                    let status = self.item.button?.isHidden == false && self.item.button?.window != nil
                    let data = self.monitor.sample.cpu != nil && self.monitor.sample.memory != nil
                    let width = self.popover.contentSize.width
                    let menuWidth = self.item.length
                    let labelWidth = self.statusText.map { StatusLabel.width(for: $0) }
                    let statusFits = labelWidth == menuWidth
                    print("view bounds:", self.item.button?.bounds.width as Any, "title:", self.statusText as Any)
                    print("status=\(status) popover=\(visible) cpu+memory=\(data) panelWidth=\(width) menuWidth=\(menuWidth)")
                    self.popover.performClose(nil)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                        let closed = !self.popover.isShown && self.popover.contentViewController == nil
                        let closedCPU = self.monitor.status.cpu != nil && !self.blankAfterReading
                        print("closed=\(closed) CPU preserved across opening and closing=\(closedCPU)")
                        fflush(stdout)
                        exit(status && visible && data && width > 200 && statusFits && menuWidth > 30 && menuWidth < 114 && closed && closedCPU ? 0 : 2)
                    }
                }
            }
        }
    }

    private func updateStatus() {
        let values = monitor.status
        let mode = monitor.readout.showsCPU && values.cpu == nil ? .icon : monitor.readout
        let text = StatusLabel.text(mode, cpu: values.cpu, temperature: values.temperature, ram: values.ram)
        if monitor.readout.showsCPU {
            if renderedCPU && (text.isEmpty || text.hasPrefix("—")) { blankAfterReading = true }
            if !text.isEmpty && !text.hasPrefix("—") { renderedCPU = true }
        }
        if statusText == text && statusMode == mode { return }
        if statusMode != mode {
            item.button?.imagePosition = mode == .icon ? .imageOnly : .imageLeft
        }
        statusText = text
        statusMode = mode
        item.button?.attributedTitle = NSAttributedString(string: text, attributes: [.font: StatusLabel.font])
        let length = StatusLabel.width(for: text)
        if item.length != length { item.length = length }
        item.button?.setAccessibilityLabel(StatusLabel.accessibility(mode, values))
    }

    @objc private func toggle() {
        if popover.isShown { popover.performClose(nil); return }
        guard let button = item.button else { return }
        popover.contentViewController = NSHostingController(rootView: Panel(model: monitor))
        popover.contentSize = NSSize(width: 380, height: 526)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        monitor.setDetailed(true)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, self?.popover.isShown == true {
                self?.popover.performClose(nil)
                return nil
            }
            return event
        }
    }

    func popoverDidClose(_ notification: Notification) {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor); self.keyMonitor = nil }
        popover.contentViewController = nil
        monitor.setDetailed(false)
    }
}

func checkMetrics() -> Bool {
    let reader = CPUReader(), thermal = ThermalReader()
    _ = reader.read(perCore: true)
    Thread.sleep(forTimeInterval: 0.6)
    let cpu = reader.read(perCore: true)
    let memory = MemoryReading.read()
    let temp = thermal.read()
    let gpu = gpuLoad()
    let disk = diskCounters(), net = networkCounters(), battery = Battery.read()
    var rate = RateCounter()
    let prime = rate.read(30, 60)
    Thread.sleep(forTimeInterval: 0.02)
    let validRate = rate.read(60, 120)
    let reset = rate.read(10, 5)
    print("CPU:", cpu?.total as Any, cpu?.cores.map { "\($0.name)=\(Int($0.load))" } ?? [])
    print("RAM:", memory?.used as Any, "swap:", memory?.swap as Any, "pressure:", systemInt("kern.memorystatus_vm_pressure_level") as Any)
    print("GPU:", gpu as Any, "disk I/O:", disk != nil, "network:", net != nil)
    print("Battery:", battery.charge as Any, "cycles:", battery.cycles as Any, "watts:", battery.watts as Any)
    print("Temperatures:", temp.count, "CPU peak:", ThermalReader.cpuPeak(temp) as Any, "battery:", battery.temperature as Any)
    for sensor in temp { print(sensor.group, sensor.id, String(format: "%.2f", sensor.celsius)) }
    return cpu.map { (0...100).contains($0.total) && $0.cores.count == ProcessInfo.processInfo.activeProcessorCount } == true
        && memory.map { $0.total > 0 && (0...$0.total).contains($0.used) } == true
        && disk != nil && net != nil && prime == nil && (validRate?.first ?? 0) > 0 && reset == nil
}

@main
struct VitalsMain {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--check-regressions") { exit(checkRegressions() ? 0 : 1) }
        if CommandLine.arguments.contains("--check") { exit(checkMetrics() ? 0 : 1) }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = MenuController()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
