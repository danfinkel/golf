import SwiftData
import SwiftUI
import TrackManKit

/// Home's way in to practice routines: how the last graded run went.
struct RoutinesHomeCard: View {
    @Query(sort: \StoredRoutine.createdAt) private var routines: [StoredRoutine]
    @Query(sort: \StoredRoutineRun.sessionDate) private var runs: [StoredRoutineRun]

    private var latest: StoredRoutineRun? { runs.last { $0.score != nil } }

    private var subtitle: String {
        if let latest {
            return "\(latest.routineName), \(latest.sessionDate.formatted(.dateTime.month().day()))"
        }
        if routines.isEmpty { return "Build drills with targets, then grade a session" }
        return "\(routines.count) \(routines.count == 1 ? "routine" : "routines"), none graded yet"
    }

    var body: some View {
        DashboardCard(title: "Practice routines", subtitle: subtitle,
                      headline: Format.percent(latest?.score)) {
            EmptyView()
        }
    }
}

/// Your routines, then ready-made ones to add.
struct RoutinesView: View {
    @Environment(\.modelContext) private var context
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
                            step(2, "Hit the routine on TrackMan, then sync.")
                            step(3, "Attach the session. Shots are matched to drills in order by club, and you can fix any the app gets wrong.")
                            step(4, "See each drill's hit rate, an overall score and how it moves over time.")
                        }
                    }
                } else {
                    ForEach(routines) { routine in
                        NavigationLink {
                            RoutineDetailView(routine: routine)
                        } label: {
                            RoutineRowCard(routine: routine, runs: runs.filter { $0.routineID == routine.id })
                        }
                        .buttonStyle(.plain)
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
                    TemplateCard(template: template) { add(template) }
                }
            }
            .padding()
        }
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle("Routines")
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
        added = routine
    }
}

private struct RoutineRowCard: View {
    let routine: StoredRoutine
    let runs: [StoredRoutineRun]

    var body: some View {
        let drills = routine.drills
        let graded = runs.filter { $0.score != nil }
        let shots = drills.reduce(0) { $0 + $1.shotCount }
        DashboardCard(title: routine.name,
                      subtitle: "\(drills.count) \(drills.count == 1 ? "drill" : "drills"), \(shots) balls",
                      headline: Format.percent(graded.last?.score)) {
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
                Button("Add to my routines", action: onAdd)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .padding(.top, 4)
            }
        }
    }
}
