import Foundation

/// The tools Claude gets: save a comp, read the saved ones, and look up names.
/// There is none for deleting; that is done in the app.
struct CompTools {
    struct Answer: Equatable {
        let text: String
        var isError = false
    }

    let store: CompStore
    let catalog: CompCatalog

    /// Nil for a tool that doesn't exist.
    func call(_ name: String, arguments: JSONValue) -> Answer? {
        switch name {
        case "save_comp": return save(arguments)
        case "list_comps": return list()
        case "get_comp": return get(arguments)
        case "list_names": return names(arguments)
        default: return nil
        }
    }

    // MARK: - Save

    /// A comp as Claude writes and reads it: names instead of IDs, and rows and
    /// columns from 1.
    struct Draft: Codable, Equatable {
        struct Unit: Codable, Equatable {
            var champion: String
            var row: Int?
            var column: Int?
            var stars: Int?
            var items: [String]?
        }

        struct Step: Codable, Equatable {
            var item: String
            var champion: String?
        }

        var id: String?
        var name: String
        var units: [Unit]
        var item_priority: [Step]?
        var component_priority: [String]?
        var augments: [String]?
        var augment_types: [String]?
        var notes: String?
        var source: String?
        var patch: String?
        var unsure: [String]?
    }

    private func save(_ arguments: JSONValue) -> Answer {
        let draft: Draft
        do {
            draft = try arguments.decoded(as: Draft.self)
        } catch {
            return Answer(text: "Nothing was saved. The arguments don't fit the schema: \(error)", isError: true)
        }
        var problems: [String] = []
        var existing: Comp?
        if let id = draft.id {
            existing = UUID(uuidString: id).flatMap(store.load)
            if existing == nil {
                problems.append("id: no saved comp has the ID \(id). Leave id out to save a new comp.")
            }
        }
        let comp = resolve(draft, replacing: existing, problems: &problems)
        guard problems.isEmpty else {
            return Answer(
                text: "Nothing was saved. Fix these and call save_comp again:\n"
                    + problems.map { "- \($0)" }.joined(separator: "\n"),
                isError: true
            )
        }
        do {
            try store.save(comp)
        } catch {
            return Answer(text: "Nothing was saved: \(error.localizedDescription)", isError: true)
        }
        return Answer(text: """
        \(existing == nil ? "Saved" : "Replaced") "\(comp.name)" in TFT Helper. ID: \(comp.id.uuidString)

        \(describe(comp))

        Compare this with the picture. If something is wrong, call save_comp again with this ID.
        """)
    }

    private func resolve(_ draft: Draft, replacing existing: Comp?, problems: inout [String]) -> Comp {
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { problems.append("name: give the comp a name.") }
        if draft.units.isEmpty { problems.append("units: list at least one champion.") }

        var units: [CompUnit] = []
        for (index, unit) in draft.units.enumerated() {
            let place = "units[\(index)] (\(unit.champion))"
            let champion = found(catalog.findChampion(unit.champion), unit.champion, at: place, kind: "champions", &problems)
            var position: HexPosition?
            if let row = unit.row, let column = unit.column {
                let hex = HexPosition(row: row - 1, col: column - 1)
                if !hex.isOnBoard {
                    problems.append("\(place): row must be 1 to 4 and column 1 to 7, not \(row) and \(column).")
                } else if let other = units.first(where: { $0.position == hex }) {
                    problems.append(
                        "\(place): row \(row), column \(column) is already taken by \(catalog.championName(other.championId))."
                    )
                } else {
                    position = hex
                }
            } else if unit.row != nil || unit.column != nil {
                problems.append("\(place): give both row and column, or neither.")
            }
            if let stars = unit.stars, !(1...CompUnit.maxStars).contains(stars) {
                problems.append("\(place): stars must be 1 to \(CompUnit.maxStars).")
            }
            let wanted = unit.items ?? []
            if wanted.count > CompUnit.maxItems {
                problems.append("\(place): a champion holds at most \(CompUnit.maxItems) items. Put alternatives in notes.")
            }
            let items = wanted.compactMap { found(catalog.findItem($0), $0, at: place, kind: "items", &problems) }
            // An unknown name still takes its hex, so one mistake gives one problem.
            units.append(CompUnit(championId: champion ?? unit.champion, position: position, stars: unit.stars, items: items))
        }

        var steps: [CompItemStep] = []
        for (index, step) in (draft.item_priority ?? []).enumerated() {
            let place = "item_priority[\(index)] (\(step.item))"
            let item = found(catalog.findItem(step.item), step.item, at: place, kind: "items", &problems)
            var champion: String?
            if let name = step.champion {
                champion = found(catalog.findChampion(name), name, at: place, kind: "champions", &problems)
                if let champion, !units.contains(where: { $0.championId == champion }) {
                    problems.append("\(place): \(name) is not in units.")
                }
            }
            if let item { steps.append(CompItemStep(itemId: item, championId: champion)) }
        }

        var components: [CompItemStep] = []
        for (index, name) in (draft.component_priority ?? []).enumerated() {
            let place = "component_priority[\(index)] (\(name))"
            guard let item = found(catalog.findItem(name), name, at: place, kind: "items", &problems) else { continue }
            if !catalog.components.contains(where: { $0.id == item }) {
                problems.append("\(place): not a component. Use \(catalog.components.map(\.name).joined(separator: ", ")).")
            } else if components.contains(where: { $0.itemId == item }) {
                problems.append("\(place): list each component once.")
            } else {
                components.append(CompItemStep(itemId: item))
            }
        }

        var types: [AugmentType] = []
        for (index, name) in (draft.augment_types ?? []).enumerated() {
            let place = "augment_types[\(index)] (\(name))"
            guard let type = AugmentType(name: name) else {
                problems.append("\(place): use \(AugmentType.allCases.map(\.rawValue).joined(separator: ", ")).")
                continue
            }
            if types.contains(type) {
                problems.append("\(place): list each type once.")
            } else {
                types.append(type)
            }
        }

        let now = Date()
        return Comp(
            id: existing?.id ?? UUID(),
            name: name,
            units: units,
            itemPriority: steps,
            componentPriority: components,
            augments: (draft.augments ?? []).compactMap { Self.trimmed($0).map { CompAugment(name: $0) } },
            augmentTypes: types,
            notes: Self.trimmed(draft.notes) ?? "",
            source: Self.trimmed(draft.source),
            patch: Self.trimmed(draft.patch),
            unsure: (draft.unsure ?? []).compactMap { Self.trimmed($0) },
            createdAt: existing?.createdAt ?? now,
            updatedAt: now
        )
    }

    /// The ID behind a name. A name that isn't clear is a problem to fix, never a guess.
    private func found(
        _ match: CompCatalog.Match, _ name: String, at place: String, kind: String, _ problems: inout [String]
    ) -> String? {
        switch match {
        case .found(let entry):
            return entry.id
        case .ambiguous(let entries):
            problems.append("\(place): \"\(name)\" could be \(Self.names(entries)). Use one of these names.")
        case .unknown(let entries):
            let hint = entries.isEmpty ? "" : " Closest: \(Self.names(entries))."
            problems.append("\(place): \"\(name)\" is not in \(kind).\(hint) list_names has every name.")
        }
        return nil
    }

    private static func names(_ entries: [CompCatalog.Entry]) -> String {
        entries.map { "\($0.name) / \($0.nameZh)" }.joined(separator: ", ")
    }

    private static func trimmed(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    // MARK: - Read

    private func list() -> Answer {
        let comps = store.list()
        guard !comps.isEmpty else { return Answer(text: "No comps are saved yet.") }
        return Answer(text: comps.map { comp in
            let champions = comp.units.map { englishName($0.championId) }.joined(separator: ", ")
            return "- \(comp.name) (ID: \(comp.id.uuidString)): \(champions)"
        }.joined(separator: "\n"))
    }

    private func get(_ arguments: JSONValue) -> Answer {
        let id = arguments["id"]?.string ?? ""
        guard let comp = UUID(uuidString: id).flatMap(store.load) else {
            return Answer(text: "No saved comp has the ID \(id). list_comps has every ID.", isError: true)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(draft(of: comp)) else {
            return Answer(text: "The comp could not be read.", isError: true)
        }
        return Answer(text: String(decoding: data, as: UTF8.self))
    }

    /// The comp in the shape `save_comp` takes, so it can be changed and saved again.
    func draft(of comp: Comp) -> Draft {
        Draft(
            id: comp.id.uuidString,
            name: comp.name,
            units: comp.units.map { unit in
                Draft.Unit(
                    champion: englishName(unit.championId),
                    row: unit.position.map { $0.row + 1 },
                    column: unit.position.map { $0.col + 1 },
                    stars: unit.stars,
                    items: unit.items.map(englishItem)
                )
            },
            item_priority: comp.itemPriority.map {
                Draft.Step(item: englishItem($0.itemId), champion: $0.championId.map(englishName))
            },
            component_priority: comp.componentPriority.isEmpty
                ? nil : comp.componentPriority.map { englishItem($0.itemId) },
            augments: comp.augments.isEmpty ? nil : comp.augments.map(\.name),
            augment_types: comp.augmentTypes.isEmpty ? nil : comp.augmentTypes.map(\.rawValue),
            notes: comp.notes.isEmpty ? nil : comp.notes,
            source: comp.source,
            patch: comp.patch,
            unsure: comp.unsure.isEmpty ? nil : comp.unsure
        )
    }

    private func names(_ arguments: JSONValue) -> Answer {
        switch arguments["kind"]?.string {
        case "champions":
            return Answer(text: catalog.champions.map { entry in
                let origin = catalog.summoningTrait(of: entry.id).map { "from \($0.name)" } ?? "\(entry.cost ?? 0) cost"
                return "\(entry.name) / \(entry.nameZh) (\(origin))"
            }.joined(separator: "\n"))
        case "items":
            return Answer(text: catalog.items.map { "\($0.name) / \($0.nameZh)" }.joined(separator: "\n"))
        default:
            return Answer(text: "kind must be \"champions\" or \"items\".", isError: true)
        }
    }

    private func englishName(_ id: String) -> String {
        catalog.champions.first { $0.id == id }?.name ?? id
    }

    private func englishItem(_ id: String) -> String {
        catalog.items.first { $0.id == id }?.name ?? id
    }

    /// The board as text, so a misplaced champion is easy to spot.
    private func describe(_ comp: Comp) -> String {
        var lines = ["Board, front row first, columns 1 to 7:"]
        for row in 0..<HexPosition.rows {
            let hexes = (0..<HexPosition.cols).map { col in
                comp.unit(at: HexPosition(row: row, col: col)).map { englishName($0.championId) } ?? "."
            }
            lines.append("row \(row + 1)\(row.isMultiple(of: 2) ? "" : " (shifted right)"): \(hexes.joined(separator: " | "))")
        }
        let unplaced = comp.units.filter { $0.position == nil }.map { englishName($0.championId) }
        if !unplaced.isEmpty { lines.append("No position: \(unplaced.joined(separator: ", "))") }
        for unit in comp.units where !unit.items.isEmpty {
            lines.append("\(englishName(unit.championId)): \(unit.items.map(englishItem).joined(separator: ", "))")
        }
        if !comp.componentPriority.isEmpty {
            lines.append("Components: \(comp.componentPriority.map { englishItem($0.itemId) }.joined(separator: " > "))")
        }
        if !comp.augments.isEmpty {
            lines.append("Augments: \(comp.augments.map(\.name).joined(separator: ", "))")
        }
        if !comp.augmentTypes.isEmpty {
            lines.append("Augment types: \(comp.augmentTypes.map(\.rawValue).joined(separator: " > "))")
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - What Claude is told

extension CompTools {
    static let instructions = """
    TFT Helper keeps the user's Teamfight Tactics comps as a reference on this Mac. When the user shares a \
    picture or a description of a comp and wants to keep it, read it and call save_comp. Save what the source \
    shows and don't fill gaps with your own picks: leave out what isn't there, and list anything you couldn't \
    read clearly in unsure, so the user can check it. Put each thing in its own field and only the rest in \
    notes. Comps saved with an older version can have augments or a component order in their notes: when the \
    user asks to move them, call get_comp, put them in augments, augment_types and component_priority, take \
    them out of notes, and call save_comp with everything else unchanged. The comps are for reference only. \
    Don't use these tools to advise on a match in progress.
    """

    /// As sent to the client, so it is written as JSON.
    static let definitions: [JSONValue] = {
        // Fixed text, and a test decodes it.
        try! JSONDecoder().decode([JSONValue].self, from: Data(definitionsJSON.utf8))
    }()

    private static let definitionsJSON = #"""
    [
      {
        "name": "save_comp",
        "title": "Save a comp",
        "description": "Saves a TFT comp in TFT Helper, or replaces a saved one when id is given. Champions and items can be named in English or Traditional Chinese. The board has 4 rows of 7 hexes. Row 1 is the front row, nearest the enemy, and row 4 the back row; column 1 is the leftmost. Rows 2 and 4 sit half a hex to the right of rows 1 and 3. Guides usually draw the front row at the top. If any name is unknown, nothing is saved and the answer says what to fix.",
        "inputSchema": {
          "type": "object",
          "properties": {
            "id": {"type": "string", "description": "ID of the saved comp to replace. Leave out for a new comp. Replacing drops whatever isn't sent again, so call get_comp first."},
            "name": {"type": "string", "description": "Short name, as the source gives it."},
            "units": {
              "type": "array",
              "minItems": 1,
              "description": "Every champion on the board, and every unit a trait puts there: Rock's Infernal Idol and Beach Pop's instruments, such as Maracas. List a unit once for each hex it takes.",
              "items": {
                "type": "object",
                "properties": {
                  "champion": {"type": "string"},
                  "row": {"type": "integer", "minimum": 1, "maximum": 4, "description": "1 is the front row. Leave out if the source shows no positions."},
                  "column": {"type": "integer", "minimum": 1, "maximum": 7, "description": "1 is the leftmost hex."},
                  "stars": {"type": "integer", "minimum": 1, "maximum": 3, "description": "Star level to aim for, if shown."},
                  "items": {"type": "array", "maxItems": 3, "items": {"type": "string"}, "description": "The champion's items, most important first."}
                },
                "required": ["champion"]
              }
            },
            "item_priority": {
              "type": "array",
              "description": "The source's own order of what to make first across the whole team, most important first. Finished items and components can be mixed, as the source has them.",
              "items": {
                "type": "object",
                "properties": {
                  "item": {"type": "string"},
                  "champion": {"type": "string", "description": "Who gets it. Must also be in units."}
                },
                "required": ["item"]
              }
            },
            "component_priority": {
              "type": "array",
              "uniqueItems": true,
              "items": {"type": "string"},
              "description": "Only components, such as Recurve Bow: which to take first, most important first, each once. If the source has no such order, leave this out unless the user wants one worked out from the recipes, and then say in notes that it was worked out."
            },
            "augments": {
              "type": "array",
              "items": {"type": "string"},
              "description": "Augments the source recommends, best first. Names only, written as the source shows them, without win rates. The names aren't checked. Guides often show only icons: name an icon only if you are sure of it, and mention the others in unsure."
            },
            "augment_types": {
              "type": "array",
              "maxItems": 3,
              "uniqueItems": true,
              "items": {"type": "string", "enum": ["econ", "items", "combat"]},
              "description": "Which types of augment to look for, most important first, if the source ranks them, such as combat > items > econ."
            },
            "notes": {"type": "string", "description": "Anything else the source says that has no field of its own, such as alternative items, early boards, or how the comp uses Collab, whose champions change every game. In the user's language."},
            "source": {"type": "string", "description": "Where the comp is from, such as a site or a player."},
            "patch": {"type": "string", "description": "Patch, if shown."},
            "unsure": {"type": "array", "items": {"type": "string"}, "description": "What you couldn't read clearly, one short line each, in the user's language."}
          },
          "required": ["name", "units"]
        },
        "annotations": {"readOnlyHint": false, "destructiveHint": true, "idempotentHint": false, "openWorldHint": false}
      },
      {
        "name": "list_comps",
        "title": "List saved comps",
        "description": "Lists the comps saved in TFT Helper with their IDs, newest first.",
        "inputSchema": {"type": "object", "properties": {}},
        "annotations": {"readOnlyHint": true, "openWorldHint": false}
      },
      {
        "name": "get_comp",
        "title": "Read a saved comp",
        "description": "Returns one saved comp in the shape save_comp takes, so it can be changed and saved again.",
        "inputSchema": {"type": "object", "properties": {"id": {"type": "string"}}, "required": ["id"]},
        "annotations": {"readOnlyHint": true, "openWorldHint": false}
      },
      {
        "name": "list_names",
        "title": "List champion or item names",
        "description": "Lists every champion (with the units that traits summon) or item of the current set in English and Traditional Chinese.",
        "inputSchema": {
          "type": "object",
          "properties": {"kind": {"type": "string", "enum": ["champions", "items"]}},
          "required": ["kind"]
        },
        "annotations": {"readOnlyHint": true, "openWorldHint": false}
      }
    ]
    """#
}
