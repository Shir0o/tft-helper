import SwiftUI
import TFTHelperCore

struct SlotKey: Hashable {
    let boardRank: Int
    let slotIndex: Int
}

struct FlexBuilderView: View {
    @EnvironmentObject private var appState: AppState
    @State private var collabUnits: Set<String> = []
    @State private var heldUnits: Set<String> = []
    @State private var level: Int = 8
    @State private var preset: FlexPreset = .balanced
    @State private var emblems: [String: Int] = [:]
    @State private var includeUnlockables = false
    @State private var showCollabPicker = false
    @State private var showHeldPicker = false
    @State private var showEmblems = false
    @State private var selectedSlot: SlotKey?
    @State private var result: FlexResult?

    private var setData: SetData { appState.setData }

    private var plan: MatchPlan {
        MatchPlan(
            collabUnits: collabUnits,
            level: level,
            heldUnits: heldUnits,
            emblems: emblems,
            includeUnlockables: includeUnlockables
        )
    }

    private var solveKey: String {
        let collab = collabUnits.sorted().joined(separator: ",")
        let held = heldUnits.sorted().joined(separator: ",")
        let emblemKey = emblems.keys.sorted().map { "\($0):\(emblems[$0] ?? 0)" }.joined(separator: ",")
        return "\(collab)|\(held)|\(level)|\(preset.rawValue)|\(includeUnlockables)|\(emblemKey)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                unitSection(
                    title: "Collab Units",
                    subtitle: "Enter this game's 5–6 Collab champions.",
                    selected: $collabUnits,
                    addTitle: "Add Collab Units",
                    showPicker: $showCollabPicker
                )

                HStack {
                    Text("Level")
                        .font(.subheadline.bold())
                    Spacer()
                    Stepper("\(level)", value: $level, in: 1...10)
                        .labelsHidden()
                    Text("\(level)")
                        .font(.system(.subheadline, design: .monospaced))
                        .frame(minWidth: 22)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Scoring Preset")
                        .font(.subheadline.bold())
                    Picker("Scoring Preset", selection: $preset) {
                        ForEach(FlexPreset.allCases) { option in
                            Text(option.displayName).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                unitSection(
                    title: "Held Units",
                    subtitle: "Units currently in hand or on board.",
                    selected: $heldUnits,
                    addTitle: "Add Held Units",
                    showPicker: $showHeldPicker
                )

                DisclosureGroup("Emblems / Unlockables", isExpanded: $showEmblems) {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Include unlockables (7g)", isOn: $includeUnlockables)
                            .font(.caption)
                        Text("Sona is auto-included at level 10 when Collab units are present.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        if !emblems.isEmpty {
                            ForEach(emblems.keys.sorted(), id: \.self) { traitName in
                                HStack(spacing: 6) {
                                    Text(traitName)
                                        .font(.caption)
                                    Spacer()
                                    Button("-") { adjustEmblem(traitName, by: -1) }
                                        .controlSize(.mini)
                                    Text("\(emblems[traitName] ?? 0)")
                                        .font(.caption.monospacedDigit())
                                        .frame(minWidth: 14)
                                    Button("+") { adjustEmblem(traitName, by: 1) }
                                        .controlSize(.mini)
                                }
                            }
                        }
                        Menu("Add Emblem") {
                            ForEach(setData.traits.filter { emblems[$0.name] == nil }.sorted { $0.name < $1.name }) { trait in
                                Button(trait.name) {
                                    emblems[trait.name] = 1
                                }
                            }
                        }
                        .controlSize(.small)
                    }
                    .padding(.top, 4)
                }
                .font(.subheadline.bold())

                Divider()

                boardsSection
            }
            .padding(10)
        }
        .sheet(isPresented: $showCollabPicker) {
            ChampionPickerSheet(
                title: "Collab Units",
                champions: setData.champions,
                selection: $collabUnits
            )
        }
        .sheet(isPresented: $showHeldPicker) {
            ChampionPickerSheet(
                title: "Held Units",
                champions: setData.champions,
                selection: $heldUnits
            )
        }
        .task(id: solveKey) {
            let currentPlan = plan
            let currentPreset = preset
            result = FlexSolver(setData: appState.setData).solve(
                plan: currentPlan,
                preset: currentPreset,
                maxBoards: 5
            )
        }
    }

    private func unitSection(
        title: String,
        subtitle: String,
        selected: Binding<Set<String>>,
        addTitle: String,
        showPicker: Binding<Bool>
    ) -> some View {
        let sortedIDs = selected.wrappedValue.sorted { lhs, rhs in
            let lName = setData.champion(id: lhs)?.name ?? lhs
            let rName = setData.champion(id: rhs)?.name ?? rhs
            return lName < rName
        }
        return VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline.bold())
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
            if !sortedIDs.isEmpty {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 92), spacing: 4)],
                    alignment: .leading,
                    spacing: 4
                ) {
                    ForEach(sortedIDs, id: \.self) { id in
                        SelectedUnitChip(
                            title: unitLabel(id),
                            onRemove: {
                                selected.wrappedValue.remove(id)
                            }
                        )
                    }
                }
            }
            Button(addTitle) {
                showPicker.wrappedValue = true
            }
            .controlSize(.small)
        }
    }

    private func unitLabel(_ id: String) -> String {
        if let champion = setData.champion(id: id) {
            return "\(champion.name) · \(champion.cost)g"
        }
        return id
    }

    private func adjustEmblem(_ name: String, by delta: Int) {
        let newValue = (emblems[name] ?? 0) + delta
        if newValue <= 0 {
            emblems.removeValue(forKey: name)
        } else {
            emblems[name] = min(newValue, 9)
        }
    }

    @ViewBuilder
    private var boardsSection: some View {
        if let boards = result?.boards {
            VStack(alignment: .leading, spacing: 8) {
                Text("Top Boards")
                    .font(.subheadline.bold())
                if boards.isEmpty {
                    Text("No legal boards for this plan.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(boards) { board in
                        BoardCardView(
                            board: board,
                            selectedSlot: $selectedSlot,
                            onPin: {
                                appState.pinBoard(board)
                            }
                        )
                    }
                }
            }
        } else {
            Text("Solving…")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct BoardCardView: View {
    let board: FlexBoard
    @Binding var selectedSlot: SlotKey?
    let onPin: () -> Void

    private var activeTraitsText: String {
        let active = board.activeTraits.filter(\.isActive)
        if active.isEmpty {
            return "No active traits yet"
        }
        return active.map(\.display).joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("#\(board.rank)")
                    .font(.subheadline.bold())
                Text(String(format: "Score %.1f", board.score))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Pin") {
                    onPin()
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 72), spacing: 4)],
                alignment: .leading,
                spacing: 4
            ) {
                ForEach(Array(board.champions.enumerated()), id: \.offset) { index, champion in
                    let key = SlotKey(boardRank: board.rank, slotIndex: index)
                    Button {
                        selectedSlot = (selectedSlot == key) ? nil : key
                    } label: {
                        VStack(spacing: 1) {
                            Text(champion.name)
                                .font(.caption2.bold())
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            Text("\(champion.cost)g")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .padding(.horizontal, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 5)
                                .fill(selectedSlot == key ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.12))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Text(activeTraitsText)
                .font(.caption2)
                .foregroundStyle(.secondary)

            if let selectedSlot,
               selectedSlot.boardRank == board.rank,
               let slot = board.slots.first(where: { $0.index == selectedSlot.slotIndex }) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Substitutes for \(slot.champion.name) (\(slot.champion.cost)g)")
                        .font(.caption.bold())
                    if slot.bestSubstitutes.isEmpty {
                        Text("No substitutes available.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(slot.bestSubstitutes) { substitute in
                            Text(substitute.summary)
                                .font(.caption2)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.accentColor.opacity(0.08))
                )
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.secondary.opacity(0.3))
        )
    }
}

struct SelectedUnitChip: View {
    let title: String
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 3) {
            Text(title)
                .font(.caption2)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            Button {
                onRemove()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.caption2)
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(Color.secondary.opacity(0.14))
        )
    }
}

struct ChampionPickerSheet: View {
    let title: String
    let champions: [TFTChampion]
    @Binding var selection: Set<String>
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filtered: [TFTChampion] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filteredList = trimmed.isEmpty
            ? champions
            : champions.filter { champion in
                champion.name.localizedCaseInsensitiveContains(trimmed)
                    || champion.traits.contains { $0.localizedCaseInsensitiveContains(trimmed) }
                    || champion.id.localizedCaseInsensitiveContains(trimmed)
            }
        return filteredList.sorted { lhs, rhs in
            if lhs.cost != rhs.cost {
                return lhs.cost > rhs.cost
            }
            return lhs.name < rhs.name
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.headline)
                Spacer()
                Text("\(selection.count) selected")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Done") { dismiss() }
                    .controlSize(.small)
            }
            TextField("Search champions or traits", text: $query)
                .textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(filtered) { champion in
                        let isSelected = selection.contains(champion.id)
                        Button {
                            if isSelected {
                                selection.remove(champion.id)
                            } else {
                                selection.insert(champion.id)
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text(champion.name)
                                    .font(.subheadline)
                                Text("\(champion.cost)g")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(champion.traits.joined(separator: " · "))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                            }
                            .padding(.vertical, 3)
                            .padding(.horizontal, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 310, height: 460)
    }
}
