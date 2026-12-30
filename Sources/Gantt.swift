import SwiftUI

/// The chart in the drawer: jobs down the side, steps or dates across the top, arrows from each job to those it frees up.
struct GanttChart {
    struct Entry { var job: Job; var depth: Int; var status: Status; var isGroup: Bool }

    enum Line: Identifiable {
        case section(String, Schedule.Span)
        case job(Entry, Schedule.Span)
        var id: String {
            switch self { case .section(let s, _): "s" + s; case .job(let r, _): r.job.id.uuidString }
        }
    }

    let store: Store
    /// Set when the chart runs by dates. Its units are then days, counted the way Day counts them.
    let plan: Plan?
    let spans: [UUID: Schedule.Span]
    /// The first and last step or day on show.
    let first: Int, last: Int
    let lines: [Line]
    let rowOf: [UUID: Int]

    static var rowHeight: CGFloat { 28 + Style.extra }
    var headerHeight: CGFloat { plan == nil ? 26 + Style.extra : 40 + 2 * Style.extra }
    let step: CGFloat
    let nameWidth: CGFloat
    /// Space left clear at each end of a bar, where the arrows run.
    var inset: CGFloat { min(8, step * 0.16) }
    var width: CGFloat { CGFloat(last - first) * step + 24 }
    var height: CGFloat { CGFloat(lines.count) * Self.rowHeight }

    init(store: Store, showing shown: Set<UUID>, nameWidth: CGFloat, fit width: CGFloat? = nil, plan: Plan? = nil) {
        let p = store.project
        let spans = plan?.spans.mapValues { Schedule.Span(start: $0.start.n, end: $0.end.n) } ?? Schedule(p).spans
        self.store = store
        self.plan = plan
        self.spans = spans
        self.nameWidth = nameWidth
        var lines: [Line] = [], rowOf: [UUID: Int] = [:]
        // In the order the work flows, with sub jobs under the job they belong to. The steps come from prerequisites alone,
        // so by dates too, a job keeps its row when it is completed or moved.
        let flow = plan == nil ? spans : Schedule(p).spans
        func outline(_ list: [Job], _ depth: Int) -> [Entry] {
            list.enumerated().sorted {
                let a = flow[$0.element.id]!, b = flow[$1.element.id]!
                return (a.start, a.end, $0.offset) < (b.start, b.end, $1.offset)
            }.flatMap { _, j -> [Entry] in
                let kids = p.children(of: j.id), on = shown.contains(j.id)
                return (on ? [Entry(job: j, depth: depth, status: p.status(j), isGroup: !kids.isEmpty)] : [])
                    + outline(kids, on ? depth + 1 : depth)
            }
        }
        let inside = p.sections.map { name in (name, outline(p.jobs.filter { $0.section == name && $0.parent == nil }, SectionPath.depth(name))) }
        for (name, rows) in inside {
            // A heading covers its subsections too.
            let all = inside.filter { SectionPath.isIn($0.0, name) }.flatMap(\.1).map { spans[$0.job.id]! }
            if all.isEmpty { continue }
            let own = rows.map { spans[$0.job.id]! }
            lines.append(.section(name, .init(start: all.map(\.start).min()!, end: all.map(\.end).max()!)))
            for (row, span) in zip(rows, own) {
                rowOf[row.job.id] = lines.count
                lines.append(.job(row, span))
            }
        }
        self.lines = lines
        self.rowOf = rowOf
        let all = shown.compactMap { spans[$0] }
        if let plan {
            // Today is always on the chart, and so is anything drawn beside the bars.
            let jobs = p.jobs.filter { shown.contains($0.id) }
            let saved = store.prefs.showSaved ? jobs.compactMap { p.baseline?.item($0.id) } : []
            let marks = [plan.today.n] + jobs.compactMap { $0.due?.n } + saved.flatMap { [$0.start.n, $0.end.n] } + (p.target.map { [$0.n] } ?? [])
            let from = (all.map(\.start) + marks).min()! - 2, to = (all.map(\.end) + marks).max()! + 7
            first = from
            // Decades of dates still have to fit in a view of a sensible size.
            step = min(store.prefs.dayWidth, 24_000 / CGFloat(to - from))
            last = max(to, from + Int((((width ?? 0) - nameWidth) / step).rounded(.up)))
            return
        }
        first = all.map(\.start).min() ?? 0
        last = all.map(\.end).max() ?? 1
        let steps = CGFloat(last - first)
        let room = width.map { ($0 - nameWidth - 24) / (steps * 56) } ?? 1
        step = max(store.prefs.stepWidth * min(1, max(0.5, room)), 22)
    }

    func x(_ s: Int) -> CGFloat { CGFloat(s - first) * step }
    func midY(_ row: Int) -> CGFloat { (CGFloat(row) + 0.5) * Self.rowHeight }

    /// Arrows between jobs that are both showing.
    var links: [(from: UUID, to: UUID)] {
        lines.flatMap { line -> [(UUID, UUID)] in
            guard case .job(let row, _) = line else { return [] }
            return row.job.prereqs.filter { rowOf[$0] != nil && !arrow(from: $0, to: row.job.id).isEmpty }.map { ($0, row.job.id) }
        }
    }

    /// Out of the end of one bar, down the gap between steps, and into the start of the next.
    /// The last stretch runs along the target's own row, which is empty until its bar begins.
    func arrow(from: UUID, to: UUID) -> [CGPoint] {
        let a = spans[from]!, b = spans[to]!
        if plan != nil { return drop(bar(rowOf[from]!, a), bar(rowOf[to]!, b)) }
        let y1 = midY(rowOf[from]!), y2 = midY(rowOf[to]!), turn = x(a.end)
        return [CGPoint(x: turn - inset, y: y1), CGPoint(x: turn, y: y1), CGPoint(x: turn, y: y2),
                CGPoint(x: x(b.start) + inset, y: y2)]
    }

    /// By dates there is no gap between bars, so arrows run along the first job's row and drop onto the next bar.
    /// Nothing if the second job happened entirely before the first.
    private func drop(_ a: CGRect, _ b: CGRect) -> [CGPoint] {
        let down = b.midY > a.midY, x = b.minX + min(6, b.width / 2), y = down ? b.minY : b.maxY
        if x > a.maxX { return [CGPoint(x: a.maxX, y: a.midY), CGPoint(x: x, y: a.midY), CGPoint(x: x, y: y)] }
        return x >= a.minX ? [CGPoint(x: x, y: down ? a.maxY : a.minY), CGPoint(x: x, y: y)] : []
    }

    func bar(_ row: Int, _ span: Schedule.Span) -> CGRect {
        let y = CGFloat(row) * Self.rowHeight + 6, h = Self.rowHeight - 12
        if plan != nil {
            if span.start == span.end { return CGRect(x: x(span.start) - 7, y: y + 1, width: 14, height: 14) }
            let w = CGFloat(span.end - span.start) * step
            return CGRect(x: x(span.start) + min(1, w / 4), y: y, width: max(w - 2, w / 2), height: h)
        }
        return CGRect(x: x(span.start) + inset, y: CGFloat(row) * Self.rowHeight + 6,
               width: CGFloat(span.end - span.start) * step - 2 * inset, height: Self.rowHeight - 12)
    }
}

/// The bars and arrows.
struct GanttBody: View {
    static let space = "chart"
    let chart: GanttChart

    var body: some View {
        let store = chart.store, all = chart.store.prefs.mapArrows ? chart.links : []
        let up = store.selection.map { store.project.allRequirements(of: $0).union([$0]) } ?? []
        let down = store.selection.map { store.project.allDependents(of: $0).union([$0]) } ?? []
        let isLit = { (l: (from: UUID, to: UUID)) in
            (up.contains(l.from) && up.contains(l.to)) || (down.contains(l.from) && down.contains(l.to))
        }
        ZStack(alignment: .topLeading) {
            RowBackgrounds(chart: chart)
            if let plan = chart.plan { DateBackground(chart: chart, plan: plan) } else { Path { p in
                for s in chart.first...chart.last {
                    p.move(to: CGPoint(x: chart.x(s), y: 0))
                    p.addLine(to: CGPoint(x: chart.x(s), y: chart.height))
                }
            }
            .stroke(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 1) }
            arrows(all.filter { !isLit($0) }, Color(nsColor: .tertiaryLabelColor), 1)
            arrows(all.filter(isLit), .accentColor, 1.5)
            ForEach(Array(chart.lines.enumerated()), id: \.element.id) { i, line in
                switch line {
                case .section(_, let span): bracket(chart.bar(i, span), Color(nsColor: .secondaryLabelColor))
                case .job(let row, let span):
                    if let plan = chart.plan {
                        DateBar(chart: chart, plan: plan, row: row, line: i, rect: chart.bar(i, span), color: color(row)) {
                            bracket(CGRect(origin: .zero, size: $0.size), color(row))
                        }
                    } else { bar(row, chart.bar(i, span)) }
                }
            }
        }
        .frame(width: chart.width, height: chart.height, alignment: .topLeading)
        .coordinateSpace(name: Self.space)
    }

    private func color(_ row: GanttChart.Entry) -> Color {
        chart.store.prefs.barColor == .status ? Style.bar(row.status)
            : Style.bar(row.job.priority).opacity(row.status == .done ? 0.4 : 1)
    }

    private func bar(_ row: GanttChart.Entry, _ r: CGRect) -> some View {
        Button { chart.store.jump(to: row.job.id) } label: {
            if row.isGroup {
                bracket(CGRect(origin: .zero, size: r.size), color(row)).contentShape(Rectangle())
            } else {
                RoundedRectangle(cornerRadius: 4).fill(color(row))
                    .overlay {
                        if chart.store.selection == row.job.id {
                            RoundedRectangle(cornerRadius: 6).inset(by: -3).stroke(Color.accentColor, lineWidth: 2)
                        }
                    }
            }
        }
        .buttonStyle(.plain)
        .frame(width: r.width, height: r.height)
        .offset(x: r.minX, y: r.minY)
        .help("\(row.job.displayTitle): \(row.status.label), \(row.job.priority.label) priority")
        .accessibilityLabel("\(row.job.displayTitle), \(row.status.label)")
    }

    /// The usual Gantt mark for a group: a thin bar with its ends turned down.
    private func bracket(_ r: CGRect, _ color: Color) -> some View {
        Path { p in
            let d = min(5, r.width / 2)
            p.move(to: CGPoint(x: 0, y: 3))
            p.addLine(to: CGPoint(x: r.width, y: 3))
            p.addLine(to: CGPoint(x: r.width, y: 13))
            p.addLine(to: CGPoint(x: r.width - d, y: 8))
            p.addLine(to: CGPoint(x: d, y: 8))
            p.addLine(to: CGPoint(x: 0, y: 13))
            p.closeSubpath()
        }
        .fill(color)
        .frame(width: r.width, height: r.height)
        .offset(x: r.minX, y: r.minY)
    }

    @ViewBuilder private func arrows(_ links: [(from: UUID, to: UUID)], _ color: Color, _ width: CGFloat) -> some View {
        let paths = links.map { chart.arrow(from: $0.from, to: $0.to) }
        Path { p in
            for pts in paths {
                p.move(to: pts[0])
                if pts.count == 4 {
                    let bend = min(4, abs(pts[2].y - pts[1].y) / 2, chart.inset)
                    p.addArc(tangent1End: pts[1], tangent2End: pts[2], radius: bend)
                    p.addArc(tangent1End: pts[2], tangent2End: pts[3], radius: bend)
                    p.addLine(to: CGPoint(x: pts[3].x - 3, y: pts[3].y))
                } else {
                    let end = pts.last!, up: CGFloat = end.y < pts[pts.count - 2].y ? 1 : -1
                    if pts.count == 3 { p.addArc(tangent1End: pts[1], tangent2End: end, radius: min(4, (pts[1].x - pts[0].x) / 2)) }
                    p.addLine(to: CGPoint(x: end.x, y: end.y + 3 * up))
                }
            }
        }
        .stroke(color, lineWidth: width)
        Path { p in
            for pts in paths {
                let t = pts.last!, up: CGFloat = t.y < pts[pts.count - 2].y ? 1 : -1
                p.move(to: t)
                p.addLine(to: pts.count == 4 ? CGPoint(x: t.x - 6, y: t.y - 3.5) : CGPoint(x: t.x - 3.5, y: t.y + 6 * up))
                p.addLine(to: pts.count == 4 ? CGPoint(x: t.x - 6, y: t.y + 3.5) : CGPoint(x: t.x + 3.5, y: t.y + 6 * up))
                p.closeSubpath()
            }
        }
        .fill(color)
    }
}

struct RowBackgrounds: View {
    let chart: GanttChart
    var body: some View {
        VStack(spacing: 0) {
            ForEach(chart.lines) { line in
                Group {
                    switch line {
                    case .section: Color(nsColor: .quaternarySystemFill)
                    case .job(let row, _): row.job.id == chart.store.selection ? Color.accentColor.opacity(0.16) : Color.clear
                    }
                }
                .frame(height: GanttChart.rowHeight)
            }
        }
    }
}

/// The names, which stay put while the bars scroll sideways.
struct GanttNames: View {
    let chart: GanttChart
    var body: some View {
        VStack(spacing: 0) {
            ForEach(chart.lines) { line in
                switch line {
                case .section(let name, _):
                    Text(SectionPath.name(name)).font(Style.font(12, .semibold)).lineLimit(1)
                        .padding(.leading, 12 + CGFloat(min(SectionPath.depth(name), 6)) * 12)
                        .padding(.trailing, 12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                case .job(let row, _): job(row)
                }
            }
            .frame(height: GanttChart.rowHeight)
        }
        .frame(width: chart.nameWidth)
        .background(RowBackgrounds(chart: chart))
        .background(Style.panel)
        .overlay(alignment: .trailing) { Color(nsColor: .separatorColor).frame(width: 1) }
    }

    private func job(_ row: GanttChart.Entry) -> some View {
        HStack(spacing: 6) {
            Color.clear.frame(width: CGFloat(min(row.depth, 6)) * 12, height: 1)
            CheckBox(status: row.status).scaleEffect(0.85)
            Text(row.job.displayTitle).font(Style.font(12)).lineLimit(1)
                .foregroundStyle(row.status == .done ? .secondary : .primary)
            Spacer(minLength: 0)
        }
        .padding(.leading, 4)
        .padding(.trailing, 8)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { chart.store.jump(to: row.job.id) }
        .help(row.job.displayTitle)
    }
}

/// Step numbers, which stay put while the bars scroll up and down.
struct GanttHeader: View {
    let chart: GanttChart
    var body: some View {
        HStack(spacing: 0) {
            ForEach(chart.first..<chart.last, id: \.self) { i in
                Text(chart.step >= 48 ? "Step \(i + 1)" : "\(i + 1)")
                    .font(Style.font(11).monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                    .frame(width: chart.step)
            }
            Spacer(minLength: 0)
        }
        .frame(width: chart.width, height: chart.headerHeight)
        .background(Style.panel)
        .overlay(alignment: .bottom) { Rule() }
    }
}

/// Scrolls both ways with the names and step numbers pinned, which takes AppKit's floating views.
struct GanttScroll: NSViewRepresentable {
    let chart: GanttChart
    let focus: UUID?
    var toToday = 0

    final class Document: NSView { override var isFlipped: Bool { true } }

    final class Coordinator {
        let body = NSHostingView(rootView: AnyView(EmptyView()))
        let names = NSHostingView(rootView: AnyView(EmptyView()))
        let header = NSHostingView(rootView: AnyView(EmptyView()))
        let document = Document()
        var shown: UUID?
        var opened = false, toToday = 0, first = 0, step: CGFloat = 0
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let c = context.coordinator, scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.drawsBackground = false
        scroll.clipsToBounds = true
        for v in [c.body, c.names, c.header] { v.sizingOptions = []; v.safeAreaRegions = [] }
        c.document.addSubview(c.body)
        scroll.documentView = c.document
        scroll.addFloatingSubview(c.header, for: .vertical)
        scroll.addFloatingSubview(c.names, for: .horizontal)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let c = context.coordinator, left = chart.nameWidth, top = chart.headerHeight
        let old = scroll.contentView.bounds.origin
        c.body.rootView = AnyView(GanttBody(chart: chart))
        c.names.rootView = AnyView(GanttNames(chart: chart))
        c.header.rootView = chart.plan == nil ? AnyView(GanttHeader(chart: chart)) : AnyView(DateHeader(chart: chart))
        c.document.setFrameSize(NSSize(width: left + chart.width, height: top + chart.height))
        c.body.frame = NSRect(x: left, y: top, width: chart.width, height: chart.height)
        c.names.frame = NSRect(x: 0, y: top, width: left, height: chart.height)
        c.header.frame = NSRect(x: left, y: 0, width: chart.width, height: top)

        if let plan = chart.plan {
            let half = max(0, scroll.contentView.bounds.width - left) / 2
            // Zooming, or a chart that now starts on another day, keeps the same dates in the middle.
            if c.step > 0 && (c.step != chart.step || c.first != chart.first) {
                let middle = CGFloat(c.first) + (old.x + half) / c.step
                show(scroll, (middle - CGFloat(chart.first)) * chart.step - half, old.y)
            }
            (c.first, c.step) = (chart.first, chart.step)
            if toToday != c.toToday || (!c.opened && focus == nil) {
                c.toToday = toToday
                let x = chart.x(plan.today.n)
                DispatchQueue.main.async {
                    show(scroll, x - max(0, scroll.contentView.bounds.width - left) / 4, scroll.contentView.bounds.minY)
                }
            }
            c.opened = true
        }
        guard focus != c.shown else { return }
        c.shown = focus
        guard let focus, let row = chart.rowOf[focus], let span = chart.spans[focus] else { return }
        // Wait for the first layout, then bring the job into view clear of the pinned names and numbers.
        let bar = chart.bar(row, span)
        DispatchQueue.main.async {
            c.document.scrollToVisible(NSRect(x: bar.minX - 30, y: bar.minY - 40,
                                              width: left + bar.width + 90, height: top + bar.height + 110))
        }
    }

    private func show(_ scroll: NSScrollView, _ x: CGFloat, _ y: CGFloat) {
        let clip = scroll.contentView, size = scroll.documentView?.frame.size ?? .zero
        clip.scroll(to: NSPoint(x: min(max(x, 0), max(0, size.width - clip.bounds.width)), y: min(max(y, 0), max(0, size.height - clip.bounds.height))))
        scroll.reflectScrolledClipView(clip)
    }
}
