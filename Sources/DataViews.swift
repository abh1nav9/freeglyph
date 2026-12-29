import SwiftUI

struct DataCard<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.08)) }
    }
}

/// A row of choices where one is selected.
struct Segments<Value: Hashable>: View {
    let values: [Value], selected: Value, name: (Value) -> String, symbol: (Value) -> String?, color: (Value) -> Color, choose: (Value) -> Void
    var body: some View {
        HStack(spacing: 2) {
            ForEach(values, id: \.self) { value in
                let on = value == selected
                Button { choose(value) } label: {
                    HStack(spacing: 5) {
                        if let symbol = symbol(value) { Image(systemName: symbol).foregroundStyle(color(value)) }
                        Text(name(value)).foregroundStyle(on ? .white : Theme.dim)
                    }
                    .font(.system(size: 12, weight: .medium)).lineLimit(1).padding(.horizontal, 12).frame(height: 24)
                    .background(color(value).opacity(on ? 0.28 : 0), in: Capsule()).contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2).background(.white.opacity(0.06), in: Capsule())
    }
}

/// Recent history, newest on the right. Several lines share one scale.
struct Sparkline: View {
    let lines: [(values: [Double], color: Color)]
    var ceiling: Double?
    var body: some View {
        Canvas { context, size in
            let top = max(ceiling ?? 0, lines.flatMap(\.values).max() ?? 0, 0.0001)
            for (values, color) in lines where values.count > 1 {
                var path = Path()
                for (i, value) in values.enumerated() {
                    let point = CGPoint(x: size.width * (1 - Double(values.count - 1 - i) / 29), y: 2 + (size.height - 4) * (1 - value / top))
                    if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: System

struct ResourcesView: View {
    @ObservedObject var resources: Resources
    private func color(_ pane: Resources.Pane) -> Color {
        switch pane {
        case .cpu: Theme.blue
        case .memory: Theme.violet
        case .energy: Theme.green
        case .disk: Theme.orange
        case .network: Theme.aqua
        }
    }
    var body: some View {
        VStack(spacing: 8) {
            Segments(values: Resources.Pane.allCases, selected: resources.pane, name: \.rawValue, symbol: \.symbol, color: color) { resources.pane = $0 }
            HStack(spacing: 10) {
                DataCard { if resources.ready { summary } else { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity) } }
                DataCard { top }
            }
        }
        .task(id: resources.pane) { await resources.run() }
    }

    @ViewBuilder private var summary: some View {
        let now = resources.now, tint = color(resources.pane)
        switch resources.pane {
        case .cpu:
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    hero(percent(now.user + now.system), "all cores")
                    Sparkline(lines: [(now.cpuHistory, tint)], ceiling: 0.25).frame(height: 42)
                }
                Spacer(minLength: 0)
                HStack { fact("User", percent(now.user)); Spacer(); fact("System", percent(now.system)); Spacer(); fact("Idle", percent(now.idle)) }
            }
        case .memory:
            let used = now.apps + now.wired + now.compressed, names = ["Normal", "Normal", "High", "High", "Critical"]
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    hero(byteText(used), "of " + byteText(Resources.total))
                    Spacer()
                    Label("Pressure \(names[min(4, max(0, now.pressure))].lowercased())", systemImage: now.pressure > 1 ? "exclamationmark.triangle.fill" : "checkmark.circle").font(.system(size: 11)).foregroundStyle(now.pressure > 1 ? .orange : Theme.dim)
                }
                blocks([(now.apps, Theme.blue), (now.wired, Theme.orange), (now.compressed, Theme.aqua)])
                HStack { fact("Apps", byteText(now.apps), Theme.blue); Spacer(); fact("Wired", byteText(now.wired), Theme.orange); Spacer(); fact("Compressed", byteText(now.compressed), Theme.aqua) }
            }
        case .energy:
            VStack(alignment: .leading, spacing: 6) {
                if let watts = now.watts {
                    hero(String(format: "%.1f W", abs(watts)), watts > 0 ? "charging the battery" : "from the battery")
                    Sparkline(lines: [(now.wattHistory, tint)], ceiling: 5)
                } else { Text("This Mac has no battery").font(.system(size: 13)).foregroundStyle(Theme.dim); Spacer() }
                let hot = now.thermal == .serious || now.thermal == .critical
                Label(hot ? "Running hot" : now.thermal == .fair ? "Warm" : "Temperature normal", systemImage: hot ? "exclamationmark.triangle.fill" : "thermometer.medium").font(.system(size: 11)).foregroundStyle(hot ? .orange : Theme.dim)
            }
        case .disk: flow(("Read", now.read, now.readHistory), ("Written", now.written, now.writeHistory))
        case .network: flow(("Received", now.received, now.inHistory), ("Sent", now.sent, now.outHistory))
        }
    }

    private func flow(_ a: (String, Double, [Double]), _ b: (String, Double, [Double])) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                ForEach([(a.0, a.1, Theme.blue), (b.0, b.1, Theme.orange)], id: \.0) { name, value, color in
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) { Circle().fill(color).frame(width: 7, height: 7); Text(name).font(.system(size: 11)).foregroundStyle(Theme.dim) }
                        Text(byteText(value) + "/s").font(.system(size: 18, weight: .medium, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Sparkline(lines: [(a.2, Theme.blue), (b.2, Theme.orange)], ceiling: 1000)
        }
    }

    private var top: some View {
        let pane = resources.pane, rows = resources.now.rows[pane] ?? [], most = max(rows.first?.value ?? 1, 0.0001)
        return VStack(alignment: .leading, spacing: 6) {
            HStack { Text("Top apps").font(.system(size: 12, weight: .semibold)); Spacer(); Text(pane == .cpu ? "100% is one core" : pane == .memory ? "Now" : "Last 2 s").font(.system(size: 10)).foregroundStyle(Theme.dim) }
            if resources.ready && rows.isEmpty { Text("Nothing busy right now").font(.system(size: 12)).foregroundStyle(Theme.dim) }
            ForEach(rows) { row in
                HStack(spacing: 7) {
                    if let icon = row.icon { Image(nsImage: icon).resizable().frame(width: 18, height: 18) } else { Image(systemName: "gearshape.2").font(.system(size: 11)).frame(width: 18, height: 18) }
                    Text(row.name).font(.system(size: 12)).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(value(row.value, pane)).font(.system(size: 12, weight: .medium)).monospacedDigit().fixedSize()
                }
                .padding(.horizontal, 7).frame(height: 25)
                .background(alignment: .leading) { GeometryReader { area in RoundedRectangle(cornerRadius: 7).fill(color(pane).opacity(0.28)).frame(width: max(8, area.size.width * row.value / most)) } }
                .accessibilityElement(children: .combine)
            }
        }
    }
    private func value(_ value: Double, _ pane: Resources.Pane) -> String {
        switch pane {
        case .cpu: percent(value)
        case .memory: byteText(value)
        case .energy: value < 1 ? "\(Int(value * 1000)) mW" : String(format: "%.1f W", value)
        case .disk, .network: byteText(value) + "/s"
        }
    }
    private func percent(_ value: Double) -> String { value.formatted(.percent.precision(.fractionLength(1))) }
    private func hero(_ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.system(size: 24, weight: .medium, design: .rounded)).monospacedDigit()
            Text(unit).font(.system(size: 11)).foregroundStyle(Theme.dim)
        }
        .fixedSize()
    }
    private func fact(_ name: String, _ value: String, _ color: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) { if let color { RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 7, height: 7) }; Text(name).font(.system(size: 10)).foregroundStyle(Theme.dim) }
            Text(value).font(.system(size: 12, weight: .medium)).monospacedDigit()
        }
    }
    /// 60 blocks standing for all of the Mac's memory.
    private func blocks(_ parts: [(Double, Color)]) -> some View {
        Canvas { context, size in
            let columns = 20, rows = 3, gap = 2.0, side = CGSize(width: (size.width - gap * 19) / 20, height: (size.height - gap * 2) / 3)
            for index in 0..<columns * rows {
                let share = (Double(index) + 0.5) / 60 * Resources.total
                var sum = 0.0, color = Color.white.opacity(0.1)
                for part in parts { sum += part.0; if share < sum { color = part.1; break } }
                let origin = CGPoint(x: Double(index / rows) * (side.width + gap), y: Double(index % rows) * (side.height + gap))
                context.fill(Path(roundedRect: CGRect(origin: origin, size: side), cornerRadius: 2), with: .color(color))
            }
        }
        .frame(minHeight: 20).accessibilityHidden(true)
    }
}

// MARK: Agents

struct ServersView: View {
    @ObservedObject var servers: Servers
    var body: some View {
        VStack(spacing: 8) {
            PanelTitle(title: "Local servers", count: servers.list?.count ?? 0) {}
            if let list = servers.list {
                if list.isEmpty { EmptyState(symbol: "server.rack", title: "Nothing is running", detail: "Development servers and databases on this Mac show up here.") }
                else {
                    ScrollView(showsIndicators: false) {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) { ForEach(list) { ServerRow(server: $0, servers: servers) } }
                    }
                }
            } else { ProgressView().controlSize(.small).frame(maxHeight: .infinity) }
        }
        .task {
            while !Task.isCancelled {
                await servers.refresh()
                try? await Task.sleep(for: .seconds(servers.stopping.isEmpty ? 3 : 1))
            }
        }
    }
}

struct ServerRow: View {
    let server: Server
    @ObservedObject var servers: Servers
    @StateObject private var sure = Flag()
    var body: some View {
        let stopping = servers.stopping[server.id] != nil, stuck = servers.stuck(server)
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(verbatim: "\(server.port)").font(.system(size: 14, weight: .semibold, design: .rounded)).monospacedDigit()
                    Text(server.folder.isEmpty ? server.name : server.folder).font(.system(size: 12, weight: .medium)).truncationMode(.middle)
                }
                Text([server.folder.isEmpty ? nil : server.name, server.started.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)), server.shared ? "on your network" : nil].compactMap { $0 }.joined(separator: ", "))
                    .font(.system(size: 11)).foregroundStyle(Theme.dim).help(server.shared ? "Other devices on your network can reach this" : "Only this Mac can reach this")
            }
            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            if server.web, !sure.on, !stopping { CircleButton(label: "Open port \(server.port) in the browser", symbol: "arrow.up.forward", size: 26) { NSWorkspace.shared.open(server.url) } }
            if stopping, !stuck { Text("Stopping").font(.system(size: 11)).foregroundStyle(Theme.dim) }
            else if sure.on || stuck { Button(stuck ? "Force Stop" : "Stop") { servers.stop(server); sure.on = false }.buttonStyle(PillStyle(primary: true)).help("Ends \(server.name)") }
            else {
                CircleButton(label: "Stop \(server.name) on port \(server.port)", symbol: "stop.fill", size: 26) { // asks once more, because a stray click could end someone's work
                    sure.on = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { sure.on = false }
                }
            }
        }
        .padding(.horizontal, 11).frame(height: 46).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct AlertRow: View {
    let alert: AgentAlert, more: Int
    @ObservedObject var alerts: AgentAlerts
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: alert.waiting ? "exclamationmark.bubble.fill" : "checkmark.circle.fill").foregroundStyle(alert.waiting ? .orange : .green).accessibilityHidden(true)
            Text(alert.title).fontWeight(.semibold)
            Text([alert.project, alert.date.formatted(.relative(presentation: .named)), more > 0 ? "\(more) more" : ""].filter { !$0.isEmpty }.joined(separator: ", ")).foregroundStyle(Theme.dim)
            Spacer()
            if alert.app != nil { Button("Open") { alerts.open(alert) }.buttonStyle(PillStyle(primary: alert.waiting)) }
            CircleButton(label: "Dismiss", symbol: "xmark", size: 22) { alerts.dismiss(alert) }
        }
        .font(.system(size: 12)).lineLimit(1).padding(.leading, 11).padding(.trailing, 6).frame(height: 34)
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

struct AgentsView: View {
    @ObservedObject var agents: Agents
    @ObservedObject var alerts: AgentAlerts
    @ObservedObject var prefs = Prefs.shared
    let setUp: () -> Void
    var body: some View {
        VStack(spacing: 8) {
            if let alert = alerts.alerts.first(where: \.waiting) ?? alerts.alerts.first { AlertRow(alert: alert, more: alerts.alerts.count - 1, alerts: alerts) }
            usage
        }
        .onAppear(perform: alerts.refresh)
    }

    @ViewBuilder private var usage: some View {
        if !prefs.agents {
            EmptyState(symbol: "terminal", title: "Claude Code and Codex usage", detail: "Reads their logs on this Mac. Nothing is sent or changed.", button: ("Show Usage", { prefs.agents = true }))
        } else {
            Group { if let report = agents.report { content(report) } else { ProgressView().controlSize(.small) } }
                .task {
                    while !Task.isCancelled {
                        alerts.refresh()
                        await agents.refresh()
                        try? await Task.sleep(for: .seconds(5))
                    }
                }
        }
    }

    private func content(_ report: AgentReport) -> some View {
        let client = agents.client, days = report.days[client] ?? [], color = client == .codex ? Theme.blue : Theme.orange
        return VStack(spacing: 10) {
            HStack {
                CircleButton(label: "Agent alerts", symbol: "bell.fill", size: 24, action: setUp)
                Segments(values: AgentClient.allCases, selected: client, name: \.rawValue, symbol: { _ in nil }, color: { $0 == .codex ? Theme.blue : Theme.orange }) { agents.client = $0 }
                Spacer()
                if let session = report.latest[client] {
                    let active = Date().timeIntervalSince(session.updated) < 60
                    HStack(spacing: 6) {
                        Circle().fill(active ? .green : .white.opacity(0.3)).frame(width: 7, height: 7)
                        Text(active ? "Working in \(session.project)" : "\(session.project), \(session.updated.formatted(.relative(presentation: .named)))").font(.system(size: 12)).foregroundStyle(Theme.dim).lineLimit(1)
                    }
                    .contentShape(Rectangle()).help("Context: \(short(session.context))\(session.window.map { " of " + short($0) } ?? "") tokens")
                }
            }
            HStack(spacing: 18) {
                Group {
                    if client == .codex, let limit = report.limit, limit.resets > Date() {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Limit").font(.system(size: 12, weight: .semibold))
                            Text("\(Int(100 - limit.percent))% left").font(.system(size: 24, weight: .medium, design: .rounded))
                            LevelBar(value: 1 - limit.percent / 100).tint(color)
                            Text("Resets \(limit.resets.formatted(.relative(presentation: .numeric)))").font(.system(size: 11)).foregroundStyle(Theme.dim)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Today").font(.system(size: 12, weight: .semibold))
                            Text(short(days.last?.usage.fresh ?? 0)).font(.system(size: 28, weight: .medium, design: .rounded))
                            Text("tokens, plus \(short(days.last?.usage.cached ?? 0)) from cache").font(.system(size: 11)).foregroundStyle(Theme.dim)
                        }
                    }
                }
                .frame(width: 150, alignment: .leading)
                Rectangle().fill(.white.opacity(0.15)).frame(width: 1)
                DayChart(days: days, color: color)
            }
        }
    }
}

private func short(_ count: Int) -> String { count.formatted(.number.notation(.compactName)) }

/// Tokens per day for two weeks. Pointing at a day shows its total.
struct DayChart: View {
    final class Pointer: ObservableObject { @Published var index: Int? }
    let days: [(day: Date, usage: Usage)], color: Color
    @StateObject private var pointer = Pointer()
    var body: some View {
        let most = Double(max(1, days.map(\.usage.fresh).max() ?? 1)), chosen = pointer.index ?? days.count - 1
        VStack(alignment: .leading, spacing: 4) {
            if days.indices.contains(chosen) {
                HStack(spacing: 6) {
                    Text(days[chosen].day, format: .dateTime.month(.abbreviated).day()).foregroundStyle(Theme.dim)
                    Text("\(short(days[chosen].usage.fresh)) tokens").fontWeight(.semibold)
                }
                .font(.system(size: 12)).monospacedDigit()
            }
            GeometryReader { area in
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(days.indices, id: \.self) { index in
                        let height = Double(days[index].usage.fresh) / most * area.size.height
                        UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4).fill(color.opacity(pointer.index == nil || pointer.index == index ? 1 : 0.45)).frame(height: max(2, height))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            .accessibilityElement().accessibilityLabel(Text(days[index].day, format: .dateTime.month(.wide).day())).accessibilityValue("\(days[index].usage.fresh) tokens")
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    if case .active(let point) = phase { pointer.index = min(days.count - 1, max(0, Int(point.x / area.size.width * Double(days.count)))) } else { pointer.index = nil }
                }
            }
            HStack {
                if let first = days.first { Text(first.day, format: .dateTime.month(.abbreviated).day()) }
                Spacer()
                Text("Today")
            }
            .font(.system(size: 10)).foregroundStyle(Theme.dim).accessibilityHidden(true)
        }
    }
}
