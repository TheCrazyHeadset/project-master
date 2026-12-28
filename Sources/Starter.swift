import Foundation

/// A typical full strip-down and rebuild. Everything in it can be edited or deleted.
enum Starter {
    typealias Row = (key: String, title: String, needs: [String])

    static let plan: [(section: String, rows: [Row])] = [
        ("Planning", [
            ("manual", "Get the service manual", []),
            ("photos", "Photograph the whole bike from every side", []),
            ("space", "Set up stand, bench and labeled bags", []),
        ]),
        ("Teardown", [
            ("battery", "Disconnect and remove battery", ["photos"]),
            ("fluids", "Drain fuel, oil and coolant", ["manual", "space"]),
            ("body", "Remove seat, tank and bodywork", ["battery", "fluids"]),
            ("loom", "Label and remove wiring harness", ["body"]),
            ("carbsoff", "Remove carbs or throttle bodies", ["body"]),
            ("exhaustoff", "Remove exhaust", ["body"]),
            ("engineout", "Remove engine", ["loom", "carbsoff", "exhaustoff"]),
            ("wheelsoff", "Remove wheels and brakes", ["engineout"]),
            ("forksoff", "Remove forks, swingarm and shock", ["wheelsoff"]),
        ]),
        ("Frame", [
            ("frameinspect", "Check frame for cracks and straightness", ["forksoff"]),
            ("framerepair", "Repair frame", ["frameinspect"]),
            ("framepaint", "Blast and paint or powder coat frame", ["framerepair"]),
            ("headbearings", "Fit steering head bearings", ["framepaint"]),
        ]),
        ("Engine", [
            ("topend", "Strip top end", ["engineout"]),
            ("bottomend", "Split cases and strip bottom end", ["topend"]),
            ("measure", "Measure wear against manual limits", ["bottomend"]),
            ("engparts", "Order engine parts, gaskets and seals", ["measure"]),
            ("machine", "Machine shop: bore, valve seats, crank", ["engparts"]),
            ("bottombuild", "Rebuild bottom end", ["machine"]),
            ("topbuild", "Rebuild top end", ["bottombuild"]),
            ("valves", "Set cam timing and valve clearances", ["topbuild"]),
        ]),
        ("Fuel and exhaust", [
            ("tank", "Clean tank and treat rust", ["body"]),
            ("carbs", "Rebuild carbs or clean injectors", ["carbsoff"]),
            ("exhaust", "Clean or repair exhaust", ["exhaustoff"]),
        ]),
        ("Electrical", [
            ("loomfix", "Repair and test wiring harness", ["loom"]),
            ("charging", "Test stator, regulator and starter", ["engineout"]),
            ("newbattery", "Buy and charge new battery", []),
        ]),
        ("Suspension and brakes", [
            ("forks", "Rebuild forks with new seals and oil", ["forksoff"]),
            ("shock", "Service shock and swingarm bearings", ["forksoff"]),
            ("wheels", "Fit wheel bearings and tires", ["wheelsoff"]),
            ("calipers", "Rebuild calipers and master cylinders", ["wheelsoff"]),
        ]),
        ("Reassembly", [
            ("chassis", "Fit swingarm, shock and forks", ["headbearings", "forks", "shock"]),
            ("rolling", "Fit wheels", ["chassis", "wheels"]),
            ("enginein", "Install engine", ["rolling", "valves", "charging"]),
            ("loomin", "Install wiring harness", ["enginein", "loomfix"]),
            ("fuelin", "Fit carbs or throttle bodies", ["enginein", "carbs"]),
            ("exhaustin", "Fit exhaust", ["enginein", "exhaust"]),
            ("chain", "Fit chain and sprockets", ["enginein"]),
            ("brakesin", "Fit brakes and new lines, then bleed", ["rolling", "calipers"]),
            ("fill", "Fill oil and coolant", ["enginein"]),
            ("bodyin", "Fit tank, seat and bodywork", ["tank", "loomin", "fuelin"]),
        ]),
        ("First start and road test", [
            ("lights", "Test lights, switches and kill switch", ["loomin", "newbattery"]),
            ("start", "First start: check oil pressure and leaks", ["lights", "fill", "exhaustin", "bodyin"]),
            ("tune", "Set timing, idle and fueling", ["start"]),
            ("torque", "Check every fastener against torque specs", ["start", "chain", "brakesin"]),
            ("ride", "Short test ride", ["tune", "torque"]),
            ("breakin", "Change oil and recheck valves after break-in", ["ride"]),
        ]),
    ]

    static func fill(_ project: inout Project) {
        var ids: [String: UUID] = [:]
        for group in plan { for row in group.rows { ids[row.key] = UUID() } }
        for group in plan {
            for row in group.rows {
                project.jobs.append(Job(id: ids[row.key]!, title: row.title, section: group.section,
                                        place: row.key == "machine" ? "Machine shop" : Job.homePlace,
                                        prereqs: row.needs.map { ids[$0]! }))
            }
        }
        project.tidySections()
    }
}
