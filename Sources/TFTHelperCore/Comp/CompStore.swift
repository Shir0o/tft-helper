import Foundation

// MARK: - Comp models

public struct CompUnit: Codable, Identifiable, Hashable, Sendable {
    public var championId: String
    public var championName: String
    public var position: Int?
    public var items: [String]

    public var id: String {
        "\(championId)-\(position ?? 0)"
    }

    public init(
        championId: String,
        championName: String? = nil,
        position: Int? = nil,
        items: [String] = []
    ) {
        self.championId = championId
        self.championName = championName ?? championId
        self.position = position
        self.items = items
    }
}

public struct Comp: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var setNumber: Int
    public var units: [CompUnit]
    public var itemPriority: [String]
    public var rawTeamCode: String?
    public var parsedChampionIds: [String]
    public var notes: String?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String = UUID().uuidString,
        name: String,
        setNumber: Int = 19,
        units: [CompUnit] = [],
        itemPriority: [String] = [],
        rawTeamCode: String? = nil,
        parsedChampionIds: [String] = [],
        notes: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.setNumber = setNumber
        self.units = units
        self.itemPriority = itemPriority
        self.rawTeamCode = rawTeamCode
        self.parsedChampionIds = parsedChampionIds
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

// MARK: - Team code parsing

public enum TeamCode {
    public struct Parsed: Codable, Equatable, Sendable {
        public let rawCode: String
        public let prefix: String?
        public let setId: String?
        public let chunkSize: Int
        public let numericCodes: [Int]
        public let hexChunks: [String]
        public let championIds: [String]
        public let warnings: [String]

        public var isStructured: Bool {
            prefix != nil && setId != nil
        }
    }

    /// Parses Riot's compact TFT team planner code.
    ///
    /// Team codes look like `02<hex chunks><TFTSetNN>`. Prefix `02` uses 3-hex-digit
    /// champion chunks; older prefixes use 2-hex-digit chunks. If a chunk cannot be
    /// resolved against the local set data, it is still preserved with a stable
    /// placeholder ID so the raw import is never lost.
    public static func parse(_ rawInput: String, setData: SetData) -> Parsed {
        let raw = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            return Parsed(
                rawCode: rawInput,
                prefix: nil,
                setId: nil,
                chunkSize: 0,
                numericCodes: [],
                hexChunks: [],
                championIds: [],
                warnings: ["Empty team code."]
            )
        }

        // Support a JSON payload as a convenience for local test fixtures and manual imports.
        if let jsonParsed = parseJSONPayload(raw, setData: setData) {
            return jsonParsed
        }

        let regex = try? NSRegularExpression(
            pattern: "^(..)(.*?)(TFTSet\\d+(?:_Act\\d+)?)$",
            options: [.caseInsensitive]
        )
        let nsRange = NSRange(raw.startIndex..<raw.endIndex, in: raw)
        guard let match = regex?.firstMatch(in: raw, options: [], range: nsRange),
              let prefixRange = Range(match.range(at: 1), in: raw),
              let hexRange = Range(match.range(at: 2), in: raw),
              let setRange = Range(match.range(at: 3), in: raw) else {
            return parseUnstructured(raw, setData: setData)
        }

        let prefix = String(raw[prefixRange])
        let hexString = String(raw[hexRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        let setId = String(raw[setRange])
        let chunkSize = prefix == "02" ? 3 : 2
        let chars = Array(hexString.lowercased())
        var chunks: [String] = []
        var index = 0
        while index < chars.count {
            let end = min(index + chunkSize, chars.count)
            chunks.append(String(chars[index..<end]))
            index = end
        }

        var numericCodes: [Int] = []
        var usedChunks: [String] = []
        var championIds: [String] = []
        var warnings: [String] = []

        // Pre-index local champion codes for O(1) resolution.
        var codeMap: [Int: TFTChampion] = [:]
        var stringCodeMap: [String: TFTChampion] = [:]
        for champion in setData.champions {
            if let code = champion.teamPlannerCode {
                let normalized = code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if let numeric = Int(normalized, radix: 16) {
                    codeMap[numeric] = champion
                }
                if let decimal = Int(normalized) {
                    codeMap[decimal] = champion
                }
                stringCodeMap[normalized] = champion
            }
        }

        for chunk in chunks {
            guard chunk.count == chunkSize, let code = Int(chunk, radix: 16) else {
                warnings.append("Ignored malformed chunk '\(chunk)'.")
                continue
            }
            guard code != 0 else { continue }
            numericCodes.append(code)
            usedChunks.append(chunk)
            if let champion = codeMap[code] ?? stringCodeMap[chunk] {
                championIds.append(champion.id)
            } else {
                warnings.append("No local Set \(setData.setNumber) mapping for team code chunk '\(chunk)'.")
                championIds.append("TFTTeamCode_\(chunk)")
            }
        }

        return Parsed(
            rawCode: raw,
            prefix: prefix,
            setId: setId,
            chunkSize: chunkSize,
            numericCodes: numericCodes,
            hexChunks: usedChunks,
            championIds: championIds,
            warnings: warnings
        )
    }

    /// Builds a saved `Comp` from a pasted team code. Invalid or unmapped codes
    /// are retained verbatim alongside whatever champion IDs could be parsed.
    public static func makeComp(
        from rawCode: String,
        setData: SetData,
        name: String? = nil
    ) -> Comp {
        let parsed = parse(rawCode, setData: setData)
        let units = parsed.championIds.enumerated().map { index, championId in
            let champion = setData.champion(id: championId)
            return CompUnit(
                championId: championId,
                championName: champion?.name ?? championId,
                position: index
            )
        }
        let trimmedName = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fallbackName: String
        if let setId = parsed.setId {
            fallbackName = "Imported \(setId) Team Code"
        } else {
            fallbackName = "Imported Team Code"
        }
        return Comp(
            name: trimmedName.isEmpty ? fallbackName : trimmedName,
            setNumber: setData.setNumber,
            units: units,
            itemPriority: [],
            rawTeamCode: rawCode.trimmingCharacters(in: .whitespacesAndNewlines),
            parsedChampionIds: parsed.championIds,
            notes: parsed.warnings.isEmpty ? nil : parsed.warnings.joined(separator: " ")
        )
    }

    private static func parseJSONPayload(_ raw: String, setData: SetData) -> Parsed? {
        guard let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }

        var rawIDs: [String] = []
        if let array = object as? [Any] {
            for value in array {
                if let string = value as? String {
                    rawIDs.append(string)
                } else if let dict = value as? [String: Any] {
                    if let id = (dict["championId"] as? String) ?? (dict["id"] as? String) {
                        rawIDs.append(id)
                    }
                }
            }
        } else if let dict = object as? [String: Any] {
            if let array = (dict["champions"] as? [Any])
                ?? (dict["units"] as? [Any])
                ?? (dict["championIds"] as? [Any]) {
                for value in array {
                    if let string = value as? String {
                        rawIDs.append(string)
                    } else if let unit = value as? [String: Any],
                              let id = (unit["championId"] as? String) ?? (unit["id"] as? String) {
                        rawIDs.append(id)
                    }
                }
            }
        }

        guard !rawIDs.isEmpty else { return nil }
        let resolved = rawIDs.map { value -> String in
            setData.champion(id: value)?.id ?? value
        }
        return Parsed(
            rawCode: raw,
            prefix: "json",
            setId: nil,
            chunkSize: 0,
            numericCodes: [],
            hexChunks: [],
            championIds: resolved,
            warnings: []
        )
    }

    private static func parseUnstructured(_ raw: String, setData: SetData) -> Parsed {
        // Last-resort extraction: keep the raw code and pick out any known champion IDs.
        var found: [String] = []
        let lowered = raw.lowercased()
        for champion in setData.champions {
            if lowered.contains(champion.id.lowercased()) {
                found.append(champion.id)
            }
        }
        var warnings = ["Team code did not match the standard prefix/hex/TFTSetNN format."]
        if found.isEmpty {
            warnings.append("No champion IDs could be extracted; raw code was stored as-is.")
        }
        return Parsed(
            rawCode: raw,
            prefix: nil,
            setId: nil,
            chunkSize: 0,
            numericCodes: [],
            hexChunks: [],
            championIds: found,
            warnings: warnings
        )
    }
}

// MARK: - Static item math

public struct PriorityItem: Codable, Identifiable, Hashable, Sendable {
    public let order: Int
    public let itemId: String
    public let name: String
    public let components: [String]
    public let componentNames: [String]
    public let recipeText: String

    public var id: String {
        "\(order)-\(itemId)"
    }

    public init(
        order: Int,
        itemId: String,
        name: String,
        components: [String],
        componentNames: [String],
        recipeText: String
    ) {
        self.order = order
        self.itemId = itemId
        self.name = name
        self.components = components
        self.componentNames = componentNames
        self.recipeText = recipeText
    }
}

public struct BuildCount: Hashable, Sendable {
    /// Component ID -> required copies.
    public let counts: [String: Int]
    public let totalComponents: Int

    public init(counts: [String: Int] = [:]) {
        self.counts = counts
        self.totalComponents = counts.values.reduce(0, +)
    }

    public var isEmpty: Bool {
        totalComponents == 0
    }

    public func count(for component: String, in setData: SetData) -> Int {
        if let direct = counts[component] {
            return direct
        }
        guard let resolved = setData.component(namedOrID: component) else { return 0 }
        return counts[resolved.id] ?? 0
    }

    /// e.g. `Bow ×2 · Rod ×2 · Belt ×1`
    public func summary(in setData: SetData) -> String {
        let ordered = setData.components.compactMap { component -> String? in
            let value = counts[component.id] ?? 0
            guard value > 0 else { return nil }
            return "\(component.shortName) ×\(value)"
        }
        return ordered.isEmpty ? "No components required" : ordered.joined(separator: " · ")
    }
}

public enum CompCalculator {
    /// Resolves the comp's ordered priority items and their two-component recipes.
    public static func priorityItems(for comp: Comp, setData: SetData) -> [PriorityItem] {
        comp.itemPriority.enumerated().map { index, key in
            let item = setData.item(namedOrID: key)
            let name = item?.name ?? key
            let components = item?.components ?? []
            let componentNames = components.map { setData.componentName(for: $0) }
            let recipeText = componentNames.isEmpty ? "Unknown recipe" : componentNames.joined(separator: " + ")
            return PriorityItem(
                order: index + 1,
                itemId: item?.id ?? key,
                name: name,
                components: components,
                componentNames: componentNames,
                recipeText: recipeText
            )
        }
    }

    /// Counts total required components across all priority items. This is a
    /// static calculation from the comp definition, not interactive tracking.
    public static func buildCount(for comp: Comp, setData: SetData) -> BuildCount {
        buildCount(forPriorityItems: comp.itemPriority, setData: setData)
    }

    public static func buildCount(forPriorityItems itemKeys: [String], setData: SetData) -> BuildCount {
        var counts: [String: Int] = [:]
        for key in itemKeys {
            let item = setData.item(namedOrID: key)
            if let item {
                for component in item.components {
                    counts[component, default: 0] += 1
                }
            } else if let resolved = setData.component(namedOrID: key) {
                counts[resolved.id, default: 0] += 1
            }
        }
        return BuildCount(counts: counts)
    }
}

// MARK: - Local JSON comp store

public final class CompStore {
    public let databaseURL: URL
    private let fileManager: FileManager

    public private(set) var comps: [Comp] = []

    public static func defaultDatabaseURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base
            .appendingPathComponent("TFTHelper", isDirectory: true)
            .appendingPathComponent("comps.json")
    }

    public init(databaseURL: URL? = nil, fileManager: FileManager = .default) throws {
        self.databaseURL = databaseURL ?? Self.defaultDatabaseURL()
        self.fileManager = fileManager
        let directory = self.databaseURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try load()
    }

    public func load() throws {
        guard fileManager.fileExists(atPath: databaseURL.path) else {
            comps = []
            return
        }
        let data = try Data(contentsOf: databaseURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([Comp].self, from: data) {
            comps = decoded
        } else {
            // Tolerate an empty or previously manually-edited file without crashing the app.
            comps = []
        }
    }

    public func save() throws {
        let directory = databaseURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(comps)
        try data.write(to: databaseURL, options: .atomic)
    }

    public func add(_ comp: Comp) throws {
        comps.append(comp)
        try save()
    }

    public func update(_ comp: Comp) throws {
        guard let index = comps.firstIndex(where: { $0.id == comp.id }) else {
            try add(comp)
            return
        }
        var updated = comp
        updated.updatedAt = Date()
        comps[index] = updated
        try save()
    }

    public func remove(id: String) throws {
        comps.removeAll { $0.id == id }
        try save()
    }

    public func comp(id: String) -> Comp? {
        comps.first { $0.id == id }
    }

    @discardableResult
    public func importTeamCode(_ rawCode: String, setData: SetData, name: String? = nil) throws -> Comp {
        let comp = TeamCode.makeComp(from: rawCode, setData: setData, name: name)
        try add(comp)
        return comp
    }

    public static func priorityItems(for comp: Comp, setData: SetData) -> [PriorityItem] {
        CompCalculator.priorityItems(for: comp, setData: setData)
    }

    public static func buildCount(for comp: Comp, setData: SetData) -> BuildCount {
        CompCalculator.buildCount(for: comp, setData: setData)
    }
}
