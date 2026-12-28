import Foundation

/// A made-up project for the tests: 50 jobs in 8 sections. It is not part of the app.
enum Sample {
    static let plan: [(section: String, rows: [(key: String, title: String, needs: [String])])] = [
        ("Planning", [
            ("measure", "Measure the room", []),
            ("layout", "Draw the new layout", ["measure"]),
            ("budget", "Set the budget", []),
            ("permit", "Get the permit", ["layout"]),
            ("order", "Order cabinets and appliances", ["layout", "budget"]),
        ]),
        ("Demolition", [
            ("empty", "Empty the cupboards", []),
            ("utilities", "Shut off water, gas and power", ["permit", "empty"]),
            ("appliances", "Take out old appliances", ["utilities"]),
            ("counters", "Remove countertops", ["appliances"]),
            ("cabinets", "Remove old cabinets", ["counters"]),
            ("floorout", "Pull up old flooring", ["cabinets"]),
            ("walls", "Open up the walls", ["cabinets"]),
            ("haul", "Haul away debris", ["floorout", "walls"]),
        ]),
        ("Framing", [
            ("check", "Check joists and studs", ["haul"]),
            ("repair", "Repair damaged framing", ["check"]),
            ("window", "Frame the new window", ["repair"]),
            ("blocking", "Add blocking for cabinets", ["repair"]),
            ("frameok", "Framing inspection", ["window", "blocking"]),
        ]),
        ("Plumbing and electrical", [
            ("pipes", "Run new water lines", ["frameok"]),
            ("drain", "Move the sink drain", ["frameok"]),
            ("gas", "Extend the gas line", ["frameok"]),
            ("wiring", "Run new circuits", ["frameok"]),
            ("lightbox", "Set light and outlet boxes", ["wiring"]),
            ("vent", "Run the hood vent", ["frameok"]),
            ("roughok", "Rough-in inspection", ["pipes", "drain", "gas", "lightbox", "vent"]),
        ]),
        ("Walls and floor", [
            ("insulate", "Insulate outside walls", ["roughok"]),
            ("drywall", "Hang drywall", ["insulate"]),
            ("mud", "Tape, mud and sand", ["drywall"]),
            ("prime", "Prime and paint", ["mud"]),
            ("subfloor", "Level the subfloor", ["roughok"]),
            ("tile", "Lay floor tile", ["subfloor", "prime"]),
            ("grout", "Grout and seal the floor", ["tile"]),
        ]),
        ("Cabinets and counters", [
            ("inspect", "Check the delivered cabinets", ["order"]),
            ("uppers", "Hang upper cabinets", ["inspect", "prime"]),
            ("lowers", "Set lower cabinets", ["inspect", "grout"]),
            ("template", "Measure for countertops", ["lowers"]),
            ("cut", "Have countertops cut", ["template"]),
            ("tops", "Install countertops", ["cut"]),
            ("splash", "Tile the backsplash", ["tops", "uppers"]),
        ]),
        ("Fixtures", [
            ("sink", "Install sink and faucet", ["tops"]),
            ("range", "Hook up the range", ["tops"]),
            ("fridge", "Move in the fridge", ["grout"]),
            ("dish", "Hook up the dishwasher", ["sink"]),
            ("lights", "Install lights and outlets", ["splash"]),
            ("hood", "Mount the hood", ["uppers"]),
        ]),
        ("Finishing", [
            ("trim", "Fit trim and baseboards", ["lowers", "uppers"]),
            ("touchup", "Touch up paint", ["trim", "lights"]),
            ("final", "Final inspection", ["range", "dish", "lights", "hood"]),
            ("clean", "Clean everything", ["touchup", "final", "fridge"]),
            ("move", "Move back in", ["clean"]),
        ]),
    ]

    static func fill(_ project: inout Project) {
        let ids = Dictionary(uniqueKeysWithValues: plan.flatMap(\.rows).map { ($0.key, UUID()) })
        for group in plan {
            for row in group.rows {
                project.jobs.append(Job(id: ids[row.key]!, title: row.title, section: group.section,
                                        place: row.key == "cut" ? "Stone yard" : Job.homePlace, prereqs: row.needs.map { ids[$0]! }))
            }
        }
        project.tidySections()
    }
}
