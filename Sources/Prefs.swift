import SwiftUI

enum Appearance: String, CaseIterable { case system, light, dark }
enum TextSize: String, CaseIterable { case small, medium, large }
enum BarColor: String, CaseIterable { case status, priority }

/// Everything in the Settings window, plus how the list was last sorted.
@Observable
final class Prefs {
    var appearance: Appearance { didSet { save("appearance", appearance.rawValue); apply() } }
    var textSize: TextSize { didSet { save("textSize", textSize.rawValue); TextScale.shared.extra = textSize.extra } }
    var homePlace: String { didSet { save("homePlace", homePlace) } }
    var newPriority: Priority { didSet { save("newPriority", newPriority.rawValue) } }
    var inherit: Bool { didSet { save("inherit", inherit) } }
    var completedLast: Bool { didSet { save("completedLast", completedLast) } }
    var barColor: BarColor { didSet { save("barColor", barColor.rawValue) } }
    var mapCompleted: Bool { didSet { save("mapCompleted", mapCompleted) } }
    var mapArrows: Bool { didSet { save("mapArrows", mapArrows) } }
    var stepWidth: Double { didSet { save("stepWidth", stepWidth) } }
    var dayWidth: Double { didSet { save("dayWidth", dayWidth) } }
    var showCritical: Bool { didSet { save("showCritical", showCritical) } }
    var showSaved: Bool { didSet { save("showSaved", showSaved) } }
    var listWidth: Double { didSet { save("listWidth", listWidth) } }
    var mapWidth: Double { didSet { save("mapWidth", mapWidth) } }
    var autoUpdate: Bool { didSet { save("autoUpdate", autoUpdate) } }
    var lastCheck: Date { didSet { save("lastCheck", lastCheck) } }
    /// The latest release GitHub had, and one not to mention again.
    var latestSeen: String { didSet { save("latestSeen", latestSeen) } }
    var skipped: String { didSet { save("skipped", skipped) } }
    /// The folder last picked for a project file.
    var lastFolder: String { didSet { save("lastFolder", lastFolder) } }
    var sort: SortOrder { didSet { save("sort", sort.rawValue) } }

    static let steps = 28.0...110.0, dayWidths = 3.0...48.0, usualList = 420.0, usualMap = 500.0

    @ObservationIgnored private let store: UserDefaults

    init(_ d: UserDefaults = .standard) {
        store = d
        func pick<T: RawRepresentable>(_ key: String, _ fallback: T) -> T where T.RawValue == String {
            d.string(forKey: key).flatMap(T.init(rawValue:)) ?? fallback
        }
        func flag(_ key: String, _ fallback: Bool) -> Bool { d.object(forKey: key) as? Bool ?? fallback }
        appearance = pick("appearance", .system)
        textSize = pick("textSize", .medium)
        homePlace = d.string(forKey: "homePlace") ?? Job.homePlace
        newPriority = Priority(rawValue: d.integer(forKey: "newPriority")) ?? .normal
        inherit = flag("inherit", true)
        completedLast = flag("completedLast", true)
        barColor = pick("barColor", .status)
        mapCompleted = flag("mapCompleted", true)
        mapArrows = flag("mapArrows", true)
        stepWidth = min(max(d.object(forKey: "stepWidth") as? Double ?? 56, 28), 110)
        dayWidth = min(max(d.object(forKey: "dayWidth") as? Double ?? 22, 3), 48)
        showCritical = flag("showCritical", true)
        showSaved = flag("showSaved", true)
        listWidth = d.object(forKey: "listWidth") as? Double ?? Self.usualList
        mapWidth = d.object(forKey: "mapWidth") as? Double ?? Self.usualMap
        autoUpdate = flag("autoUpdate", true)
        lastCheck = d.object(forKey: "lastCheck") as? Date ?? .distantPast
        latestSeen = d.string(forKey: "latestSeen") ?? ""
        skipped = d.string(forKey: "skipped") ?? ""
        lastFolder = d.string(forKey: "lastFolder") ?? ""
        sort = pick("sort", .list)
        TextScale.shared.extra = textSize.extra
    }

    private func save(_ key: String, _ value: Any) { store.set(value, forKey: key) }

    /// Sets the look of every window, Settings included.
    func apply() {
        NSApp?.appearance = switch appearance {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    func reset() {
        appearance = .system; textSize = .medium; autoUpdate = true
        newPriority = .normal; inherit = true; completedLast = true
        barColor = .status; mapCompleted = true; mapArrows = true; stepWidth = 56
        dayWidth = 22; showCritical = true; showSaved = true
        listWidth = Self.usualList; mapWidth = Self.usualMap
    }
}

extension TextSize {
    var label: String { rawValue.capitalized }
    /// Points added to all the text in the app.
    var extra: CGFloat { switch self { case .small: -1; case .medium: 0; case .large: 2 } }
}
