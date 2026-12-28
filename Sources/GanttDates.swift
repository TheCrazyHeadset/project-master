import SwiftUI

struct Diamond: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.addLines([CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.midY), CGPoint(x: r.midX, y: r.maxY), CGPoint(x: r.minX, y: r.midY)])
            p.closeSubpath()
        }
    }
}

/// A flag on a pole, standing at the end of a due date.
struct DueFlag: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.addRect(CGRect(x: r.maxX - 1.5, y: r.minY, width: 1.5, height: r.height))
            p.addLines([CGPoint(x: r.maxX - 1, y: r.minY), CGPoint(x: r.minX, y: r.minY + r.height * 0.28), CGPoint(x: r.maxX - 1, y: r.minY + r.height * 0.56)])
            p.closeSubpath()
        }
    }
}

/// Days nobody works, today, week lines, the target, and where the saved plan had each job.
struct DateBackground: View {
    let chart: GanttChart
    let plan: Plan

    var body: some View {
        let days = chart.first..<chart.last, step = chart.step, h = chart.height, p = chart.store.project
        ZStack(alignment: .topLeading) {
            if step >= 2 {
                Path { path in
                    for n in days where !plan.calendar.works(Day(n)) { path.addRect(CGRect(x: chart.x(n), y: 0, width: step, height: h)) }
                }
                .fill(Color(nsColor: .tertiarySystemFill))
            }
            Path { path in
                for n in days where step >= 18 || (step >= 3 ? Day(n).weekday == 2 : Day(n).parts.day == 1) {
                    path.move(to: CGPoint(x: chart.x(n), y: 0))
                    path.addLine(to: CGPoint(x: chart.x(n), y: h))
                }
            }
            .stroke(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 1)
            Color.accentColor.opacity(0.2).frame(width: max(step, 2), height: h).offset(x: chart.x(plan.today.n))
            if let target = p.target {
                let x = chart.x(target.n + 1)
                Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: h)) }
                    .stroke(plan.daysPast(target) == nil ? Style.muted : Style.high, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
            if chart.store.prefs.showSaved, let saved = p.baseline {
                let items = Dictionary(saved.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                Path { path in
                    for (id, row) in chart.rowOf {
                        guard let i = items[id] else { continue }
                        let x = chart.x(i.start.n), w = max(CGFloat(i.end.n - i.start.n) * step, 3)
                        path.addRoundedRect(in: CGRect(x: x, y: CGFloat(row + 1) * GanttChart.rowHeight - 4, width: w, height: 3), cornerSize: CGSize(width: 1.5, height: 1.5))
                    }
                }
                .fill(Style.edge)
            }
        }
        .allowsHitTesting(false)
    }
}

/// One job on the timeline. Drag it to hold it until a later day, or drag its right edge to change the estimate.
struct DateBar<Group: View>: View {
    let chart: GanttChart
    let plan: Plan
    let row: GanttChart.Entry
    let line: Int
    let rect: CGRect
    let color: Color
    @ViewBuilder let group: (CGRect) -> Group
    @State private var drag: (edge: Bool, days: Int)?

    var body: some View {
        let store = chart.store, job = row.job, span = plan.spans[job.id]!
        let moved = CGFloat(drag?.days ?? 0) * chart.step
        let x = rect.minX + (drag?.edge == false ? moved : 0)
        let w = max(rect.width + (drag?.edge == true ? moved : 0), min(chart.step, rect.width) - 2, 2)
        let critical = store.prefs.showCritical && plan.isCritical(job.id)
        ZStack(alignment: .topLeading) {
            if let due = job.due {
                DueFlag().fill(plan.daysLate(job) == nil ? Style.muted : Style.high)
                    .frame(width: 8, height: 18)
                    .offset(x: chart.x(due.n + 1) - 8, y: rect.minY - 1)
                    .help("Due \(due.short(from: plan.today))")
            }
            Button { store.jump(to: job.id) } label: { shape(span.isMilestone, critical).frame(width: w, height: rect.height).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .contentShape(Rectangle().inset(by: canResize ? -3 : 0))
                .highPriorityGesture(gesture, including: canMove || canResize ? .all : .subviews)
                .onContinuousHover(coordinateSpace: .named(GanttBody.space)) {
                    if case .active(let p) = $0, canResize && atEdge(p.x) { NSCursor.resizeLeftRight.set() } else { NSCursor.arrow.set() }
                }
                .offset(x: x, y: rect.minY)
                .help(help(critical))
                .accessibilityLabel("\(job.displayTitle), \(row.status.label), \(plan.label(job.id))")
            if let drag {
                Text(preview(span, drag)).font(Style.font(11).monospacedDigit()).foregroundStyle(Style.text)
                    .fixedSize()
                    .padding(.horizontal, 6).frame(height: 18 + Style.extra)
                    .box(5)
                    .offset(x: x + w + 8, y: rect.minY - 1)
            }
        }
        .zIndex(drag == nil ? 0 : 1)
    }

    @ViewBuilder private func shape(_ milestone: Bool, _ critical: Bool) -> some View {
        let chosen = chart.store.selection == row.job.id
        if row.isGroup {
            group(rect)
        } else if milestone {
            Diamond().fill(color)
                .overlay { if critical { Diamond().stroke(Style.high, lineWidth: 1.5) } }
                .overlay { if chosen { Diamond().inset(-4).stroke(Color.accentColor, lineWidth: 2) } }
        } else {
            RoundedRectangle(cornerRadius: 4).fill(color)
                .overlay { if critical { RoundedRectangle(cornerRadius: 4).strokeBorder(Style.high, lineWidth: min(1.5, rect.width / 5)) } }
                .overlay { if chosen { RoundedRectangle(cornerRadius: 6).inset(by: -3).stroke(Color.accentColor, lineWidth: 2) } }
        }
    }

    private var canMove: Bool { chart.store.canMove(row.job) }
    private var canResize: Bool { chart.store.canResize(row.job) }

    /// The right end of the bar changes the estimate. The rest of it moves the job.
    private func atEdge(_ x: CGFloat) -> Bool { x > rect.maxX - min(8, rect.width / 3) }

    private var gesture: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(GanttBody.space))
            .onChanged {
                let edge = canResize && atEdge($0.startLocation.x)
                if edge || canMove { drag = (edge, Int(($0.translation.width / chart.step).rounded())) }
            }
            .onEnded { _ in
                let d = drag, s = plan.spans[row.job.id]!
                drag = nil
                guard let d, d.days != 0 else { return }
                if d.edge { chart.store.resize(row.job.id, end: s.end.advanced(by: d.days)) } else { chart.store.move(row.job.id, to: s.start.advanced(by: d.days)) }
            }
    }

    private func preview(_ s: Plan.Span, _ d: (edge: Bool, days: Int)) -> String {
        if d.edge {
            let n = max(plan.calendar.count(s.start, s.end.advanced(by: d.days)), 1)
            return "\(n) working day\(n == 1 ? "" : "s")"
        }
        return "Start " + plan.calendar.next(s.start.advanced(by: d.days)).short(from: plan.today)
    }

    private func help(_ critical: Bool) -> String {
        var out = ["\(row.job.displayTitle): \(plan.label(row.job.id))", row.status.label]
        if critical { out.append("Critical") } else if let n = plan.slack[row.job.id] { out.append("Can slip \(n) day\(n == 1 ? "" : "s")") }
        if let n = plan.daysLate(row.job) { out.append("\(n) day\(n == 1 ? "" : "s") late") }
        return out.joined(separator: ", ")
    }
}

extension Diamond {
    /// The same shape, larger by this much on every side when negative.
    func inset(_ by: CGFloat) -> some Shape { InsetDiamond(by: by) }
    private struct InsetDiamond: Shape {
        let by: CGFloat
        func path(in r: CGRect) -> Path { Diamond().path(in: r.insetBy(dx: by, dy: by)) }
    }
}

/// Months over days, which stay put while the bars scroll up and down.
struct DateHeader: View {
    let chart: GanttChart

    var body: some View {
        let step = chart.step, today = chart.plan!.today.n
        ZStack(alignment: .topLeading) {
            Style.panel
            ForEach(bands, id: \.start) { b in
                Text(b.label).font(Style.font(11, .medium)).foregroundStyle(Style.text).fixedSize()
                    .padding(.leading, 5)
                    .frame(height: 20 + Style.extra)
                    .overlay(alignment: .leading) { if b.start == chart.first || Day(b.start).parts.day == 1 { Rule(vertical: true) } }
                    .offset(x: chart.x(b.start))
            }
            if step >= 3 {
                ForEach((chart.first..<chart.last).filter { step >= 18 || Day($0).weekday == 2 }, id: \.self) { n in
                    let now = n == today && step >= 18
                    Text("\(Day(n).parts.day)")
                        .font(Style.font(11, now ? .semibold : .regular).monospacedDigit())
                        .foregroundStyle(now ? Color.white : Style.muted)
                        .fixedSize()
                        .frame(width: step >= 18 ? step : 7 * step, height: 18 + Style.extra)
                        .background { if now { Capsule().fill(Style.accent).frame(width: max(18, min(step, 26)), height: 16 + Style.extra) } }
                        .offset(x: chart.x(n), y: 20 + Style.extra)
                }
            }
        }
        .frame(width: chart.width, height: chart.headerHeight, alignment: .topLeading)
        .overlay(alignment: .bottom) { Rule() }
        .clipped()
    }

    /// Months, or years when a month is too narrow to name. A sliver at the start goes unnamed.
    private var bands: [(start: Int, label: String)] {
        let yearly = chart.step < 3
        let starts = (chart.first..<chart.last).filter { n in
            let p = Day(n).parts
            // Named again every week when zoomed in, so a month is always in sight.
            return n == chart.first || (p.day == 1 && (!yearly || p.month == 1)) || (chart.step >= 12 && [8, 15, 22].contains(p.day))
        }
        return starts.enumerated().compactMap { i, n in
            let room = CGFloat((i + 1 < starts.count ? starts[i + 1] : chart.last) - n) * chart.step
            let p = Day(n).parts
            if room < (yearly ? 34 : 60) + 5 * Style.extra { return room >= 32 + 3 * Style.extra && !yearly ? (n, Day(n).date.formatted(.dateTime.month(.abbreviated))) : nil }
            return (n, yearly ? "\(p.year)" : Day(n).date.formatted(.dateTime.month(.abbreviated).year()))
        }
    }
}
