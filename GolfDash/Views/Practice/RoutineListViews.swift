import SwiftData
import SwiftUI
import TrackManKit

/// Your routines, then ready-made ones to add. With `onPick` it chooses
/// the routine for your next range session instead: tapping a routine, or
/// adding a ready-made one, picks it and closes.
struct RoutinesView: View {
    /// The routine already picked, marked with a check.
    var pickedID: UUID?
    var onPick: ((StoredRoutine) -> Void)?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \StoredRoutine.createdAt) private var routines: [StoredRoutine]
    @Query(sort: \StoredRoutineRun.sessionDate) private var runs: [StoredRoutineRun]
    @State private var creating = false
    @State private var added: StoredRoutine?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if routines.isEmpty {
                    DashboardCard(title: "Grade your practice", subtitle: "How it works", headline: nil, showsChevron: false) {
                        VStack(alignment: .leading, spacing: 8) {
                            step(1, "Build a routine: drills with a club, a number of balls and a target, like carry 150 ±5 yd.")
                            step(2, "Hit the routine, then sync with TrackMan or import your shots.")
                            step(3, "Attach the session. Shots are matched to drills in order by club, and you can fix any the app gets wrong.")
                            step(4, "See each drill's hit rate, an overall score and how it moves over time.")
                        }
                    }
                } else {
                    ForEach(routines) { routine in
                        let card = RoutineRowCard(routine: routine, runs: runs.filter { $0.routineID == routine.id },
                                                  picked: onPick != nil && routine.id == pickedID)
                        if let onPick {
                            Button {
                                onPick(routine)
                                dismiss()
                            } label: {
                                card
                            }
                            .buttonStyle(.plain)
                        } else {
                            NavigationLink {
                                RoutineDetailView(routine: routine)
                            } label: {
                                card
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Button {
                    creating = true
                } label: {
                    Label("New routine", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                SectionTitle("Ready-made")
                ForEach(DrillLibrary.routines) { template in
                    TemplateCard(template: template, addLabel: onPick == nil ? "Add to my routines" : "Use this routine") { add(template) }
                }
            }
            .padding()
        }
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle(onPick == nil ? "Routines" : "Choose a routine")
        .sheet(isPresented: $creating) {
            RoutineEditorView(routine: nil)
                .themed()
        }
        .navigationDestination(item: $added) { routine in
            RoutineDetailView(routine: routine)
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.footnote.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Theme.pine, in: Circle())
            Text(text).font(.subheadline).foregroundStyle(Theme.ink)
        }
    }

    private func add(_ template: RoutineTemplate) {
        let routine = StoredRoutine(name: template.name, drills: template.drills.map { $0.copy() })
        context.insert(routine)
        try? context.save()
        if let onPick {
            onPick(routine)
            dismiss()
        } else {
            added = routine
        }
    }
}

private struct RoutineRowCard: View {
    let routine: StoredRoutine
    let runs: [StoredRoutineRun]
    var picked = false

    var body: some View {
        let drills = routine.drills
        let graded = runs.filter { $0.score != nil }
        let shots = drills.reduce(0) { $0 + $1.shotCount }
        DashboardCard(title: routine.name,
                      subtitle: "\(drills.count) \(drills.count == 1 ? "drill" : "drills"), \(shots) balls",
                      headline: Format.percent(graded.last?.score)) {
            if picked {
                Label("Your next range session", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.pine)
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(drills.prefix(4).enumerated()), id: \.offset) { index, drill in
                    Text("\(index + 1). \(drill.name) · \(drill.summary)")
                        .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
                if drills.count > 4 {
                    Text("and \(drills.count - 4) more").font(.footnote).foregroundStyle(.secondary)
                }
                if let last = graded.last {
                    Text("Last graded \(last.sessionDate.formatted(.dateTime.month().day())) · \(graded.count) \(graded.count == 1 ? "run" : "runs")")
                        .font(.caption.weight(.semibold)).foregroundStyle(Theme.pine)
                }
            }
        }
    }
}

private struct TemplateCard: View {
    let template: RoutineTemplate
    var addLabel = "Add to my routines"
    let onAdd: () -> Void

    var body: some View {
        DashboardCard(title: template.name, subtitle: template.blurb, headline: nil, showsChevron: false) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(template.drills) { drill in
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(drill.name) · \(drill.summary)").font(.footnote).foregroundStyle(Theme.ink)
                        Spacer()
                        Text(drill.targets.map(\.label).joined(separator: ", "))
                            .font(.caption).foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                }
                Button(addLabel, action: onAdd)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .padding(.top, 4)
            }
        }
    }
}
