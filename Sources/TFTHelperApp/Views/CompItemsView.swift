import SwiftUI
import TFTHelperCore

struct CompItemsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var showPasteSheet = false
    @State private var showRecipes = false

    private var setData: SetData { appState.setData }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if let comp = appState.pinnedComp {
                compDetails(comp)
            } else {
                emptyState
            }
        }
        .sheet(isPresented: $showPasteSheet) {
            PasteTeamCodeSheet()
                .environmentObject(appState)
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Text("Pinned Comp")
                    .font(.subheadline.bold())
                Picker("Pinned Comp", selection: Binding(
                    get: { appState.pinnedCompID ?? "" },
                    set: { appState.pinComp(id: $0.isEmpty ? nil : $0) }
                )) {
                    Text("None").tag("")
                    ForEach(appState.comps) { comp in
                        Text(comp.name).tag(comp.id)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
            }
            HStack(spacing: 6) {
                Button {
                    showPasteSheet = true
                } label: {
                    Label("Paste Team Code", systemImage: "doc.on.clipboard")
                }
                .controlSize(.small)
                Spacer()
                if let comp = appState.pinnedComp {
                    Button(role: .destructive) {
                        appState.deleteComp(comp)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .help("Delete comp")
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "square.stack.3d.up")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("No Pinned Comp")
                .font(.headline)
            Text("Paste a Riot team planner code to import and pin a comp locally. No web comp scraping.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Paste Team Code") {
                showPasteSheet = true
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func compDetails(_ comp: Comp) -> some View {
        let priorityItems = CompCalculator.priorityItems(for: comp, setData: setData)
        let buildCount = CompCalculator.buildCount(for: comp, setData: setData)
        let unitNames = comp.units.map { unit -> String in
            setData.champion(id: unit.championId)?.name ?? unit.championName
        }

        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(comp.name)
                        .font(.title3.bold())
                    if !unitNames.isEmpty {
                        Text("Units: \(unitNames.joined(separator: " · "))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if !comp.parsedChampionIds.isEmpty {
                        Text("Parsed IDs: \(comp.parsedChampionIds.joined(separator: ", "))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let notes = comp.notes, !notes.isEmpty {
                        Text(notes)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Priority Items")
                        .font(.headline)
                    if priorityItems.isEmpty {
                        Text("No item priorities yet for this imported comp.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(priorityItems) { item in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("\(item.order).")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.name)
                                        .font(.subheadline)
                                    Text(item.recipeText)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Build Count")
                        .font(.headline)
                    Text(buildCount.isEmpty ? "—" : buildCount.summary(in: setData))
                        .font(.system(.subheadline, design: .monospaced))
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color.secondary.opacity(0.08))
                        )
                }

                DisclosureGroup("Item Recipe Matrix", isExpanded: $showRecipes) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(setData.items) { item in
                            HStack(alignment: .firstTextBaseline) {
                                Text(item.name)
                                    .font(.caption)
                                Spacer()
                                Text(item.components.map { setData.componentShortName(for: $0) }.joined(separator: " + "))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.top, 4)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct PasteTeamCodeSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var name = ""
    @State private var errorMessage = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Paste Team Code")
                .font(.title3.bold())
            Text("Import a Riot team planner code into the local comp database. Unrecognized codes are stored verbatim with parsed champion IDs.")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("Comp name (optional)", text: $name)
                .textFieldStyle(.roundedBorder)
            TextEditor(text: $code)
                .font(.system(.caption, design: .monospaced))
                .frame(height: 120)
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(Color.secondary.opacity(0.4))
                )
            if !errorMessage.isEmpty {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Import") {
                    let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let comp = appState.importTeamCode(
                        code,
                        name: trimmedName.isEmpty ? nil : trimmedName
                    ) {
                        _ = comp
                        dismiss()
                    } else {
                        errorMessage = appState.statusMessage
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 330)
    }
}
