import AppKit
import Charts
import SwiftUI

extension AppModel {
    enum Pane: String, CaseIterable, Identifiable {
        case lastSleep = "Last sleep"
        case history = "History"
        case suggestions = "What to try next"
        case details = "Details"
        case setup = "Setup check"
        case report = "Report for GitHub"

        var id: String { rawValue }

        var symbol: String {
            switch self {
            case .lastSleep: return "moon.zzz"
            case .history: return "chart.bar"
            case .suggestions: return "lightbulb"
            case .details: return "list.bullet.rectangle"
            case .setup: return "checklist"
            case .report: return "doc.text"
            }
        }
    }
}

struct MainWindow: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationSplitView {
            List(selection: $model.section) {
                ForEach(AppModel.Pane.allCases) { s in
                Label {
                    HStack {
                        Text(s.rawValue)
                        if s == .suggestions, !model.suggestions.isEmpty {
                            Spacer()
                            Text("\(model.suggestions.count)").foregroundStyle(Theme.warn).fontWeight(.semibold)
                        }
                    }
                } icon: {
                    Image(systemName: s.symbol)
                }
                .tag(s)
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
            .onAppear { model.refreshIfStale() }
        } detail: {
            ScrollView {
                Group {
                    switch model.section ?? .lastSleep {
                    case .lastSleep: LastSleepView()
                    case .history: HistoryView()
                    case .suggestions: SuggestionsView()
                    case .details: DetailsView()
                    case .setup: SetupView()
                    case .report: ReportView()
                    }
                }
                .padding(24)
                .frame(maxWidth: 1000, alignment: .leading)
            }
            .toolbar {
                ToolbarItem {
                    Button { model.refresh() } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .disabled(model.refreshing)
                }
            }
        }
    }
}

struct LastSleepView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let s = model.summary
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Last sleep").font(.largeTitle.bold())
                    if !subtitle.isEmpty {
                        Text(subtitle).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                StatusPill(level: s.level, text: s.headline)
            }

            if let h = model.gpuHang { GpuHangBanner(hang: h) }

            if s.level != .none {
                HStack(spacing: 12) {
                    MetricTile(label: "SLP_S0", value: slpS0Text, large: true)
                    MetricTile(label: "Package PC10", value: s.pc10.map { "\($0) %" } ?? "–", large: true)
                    MetricTile(label: "Core CC7", value: s.cc7.map { "\($0) %" } ?? "–", large: true)
                    MetricTile(label: darkWakesLabel, value: darkWakesText, large: true)
                }

                if let r = model.lastRecord, !r.onAC, r.batteryStart != nil, r.batteryEnd != nil {
                    BatteryPanel(record: r)
                }

                HStack(alignment: .top, spacing: 16) {
                    SubstatesPanel(summary: s)
                        .frame(minWidth: 320, maxWidth: .infinity)
                    SuggestionsPanel(limit: 3)
                        .frame(minWidth: 260, maxWidth: .infinity)
                }
            } else {
                StatusCard(summary: s, sinceBoot: model.sinceBoot, large: true)
                SuggestionsPanel(limit: 3)
            }

            if s.level != .none {
                CStatesPanel(props: model.props)
            }

            RecentSleepsPanel(records: Array(model.history.suffix(5).reversed()))

            if let t = model.lastRefresh {
                Text("Updated \(t.formatted(date: .omitted, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if let r = model.lastRecord {
            parts.append((r.onAC ? "On AC" : "On battery") + " · " + SleepSummary.duration(r.hours * 3600))
        } else if !model.summary.detail.isEmpty {
            parts.append(model.summary.detail)
        }
        if let w = model.summary.wake { parts.append("woke by " + w) }
        return parts.joined(separator: " · ")
    }

    /// The whole sleep's SLP_S0 when the app recorded it, else the kext's
    /// last Deep Idle stretch.
    private var slpS0Text: String {
        if let r = model.lastRecord, let p = r.slpS0Percent { return String(format: "%.1f %%", p) }
        return model.summary.slpS0Percent.map { String(format: "%.1f %%", $0) } ?? "–"
    }

    private var darkWakesLabel: String {
        model.lastRecord?.darkWakes != nil ? "Dark wakes (last sleep)" : "Dark wakes (since boot)"
    }

    private var darkWakesText: String {
        if let n = model.lastRecord?.darkWakes { return "\(n)" }
        return model.sinceBoot.map { "\($0.darkWakes)" } ?? "–"
    }
}

struct StatusPill: View {
    let level: SleepSummary.Level
    let text: String

    var body: some View {
        let tint = Theme.color(for: level)
        HStack(spacing: 6) {
            Circle().fill(tint).frame(width: 8, height: 8)
            Text(text).font(.callout.weight(.semibold))
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Capsule().fill(tint.opacity(0.12)))
        .overlay(Capsule().strokeBorder(tint.opacity(0.4)))
    }
}

/// The battery before and after the last sleep, on battery only: a 0-100 %
/// gauge with what is left and what the sleep used, and the drain per hour.
struct BatteryPanel: View {
    let record: SleepRecord

    var body: some View {
        let a = record.batteryStart ?? 0, b = record.batteryEnd ?? 0
        let used = max(0, a - b)
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Battery").font(.headline)
                    Spacer()
                    Text(String(format: "%.1f %% \u{2192} %.1f %%", a, b))
                        .font(.title3.bold()).monospacedDigit()
                }
                GeometryReader { geo in
                    let w = geo.size.width
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 4).fill(Color(nsColor: .quaternaryLabelColor))
                        HStack(spacing: 0) {
                            Rectangle().fill(Theme.good).frame(width: w * min(1, b / 100))
                            Rectangle().fill(Theme.warn).frame(width: w * min(1, used / 100))
                            Spacer(minLength: 0)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
                .frame(height: 14)
                .accessibilityLabel(String(format: "Battery %.1f percent before, %.1f percent after", a, b))
                HStack(spacing: 16) {
                    Label(String(format: "left %.1f %%", b), systemImage: "square.fill").foregroundStyle(Theme.good)
                    Label(String(format: "used %.1f %%", used) + " in " + SleepSummary.duration(record.hours * 3600),
                          systemImage: "square.fill").foregroundStyle(Theme.warn)
                    Spacer()
                    if let d = record.drainPerHour {
                        Text(String(format: "%.2f %%/h", d)).font(.callout.weight(.semibold)).monospacedDigit()
                    } else {
                        Text("drain shown for sleeps of 1 h or more").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .font(.caption)
                Text("From the battery's own capacity reading, before the sleep and two minutes after the wake (not the rounded percentage macOS shows).")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(6)
        }
    }
}

struct SubstatesPanel: View {
    let summary: SleepSummary

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Text("Low-power substates").font(.headline)
                if let shares = summary.substateShares {
                    SubstateBar(s0i2: shares.s0i2, s0i3: shares.s0i3)
                } else {
                    Text("No LPM substate figures (this PCH has none, or no sleep yet).")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                    GridRow {
                        InfoRow(label: "Display at sleep", value: summary.display)
                        InfoRow(label: "GPU", value: summary.gpu)
                    }
                    GridRow {
                        InfoRow(label: "Wi-Fi", value: summary.wifi ?? "not managed")
                        InfoRow(label: "Audio (HDA)", value: summary.audio ?? "not managed")
                    }
                    GridRow {
                        InfoRow(label: "ISH", value: summary.ish ?? "not managed")
                        InfoRow(label: "HPET fix", value: summary.hpet)
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text("PCH blocks still on at the halt").font(.caption).foregroundStyle(.secondary)
                    Text(summary.stillOn.isEmpty ? "none" : summary.stillOn.joined(separator: ", "))
                        .font(.system(.callout, design: .monospaced))
                    if !summary.stillOn.isEmpty && summary.level == .deep {
                        Text("SLP_S0 was reached, so they didn't block it.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct SuggestionsPanel: View {
    @EnvironmentObject private var model: AppModel
    let limit: Int

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Text("What to try next").font(.headline)
                if let e = model.suggestError {
                    Label(e, systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(Theme.warn)
                        .textSelection(.enabled)
                } else if model.suggestions.isEmpty {
                    Label("Nothing to suggest: CPU, package and SLP_S0 look fine.", systemImage: "checkmark.circle")
                        .font(.callout).foregroundStyle(Theme.good)
                } else {
                    ForEach(model.suggestions.prefix(limit)) { SuggestionCard(suggestion: $0, compact: true) }
                    if model.suggestions.count > limit {
                        Button("All \(model.suggestions.count) suggestions") { model.section = .suggestions }
                            .buttonStyle(.link)
                    }
                }
                if !model.alreadySet.isEmpty {
                    Text("Already set: " + model.alreadySet.joined(separator: ", "))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct RecentSleepsPanel: View {
    @EnvironmentObject private var model: AppModel
    let records: [SleepRecord]

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Recent sleeps").font(.headline)
                    Spacer()
                    if !model.history.isEmpty {
                        Button("History") { model.section = .history }.buttonStyle(.link)
                    }
                }
                if records.isEmpty {
                    Text("Fills as the machine sleeps with the app running: each sleep is recorded two minutes after the wake.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    SleepTable(records: records)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A plain grid table (works the same in a ScrollView and in dark mode).
struct SleepTable: View {
    let records: [SleepRecord]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
            GridRow {
                ForEach(["Started", "Length", "Power", "Deepest", "SLP_S0", "Dark wakes", "Drain"], id: \.self) {
                    Text($0).font(.caption).foregroundStyle(.secondary)
                }
            }
            Divider().gridCellUnsizedAxes(.horizontal)
            ForEach(records) { r in
                GridRow {
                    Text(r.start.formatted(date: .abbreviated, time: .shortened))
                    Text(SleepSummary.duration(r.hours * 3600))
                    Text(r.onAC ? "AC" : "Battery")
                    Text(r.deepest)
                    Text(r.slpS0Percent.map { String(format: "%.1f %%", $0) } ?? "–")
                    Text(r.darkWakes.map { "\($0)" } ?? "–")
                    Text(r.drainPerHour.map { String(format: "%.2f %%/h", $0) } ?? (r.onAC ? "on AC" : "–"))
                }
                .font(.callout.monospacedDigit())
            }
        }
    }
}

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmClear = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("History").font(.largeTitle.bold())
            Text("Sleeps taken while the app was running. SLP_S0 covers the whole sleep, dark wakes included. Drain is shown for sleeps of an hour or more on battery.")
                .foregroundStyle(.secondary)

            if model.history.isEmpty {
                GroupBox {
                    Text("No sleeps recorded yet. Each sleep is recorded two minutes after the wake.")
                        .foregroundStyle(.secondary).padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("SLP_S0 per sleep").font(.headline)
                        Chart(model.history.suffix(30)) { r in
                            BarMark(x: .value("Sleep", r.start), y: .value("SLP_S0 %", r.slpS0Percent ?? 0))
                                .foregroundStyle(r.onAC ? Theme.onAC : Theme.onBattery)
                        }
                        .chartYScale(domain: 0...100)
                        .frame(height: 180)
                        HStack(spacing: 16) {
                            Label("on battery", systemImage: "square.fill").foregroundStyle(Theme.onBattery)
                            Label("on AC", systemImage: "square.fill").foregroundStyle(Theme.onAC)
                        }
                        .font(.caption)
                    }
                    .padding(6)
                }

                let drains = model.history.filter { $0.drainPerHour != nil }
                if !drains.isEmpty {
                    GroupBox {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Battery drain (%/h)").font(.headline)
                            Chart(drains.suffix(30)) { r in
                                LineMark(x: .value("Sleep", r.start), y: .value("%/h", r.drainPerHour ?? 0))
                                PointMark(x: .value("Sleep", r.start), y: .value("%/h", r.drainPerHour ?? 0))
                            }
                            .frame(height: 160)
                        }
                        .padding(6)
                    }
                }

                GroupBox {
                    SleepTable(records: Array(model.history.reversed()))
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Button("Clear history…") { confirmClear = true }
                    .confirmationDialog("Clear all recorded sleeps?", isPresented: $confirmClear) {
                        Button("Clear", role: .destructive) { model.clearHistory() }
                    }
            }
        }
    }
}

struct SuggestionsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("What to try next").font(.largeTitle.bold())
            Text("Hints from what worked on other machines, not a verdict. Change one thing at a time, then sleep and check again.")
                .foregroundStyle(.secondary)
            if let e = model.suggestError {
                Label(e, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Theme.warn).textSelection(.enabled)
            } else if model.suggestions.isEmpty {
                Label("Nothing to suggest: CPU, package and SLP_S0 look fine.", systemImage: "checkmark.circle")
                    .foregroundStyle(Theme.good)
            } else {
                ForEach(model.suggestions) { SuggestionCard(suggestion: $0) }
            }
            if !model.alreadySet.isEmpty {
                GroupBox("Already set this boot (not suggested again)") {
                    Text(model.alreadySet.joined(separator: "  "))
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                }
            }
        }
    }
}

struct SetupView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(AppModel.checkLatestKey) private var checkLatest = false
    @State private var openAtLogin = LoginItem.isOn
    @State private var loginStatus = LoginItem.statusText
    @State private var loginError: String?

    var body: some View {
        let s = model.setup
        VStack(alignment: .leading, spacing: 16) {
            Text("Setup check").font(.largeTitle.bold())

            GroupBox("Versions") {
                VStack(spacing: 6) {
                    InfoRow(label: "Kext loaded", value: s.kextVersion ?? "not loaded")
                    InfoRow(label: "App", value: s.appVersion)
                    InfoRow(label: "Scripts", value: s.scriptsPath ?? "not found")
                    Toggle("Check GitHub for a newer release (one request to api.github.com at each refresh)",
                           isOn: $checkLatest)
                        .font(.callout)
                        .onChange(of: checkLatest) { _ in model.refresh() }
                }
                .padding(6)
            }

            GroupBox("App") {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Open at login (the GPU restart watch and History only work while the app runs)",
                           isOn: $openAtLogin)
                        .font(.callout)
                        .onChange(of: openAtLogin) { on in
                            if on != LoginItem.isOn { loginError = LoginItem.set(on) }
                            loginStatus = LoginItem.statusText
                        }
                    HStack {
                        InfoRow(label: "Login item", value: loginStatus)
                        Button("Login Items…") { LoginItem.openSettings() }
                            .controlSize(.small)
                    }
                    if let e = loginError {
                        Text(e).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(6)
                .onAppear {
                    // Follow a change made in System Settings; onChange then
                    // finds nothing to do.
                    openAtLogin = LoginItem.isOn
                    loginStatus = LoginItem.statusText
                }
            }

            GroupBox("Platform") {
                VStack(spacing: 6) {
                    InfoRow(label: "Deep Idle", value: s.deepIdleSupported
                            ? "supported (sleep type \(s.sleepType.map { String($0) } ?? "?"))" : "not supported")
                    InfoRow(label: "CPU model", value: s.cpuModel.map { String(format: "0x%X", $0) })
                    InfoRow(label: "SLP_S0 blocker map", value: s.blockerMap)
                    InfoRow(label: "LPS0 _DSM", value: s.dsmEnabled.map { $0 ? "enabled" : "off" })
                    InfoRow(label: "LPIT", value: s.lpitStatus)
                    InfoRow(label: "HPET comparator fix", value: s.hpet)
                    InfoRow(label: "Power button", value: s.powerButton)
                    InfoRow(label: "Wi-Fi driver", value: s.wifiDriver)
                }
                .padding(6)
            }

            GroupBox("Boot-args") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("This boot").font(.caption).foregroundStyle(.secondary)
                    Text(s.bootArgs.isEmpty ? "–" : s.bootArgs)
                        .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                    Text("NVRAM (the next boot, unless OpenCore replaces them)").font(.caption).foregroundStyle(.secondary)
                    Text(s.nvramBootArgs.isEmpty ? "–" : s.nvramBootArgs)
                        .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                    if bootArgsDiffer(s) {
                        Label("They differ: a change isn't active until you reboot, or OpenCore will replace it.",
                              systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Theme.warn).font(.callout)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)
            }
        }
    }

    private func bootArgsDiffer(_ s: AppModel.Setup) -> Bool {
        guard !s.bootArgs.isEmpty, !s.nvramBootArgs.isEmpty else { return false }
        let a = Set(s.bootArgs.split(separator: " ").map { String($0) })
        let b = Set(s.nvramBootArgs.split(separator: " ").map { String($0) })
        return a != b
    }
}

struct ReportView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Report for GitHub").font(.largeTitle.bold())
            Text("Runs s0ix-status.sh and removes UUIDs, kernel addresses, your user and computer name and serial numbers. Read it before you post it. Run the script with sudo in Terminal for the kernel log lines too.")
                .foregroundStyle(.secondary)
            HStack {
                Button(model.makingReport ? "Collecting…" : "Make report") { model.makeReport() }
                    .disabled(model.makingReport)
                Button("Copy for GitHub") { model.copyReport() }
                    .disabled(model.report.isEmpty)
                if model.makingReport { ProgressView().controlSize(.small) }
            }
            TextEditor(text: $model.report)
                .font(.system(.caption, design: .monospaced))
                .frame(minHeight: 380)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.3)))
        }
    }
}
