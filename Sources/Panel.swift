import SwiftUI
import Charts

struct Panel: View {
    @Bindable var model: Monitor
    private var settings: Bool { model.settings }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            header.padding(16)
            Divider()
            ScrollView {
                if settings { preferences.padding(14) }
                else if model.sectionSet.isEmpty {
                    ContentUnavailableView("Нет выбранных метрик", systemImage: "slider.horizontal.3")
                        .padding(.vertical, 22)
                } else {
                    #if LIQUID_GLASS
                    if #available(macOS 26, *) {
                        GlassEffectContainer(spacing: 8) { sections }
                    } else { sections }
                    #else
                    sections
                    #endif
                }
            }
            .frame(height: 425)
            Divider()
            HStack {
                Label("Обновление · \(model.interval.formatted()) с", systemImage: "waveform.path")
                Spacer()
                Button("Выйти") { NSApplication.shared.terminate(nil) }.buttonStyle(.plain)
            }
            .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 16).padding(.vertical, 10)
        }
        .frame(width: 380)
        .background(windowMaterial)
    }

    @ViewBuilder private var windowMaterial: some View {
        #if LIQUID_GLASS
        if #available(macOS 26, *) { Color.clear }
        else { Rectangle().fill(.ultraThinMaterial) }
        #else
        Rectangle().fill(.ultraThinMaterial)
        #endif
    }

    private var header: some View {
        HStack(spacing: 11) {
            Image(systemName: "waveform.path.ecg").font(.title2.weight(.medium))
                .foregroundStyle(.teal).frame(width: 33, height: 33)
                .background(.teal.opacity(0.10), in: .rect(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 2) {
                Text("Vitals").font(.system(.title2, design: .rounded, weight: .semibold))
                Text(settings ? "Настройки" : "Состояние Mac").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) { model.settings.toggle() }
            } label: {
                Image(systemName: settings ? "chart.bar.xaxis" : "gearshape")
                    .font(.system(size: 15)).frame(width: 30, height: 28)
            }
            .help(settings ? "Показатели" : "Настройки")
            .accessibilityLabel(settings ? "Показатели" : "Настройки")
            .buttonStyle(.borderless)
        }
    }

    private var sections: some View {
        LazyVStack(spacing: 9) {
            ForEach(Metric.allCases.filter { model.sectionSet.contains($0) }) { metric in
                card(metric)
            }
        }.padding(14)
    }

    private var preferences: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Интервал", selection: $model.interval) {
                ForEach([0.5, 1, 2, 5], id: \.self) { Text("\($0.formatted()) с").tag($0) }
            }.pickerStyle(.segmented)
            Picker("В строке меню", selection: $model.readout) {
                ForEach(MenuReadout.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Toggle("Запускать при входе", isOn: Binding(get: { model.login }, set: model.setLogin))
            if let status = model.loginStatus { Text(status).font(.caption).foregroundStyle(.secondary) }
            Divider()
            Text("Карточки").font(.headline)
            ForEach(Metric.allCases) { metric in
                Toggle(metric.rawValue, isOn: Binding(
                    get: { model.sectionSet.contains(metric) },
                    set: { if $0 { model.sectionSet.insert(metric) } else { model.sectionSet.remove(metric) } }
                ))
            }
        }.padding(7).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func card(_ metric: Metric) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(metric.rawValue, systemImage: metric.icon).font(.headline)
            content(metric)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(CardSurface())
    }

    @ViewBuilder private func content(_ metric: Metric) -> some View {
        let sample = model.sample
        switch metric {
        case .cpu:
            gauge(sample.cpu?.total, history: model.cpuHistory, tint: .teal)
            if let cpu = sample.cpu, !cpu.cores.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 6) {
                    ForEach(cpu.cores, id: \.name) { core in
                        VStack(spacing: 3) {
                            Text(core.name).foregroundStyle(.secondary)
                            Text(percent(core.load)).monospacedDigit()
                        }.frame(maxWidth: .infinity).padding(5)
                        .background(.primary.opacity(0.045), in: .rect(cornerRadius: 6))
                    }
                }.font(.caption)
            }
            row("Частота", frequency)
        case .gpu:
            gauge(sample.gpu, history: model.gpuHistory, tint: .indigo)
            row("Частота", unavailable)
        case .memory:
            HStack {
                Text("Давление").font(.subheadline)
                Spacer()
                Text(model.pressure).foregroundStyle(model.pressureColor).font(.subheadline)
            }
            if let memory = sample.memory {
                ProgressView(value: memory.percent, total: 100).tint(.teal)
                row("Занято / всего", "\(bytes(memory.used)) / \(bytes(memory.total))")
                row("Свободно", bytes(memory.free))
                row("Закреплено / сжато", "\(bytes(memory.wired)) / \(bytes(memory.compressed))")
                row("Кэш / swap", "\(bytes(memory.cached)) / \(bytes(memory.swap))")
            } else { row("Объём", unavailable) }
        case .disk:
            row("Занято / всего", sample.storage.map { "\(bytes($0.used)) / \(bytes($0.total))" } ?? unavailable)
            row("Чтение", speed(sample.disk?.first))
            row("Запись", speed(sample.disk?.second))
        case .network:
            row("Приём", speed(sample.network?.first))
            row("Отправка", speed(sample.network?.second))
        case .temperature:
            let peak = ThermalReader.cpuPeak(sample.temperatures)
            HStack {
                Text(heat(peak)).font(.system(.title3, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(peak.map(heatColor) ?? .secondary)
                Text("пик CPU").font(.caption).foregroundStyle(.secondary)
                Spacer()
                spark(model.heatHistory, tint: peak.map(heatColor) ?? .teal, range: 15...110)
            }
            let groups = Dictionary(grouping: sample.temperatures, by: \.group)
            ForEach(["CPU · P-ядра", "CPU · E-ядра", "CPU · чип", "GPU", "SSD", "Батарея", "Память", "Корпус", "Другие"], id: \.self) { group in
                if let sensors = groups[group], !sensors.isEmpty {
                    DisclosureGroup {
                        ForEach(sensors) { sensor in row(sensor.id, heat(sensor.celsius), color: heatColor(sensor.celsius)) }
                    } label: {
                        row(group, heat(sensors.map(\.celsius).max()), color: heatColor(sensors.map(\.celsius).max() ?? 0))
                    }
                } else if group != "Другие" { row(group, unavailable) }
            }.font(.subheadline)
        case .battery:
            row("Заряд", percent(sample.battery.charge))
            row("Циклы", sample.battery.cycles.map(String.init) ?? unavailable)
            row("Состояние", sample.battery.state)
            row("Мощность батареи", watts(sample.battery.watts))
        case .fans:
            row("Обороты", systemModel.hasPrefix("Mac15,12") || systemModel.hasPrefix("Mac15,13") ? "Нет вентилятора" : unavailable)
        case .power:
            row("CPU / GPU", unavailable)
            row("Весь Mac", unavailable)
            row("Батарея", watts(sample.battery.watts))
        }
    }

    private func gauge(_ load: Double?, history: [SamplePoint], tint: Color) -> some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().stroke(tint.opacity(0.18), lineWidth: 3)
                Circle().trim(from: 0, to: (load ?? 0) / 100).stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: load)
            }.frame(width: 22, height: 22)
            Text(percent(load)).font(.system(.title3, design: .rounded, weight: .semibold)).monospacedDigit()
            Spacer()
            spark(history, tint: tint, range: 0...100).frame(width: 136)
        }
    }

    private func spark(_ data: [SamplePoint], tint: Color, range: ClosedRange<Double>) -> some View {
        Chart(data) { point in
            AreaMark(x: .value("Время", point.second), yStart: .value("Низ", range.lowerBound), yEnd: .value("Значение", point.value))
                .foregroundStyle(.linearGradient(colors: [tint.opacity(0.28), tint.opacity(0)], startPoint: .top, endPoint: .bottom))
            LineMark(x: .value("Время", point.second), y: .value("Значение", point.value))
                .foregroundStyle(tint).lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
        .chartXScale(domain: (model.instant - 60)...model.instant)
        .chartYScale(domain: range)
        .chartXAxis(.hidden).chartYAxis(.hidden)
        .frame(width: 126, height: 25)
        .accessibilityHidden(true)
    }

    private func row(_ title: String, _ value: String, color: Color = .primary) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value).monospacedDigit().foregroundStyle(color)
        }.font(.subheadline)
    }

    private func heatColor(_ value: Double) -> Color {
        switch value {
        case ..<37: .blue
        case ..<65: .teal
        case ..<85: .orange
        default: .red
        }
    }
}

struct CardSurface: ViewModifier {
    func body(content: Content) -> some View {
        #if LIQUID_GLASS
        if #available(macOS 26, *) { content.glassEffect(.regular, in: .rect(cornerRadius: 14)) }
        else { content.background(.ultraThinMaterial, in: .rect(cornerRadius: 14)) }
        #else
        content.background(.ultraThinMaterial, in: .rect(cornerRadius: 14))
        #endif
    }
}

let unavailable = "н/д"
let systemModel: String = {
    var data = [CChar](repeating: 0, count: 128)
    var size = data.count
    guard sysctlbyname("hw.model", &data, &size, nil, 0) == 0 else { return "" }
    return String(cString: data)
}()
let frequency = systemInt("hw.cpufrequency").flatMap { $0 > 0 ? "\((Double($0) / 1e9).formatted(.number.precision(.fractionLength(2)))) ГГц (ном.)" : nil } ?? unavailable
func percent(_ value: Double?) -> String { value.map { "\(Int($0.rounded()))%" } ?? unavailable }
func heat(_ value: Double?) -> String { value.map { "\(Int($0.rounded())) °C" } ?? unavailable }
func watts(_ value: Double?) -> String { value.map { "\($0.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always()))) Вт" } ?? unavailable }
func bytes(_ value: Double?) -> String {
    value.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .memory) } ?? unavailable
}
func speed(_ value: Double?) -> String {
    value.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) + "/с" } ?? unavailable
}
