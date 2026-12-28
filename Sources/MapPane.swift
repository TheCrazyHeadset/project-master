import SwiftUI

/// The drawer that slides in from the right: the dependency map by steps, or the timeline by dates.
struct MapPane: View {
    let store: Store
    @State private var mapScope = Scope.job
    @State private var timeScope = Scope.all
    @State private var editing = false
    /// Bumped to bring today into view.
    @State private var toToday = 0

    private var dated: Bool { store.drawer == .timeline }
    private var scope: Scope { dated ? timeScope : mapScope }

    enum Scope: String, CaseIterable { case job = "This job", all = "Whole project" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Segments(options: Scope.allCases, selection: scope, label: \.rawValue) { if dated { timeScope = $0 } else { mapScope = $0 } }
                Spacer(minLength: 0)
                Button { zoom(-1) } label: { Image(systemName: "minus").frame(height: 16) }
                    .disabled(dated ? store.prefs.dayWidth <= Prefs.dayWidths.lowerBound : store.prefs.stepWidth <= Prefs.steps.lowerBound).accessibilityLabel("Zoom out")
                Button { zoom(1) } label: { Image(systemName: "plus").frame(height: 16) }
                    .disabled(dated ? store.prefs.dayWidth >= Prefs.dayWidths.upperBound : store.prefs.stepWidth >= Prefs.steps.upperBound).accessibilityLabel("Zoom in")
            }
            .nativeButton()
            .padding(12)
            if dated {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 8) { PlanSummary(store: store); Spacer(minLength: 0); planButtons }
                    VStack(alignment: .leading, spacing: 8) { PlanSummary(store: store); planButtons }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding([.horizontal, .bottom], 12)
                if editing {
                    Rule()
                    PlanSettings(store: store).frame(maxHeight: 330)
                }
            }
            Rule()
            map
            Rule()
            key.padding(.horizontal, 12).padding(.vertical, 8)
        }
        .background(Style.back)
        .overlay(alignment: .leading) { Rule(vertical: true) }
    }

    private var planButtons: some View {
        HStack(spacing: 8) {
            Button("Today") { toToday += 1 }.help("Scroll to today")
            Button(editing ? "Close dates" : "Dates\u{2026}") { editing.toggle() }
                .help("Project dates, working days, days off and the saved plan")
        }
        .nativeButton().fixedSize()
    }

    private func zoom(_ by: Double) {
        if dated {
            store.prefs.dayWidth = min(max(store.prefs.dayWidth * pow(1.4, by), Prefs.dayWidths.lowerBound), Prefs.dayWidths.upperBound)
        } else {
            store.prefs.stepWidth = min(max(store.prefs.stepWidth + 12 * by, Prefs.steps.lowerBound), Prefs.steps.upperBound)
        }
    }

    private var key: some View {
        let items: [(Color, String)] = store.prefs.barColor == .status
            ? [Status.ready, .working, .blocked, .done].map { (Style.bar($0), $0.label) }
            : Priority.allCases.map { (Style.bar($0), $0.label) }
        // One row, or two when the map is narrow.
        return VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                row(items)
                VStack(alignment: .leading, spacing: 4) { row(items.prefix(2)); row(items.dropFirst(2)) }
            }
            if dated { marks }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var marks: some View {
        HStack(spacing: 14) {
            if store.prefs.showCritical {
                mark("Critical") { RoundedRectangle(cornerRadius: 3).strokeBorder(Style.high, lineWidth: 1.5).frame(width: 14, height: 9) }
            }
            mark("Milestone") { Diamond().fill(Style.muted).frame(width: 10, height: 10) }
            mark("Due") { DueFlag().fill(Style.muted).frame(width: 7, height: 10) }
            if store.prefs.showSaved && store.project.baseline != nil {
                mark("Saved") { Capsule().fill(Style.edge).frame(width: 14, height: 3) }
            }
        }
    }

    private func mark(_ s: String, @ViewBuilder _ shape: () -> some View) -> some View {
        HStack(spacing: 5) {
            shape()
            Text(s).font(.system(size: 11)).foregroundStyle(Style.muted).lineLimit(1).fixedSize()
        }
    }

    private func row(_ items: some Sequence<(Color, String)>) -> some View {
        HStack(spacing: 14) { ForEach(Array(items), id: \.1) { item($0.0, $0.1) } }
    }

    private func item(_ color: Color, _ s: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 14, height: 9)
            Text(s).font(.system(size: 11)).foregroundStyle(Style.muted).lineLimit(1).fixedSize()
        }
    }

    private var shown: Set<UUID> {
        let p = store.project
        if scope == .all { return Set(p.jobs.filter { store.prefs.mapCompleted || !$0.done }.map(\.id)) }
        guard let id = store.selection, let job = p.job(id) else { return [] }
        var out: Set<UUID> = [id]
        out.formUnion(job.prereqs)
        out.formUnion(p.inheritedPrerequisites(of: job).map(\.id))
        out.formUnion(p.children(of: id).map(\.id))
        out.formUnion(p.dependents(of: id).map(\.id))
        if let parent = job.parent { out.insert(parent) }
        return out
    }

    @ViewBuilder private var map: some View {
        let shown = shown
        if shown.isEmpty {
            Text(scope == .job ? "Select a job to see \(dated ? "its dates" : "what it depends on")." : "Every job is completed.")
                .font(.system(size: 13)).foregroundStyle(Style.muted)
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            GeometryReader { g in
                // The names widen with the drawer. One job's chart also shrinks to fit, as far as it stays readable.
                let names = min(max(g.size.width * 0.36, 120), 300)
                let chart = GanttChart(store: store, showing: shown, nameWidth: names,
                                       fit: scope == .job || dated ? g.size.width : nil,
                                       plan: dated ? store.plan : nil)
                GanttScroll(chart: chart, focus: store.selection, toToday: toToday)
                    .id("\(scope) \(dated)")
                    .overlay(alignment: .topLeading) {
                        // Covers the corner where the names and the step numbers meet.
                        Text("Job").font(.system(size: 11, weight: .medium)).foregroundStyle(Style.muted)
                            .padding(.leading, 12)
                            .frame(width: names, height: chart.headerHeight, alignment: .leading)
                            .background(Style.panel)
                            .overlay(alignment: .bottom) { Rule() }
                            .overlay(alignment: .trailing) { Rule(vertical: true) }
                    }
            }
            .background(Style.panel)
        }
    }
}
