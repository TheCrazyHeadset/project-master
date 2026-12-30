import SwiftUI

/// The finish date and how the plan is doing, above the timeline.
struct PlanSummary: View {
    let store: Store

    var body: some View {
        let plan = store.plan, p = store.project
        VStack(alignment: .leading, spacing: 2) {
            if let finish = plan.finish {
                Text(p.jobs.allSatisfy(\.done) ? "Finished \(finish.short(from: plan.today))" : "Finishes \(finish.short(from: plan.today))")
                    .font(Style.font(13, .semibold)).foregroundStyle(Style.text)
                if let target = p.target {
                    if let n = plan.daysPast(target) {
                        line("\(days(n)) past the target", Style.high)
                    } else {
                        line(finish == target ? "Right on the target" : "\(days(finish.distance(to: target))) before the target", Style.muted)
                    }
                }
                if let planned = p.baseline?.items.map(\.last).max(), planned != finish {
                    line("\(days(abs(planned.distance(to: finish)))) \(finish > planned ? "later" : "earlier") than the saved plan", Style.muted)
                }
                let late = p.jobs.filter { !$0.done && plan.daysLate($0) != nil }.count
                if late > 0 { line("\(late) job\(late == 1 ? "" : "s") will miss \(late == 1 ? "its" : "their") due date", Style.high) }
            }
        }
        .lineLimit(1)
    }

    private func days(_ n: Int) -> String { "\(n) day\(n == 1 ? "" : "s")" }
    private func line(_ s: String, _ color: Color) -> some View {
        Text(s).font(Style.font(12)).foregroundStyle(color)
    }
}

/// Project dates, working days, days off and the saved plan.
struct PlanSettings: View {
    @Bindable var store: Store
    @State private var from = Day.today
    @State private var to = Day.today

    var body: some View {
        let p = store.project
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    DateRow(label: "Project starts", day: $store.project.start, usual: store.today)
                    DateRow(label: "Target finish", day: $store.project.target, usual: store.plan.finish ?? store.today)
                }
                VStack(alignment: .leading, spacing: 6) {
                    title("Working days")
                    WeekdayPicker(days: p.workdays) { store.toggleWorkday($0) }
                }
                VStack(alignment: .leading, spacing: 6) {
                    title("Days off")
                    ForEach(runs, id: \.first) { run in
                        HStack {
                            Text(run.first!.short(to: run.last!, from: store.today))
                                .font(Style.font(13)).foregroundStyle(Style.text)
                            Spacer()
                            Button("Remove") { store.removal = .daysOff(run) }
                                .buttonStyle(BareButton()).font(Style.font(12)).foregroundStyle(Style.muted)
                        }
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) { pickers; add }
                        VStack(alignment: .leading, spacing: 6) { pickers; add }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    title("Saved plan")
                    Text(p.baseline.map { "Saved \($0.saved.short(from: store.today)). Thin gray bars show where each job was then." }
                         ?? "Save the dates as they are now, to see later how far things have moved.")
                        .font(Style.font(12)).foregroundStyle(Style.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        if p.baseline == nil {
                            Button("Save plan") { store.savePlan() }.disabled(p.jobs.isEmpty)
                        } else {
                            Button("Replace") { store.removal = .baseline(replace: true) }
                            Button("Delete") { store.removal = .baseline(replace: false) }
                        }
                    }
                    .nativeButton()
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func title(_ s: String) -> some View {
        Text(s).font(Style.font(13, .semibold)).foregroundStyle(Style.text)
    }

    /// Days off next to each other, shown as one line.
    private var runs: [[Day]] {
        store.project.daysOff.sorted().reduce(into: []) { out, d in
            if let last = out.last?.last, last.advanced(by: 1) == d { out[out.count - 1].append(d) } else { out.append([d]) }
        }
    }

    private var pickers: some View {
        HStack(spacing: 6) {
            DayPicker(label: "First day off", day: Binding(get: { from }, set: { from = $0; to = max(to, $0) }))
            Text("to").font(Style.font(12)).foregroundStyle(Style.muted).fixedSize()
            DayPicker(label: "Last day off", day: $to, from: from)
        }
    }

    private var add: some View { Button("Add") { store.addDaysOff(from, to) }.nativeButton() }
}

struct DayPicker: View {
    let label: String
    @Binding var day: Day
    var from = Day.earliest, to = Day.latest
    var body: some View {
        DatePicker(label, selection: Binding(get: { day.date }, set: { day = min(max(Day($0), from), to) }),
                   in: from.date...to.date, displayedComponents: .date)
            .datePickerStyle(.compact).labelsHidden().fixedSize()
            .accessibilityLabel(label)
    }
}

struct WeekdayPicker: View {
    let days: Set<Int>
    let toggle: (Int) -> Void

    var body: some View {
        // In the order this Mac's calendar shows them.
        let first = Calendar.current.firstWeekday
        HStack(spacing: 4) { ForEach((0..<7).map { (first - 1 + $0) % 7 + 1 }, id: \.self) { day($0) } }
    }

    private func day(_ n: Int) -> some View {
        let on = days.contains(n), name = Calendar.current.weekdaySymbols[n - 1]
        return Button { toggle(n) } label: {
            Text(Calendar.current.shortWeekdaySymbols[n - 1].prefix(2))
                .font(Style.font(12, on ? .medium : .regular))
                .foregroundStyle(on ? Color.white : Style.muted)
                .frame(width: 30 + 2 * Style.extra, height: 24 + Style.extra)
                .background(on ? Style.accent : Style.track, in: RoundedRectangle(cornerRadius: Style.radius - 2, style: .continuous))
        }
        .buttonStyle(BareButton())
        .help(name).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A date that may not be set.
struct DateRow: View {
    let label: String
    @Binding var day: Day?
    /// Where the picker starts when the date is first set.
    let usual: Day

    var body: some View {
        HStack(spacing: 8) {
            Text(label).font(Style.font(13)).foregroundStyle(Style.text)
            Spacer(minLength: 8)
            if let d = day {
                DayPicker(label: label, day: Binding(get: { d }, set: { day = $0 }))
                Button("Clear") { day = nil }
                    .buttonStyle(BareButton()).font(Style.font(12)).foregroundStyle(Style.muted)
                    .accessibilityLabel("Clear \(label.lowercased())")
            } else {
                Button("Set date") { day = usual }.nativeButton()
            }
        }
        .frame(minHeight: 28 + Style.extra)
    }
}

/// The dates part of a job's details.
struct JobSchedule: View {
    let store: Store
    let job: Job

    var body: some View {
        let isGroup = !store.project.children(of: job.id).isEmpty
        VStack(alignment: .leading, spacing: 8) {
            Text("Schedule").font(Style.font(13, .semibold)).foregroundStyle(Style.text)
            VStack(alignment: .leading, spacing: 3) {
                Text(planned).font(Style.font(13)).foregroundStyle(Style.text)
                if let n = store.plan.daysLate(job) {
                    Text(job.done ? "Finished \(days(n)) late" : "\(days(n)) past its due date").foregroundStyle(Style.high)
                }
                if let s = slack { Text(s).foregroundStyle(Style.muted) }
            }
            .font(Style.font(12))
            VStack(spacing: 0) {
                if isGroup {
                    Text("Its dates come from its sub jobs.").font(Style.font(13)).foregroundStyle(Style.muted)
                        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                } else {
                    row { NumberRow(label: "Estimate", unit: job.days == 0 ? "days, a milestone" : job.days == 1 ? "working day" : "working days", value: number(\.days)) }
                }
                Rule()
                row { NumberRow(label: "Wait afterwards", unit: job.wait == 1 ? "day" : "days", value: number(\.wait)) }
                if !job.done && job.progress != .working {
                    if !needs.isEmpty && (isGroup || job.days > 0) {
                        Rule()
                        row { sameDay }
                    }
                    Rule()
                    row { DateRow(label: "Don\u{2019}t start before", day: date(\.startAfter), usual: store.plan.spans[job.id]?.start ?? store.today) }
                }
                if !isGroup && job.progress != .notStarted {
                    Rule()
                    row { DateRow(label: "Started", day: Binding(get: { job.startedAt }, set: { new in store.edit(job.id) { $0.startedAt = new.map { min($0, latestStart) } } }), usual: latestStart) }
                }
                if !isGroup, job.done, let at = job.doneAt {
                    Rule()
                    row {
                        HStack {
                            Text("Finished").font(Style.font(13)).foregroundStyle(Style.text)
                            Spacer()
                            DayPicker(label: "Finished", day: Binding(get: { Day(at) }, set: { d in store.edit(job.id) { $0.doneAt = d.date } }),
                                      from: min(job.startedAt ?? .earliest, store.today), to: store.today)
                        }
                    }
                }
                Rule()
                row { DateRow(label: "Due", day: date(\.due), usual: store.plan.spans[job.id]?.last ?? store.today) }
            }
            .box(Style.group)
            Text("Use the wait for things like paint drying. Weekends and days off count toward it.")
                .font(Style.font(13)).foregroundStyle(Style.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var needs: [Job] { store.project.prerequisites(of: job) + store.project.inheritedPrerequisites(of: job) }

    private var sameDay: some View {
        let waits = needs.allSatisfy { $0.wait > 0 }
        return Toggle(isOn: Binding(get: { job.sameDay }, set: { on in store.edit(job.id) { $0.sameDay = on } })) {
            Text("Same day as prerequisites").font(Style.font(13)).foregroundStyle(waits ? Style.muted : Style.text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch).controlSize(.small)
        .frame(minHeight: 28 + Style.extra)
        .disabled(waits)
        .help(waits ? "Its prerequisites have a wait afterwards, which has to pass first."
              : "Lets this job start on the day its prerequisites finish, not the working day after.")
    }

    private var latestStart: Day { min(job.doneAt.map { Day($0) } ?? store.today, store.today) }

    private func row(@ViewBuilder _ content: () -> some View) -> some View {
        content().padding(.horizontal, 10).padding(.vertical, 4)
    }

    private func days(_ n: Int) -> String { "\(n) day\(n == 1 ? "" : "s")" }

    private var planned: String {
        let dates = store.plan.label(job.id)
        return job.done ? "Done \(dates)" : job.progress == .working ? "Working, \(dates)" : "Planned \(dates)"
    }

    private var slack: String? {
        guard !job.done, let n = store.plan.slack[job.id] else { return nil }
        return n == 0 ? "Critical: if this slips, the whole project finishes later."
            : "Can slip \(n) working day\(n == 1 ? "" : "s") without moving the finish."
    }

    private func number(_ path: WritableKeyPath<Job, Int>) -> Binding<Int> {
        Binding(get: { job[keyPath: path] }, set: { new in store.edit(job.id) { $0[keyPath: path] = min(max(new, 0), Job.maxDays) } })
    }

    private func date(_ path: WritableKeyPath<Job, Day?>) -> Binding<Day?> {
        Binding(get: { job[keyPath: path] }, set: { new in store.edit(job.id) { $0[keyPath: path] = new } })
    }
}

struct NumberRow: View {
    let label: String
    let unit: String
    @Binding var value: Int
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(label).font(Style.font(13)).foregroundStyle(Style.text)
            Spacer(minLength: 8)
            TextField(label, value: $value, format: .number.grouping(.never))
                .textFieldStyle(.plain).labelsHidden()
                .font(Style.font(13).monospacedDigit()).foregroundStyle(Style.text)
                .multilineTextAlignment(.trailing)
                .focused($focused)
                .padding(.horizontal, 6)
                .frame(width: 44 + 4 * Style.extra, height: 24 + Style.extra)
                .box(Style.radius - 2, focused: focused)
            Stepper(label, value: $value, in: 0...Job.maxDays).labelsHidden()
            Text(unit).font(Style.font(12)).foregroundStyle(Style.muted).fixedSize()
        }
        .frame(minHeight: 28 + Style.extra)
    }
}
