import Combine
import Foundation
import Supabase
import TrackManKit

/// Each course's mapped shapes from OpenStreetMap, saved on this iPhone so
/// a course is downloaded once. The course-shapes server function fetches a
/// course from OpenStreetMap the first time anyone asks and shares it with
/// every player after that, so the download is usually one small file.
///
/// Nothing here ever shows a spinner or an error: a hole map draws its
/// generic hole until shapes arrive, and keeps it when a course has none.
@MainActor
final class CourseShapesStore: ObservableObject {
    static let shared = CourseShapesStore()

    struct Entry: Codable {
        /// Nil when OpenStreetMap has no matching course.
        let shapes: CourseShapes?
        let fetchedAt: Date
    }

    /// Bumped when a download finishes, so maps showing that course redraw.
    @Published private(set) var revision = 0

    /// Courses read from disk or downloaded this launch. Not published:
    /// views read it while drawing, and a read must not publish a change.
    private var memory: [String: Entry] = [:]
    private var checked: Set<String> = []
    private var inFlight: Set<String> = []
    private let folder: URL?

    /// A course with nothing mapped is asked about again after this long, in
    /// case someone maps it; a mapped one is refreshed after this long.
    private static let retryNone: TimeInterval = 14 * 86_400
    private static let refresh: TimeInterval = 90 * 86_400

    init(folderName: String = "course-shapes") {
        folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent(folderName, isDirectory: true)
    }

    /// The course's shapes when they're on this iPhone.
    func shapes(forCourse name: String?) -> CourseShapes? {
        guard let name else { return nil }
        let key = CourseProfile.key(for: name)
        if key == Self.demoKey { return DemoCourseShapes.shapes }
        return entry(for: key)?.shapes
    }

    /// Downloads the course's shapes when they aren't here yet, or are old.
    /// Quiet: when signed out, offline or the server has none, nothing changes.
    func fetchIfNeeded(_ profile: CourseProfile, client: SupabaseClient?) async {
        let key = profile.key
        guard key != Self.demoKey, !inFlight.contains(key), !checked.contains(key) else { return }
        if let saved = entry(for: key) {
            let age = Date().timeIntervalSince(saved.fetchedAt)
            if age < (saved.shapes == nil ? Self.retryNone : Self.refresh) { return }
        }
        guard let client, (try? await client.auth.session) != nil else { return }
        inFlight.insert(key)
        defer { inFlight.remove(key) }
        guard let shapes = await CourseShapesService.lookUp(profile, client: client) else {
            // Unreachable or not deployed: don't ask again until next launch.
            checked.insert(key)
            return
        }
        let entry = Entry(shapes: shapes.value, fetchedAt: Date())
        memory[key] = entry
        checked.insert(key)
        save(entry, for: key)
        revision += 1
    }

    // MARK: Disk

    private static let demoKey = CourseProfile.key(for: DemoData.courseName)

    private func entry(for key: String) -> Entry? {
        if let entry = memory[key] { return entry }
        guard let url = fileURL(for: key), let data = try? Data(contentsOf: url),
              let entry = try? JSONDecoder().decode(Entry.self, from: data) else { return nil }
        memory[key] = entry
        return entry
    }

    private func save(_ entry: Entry, for key: String) {
        guard let folder, let url = fileURL(for: key) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(entry) {
            try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    private func fileURL(for key: String) -> URL? {
        let name = Data(key.utf8).base64EncodedString()
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "+", with: "-")
        return folder?.appendingPathComponent(String(name.prefix(200)) + ".json")
    }
}

/// Asks the course-shapes Supabase Edge Function for a course's shapes.
enum CourseShapesService {
    private struct Request: Encodable {
        struct Hole: Encodable {
            let number: Int
            let par: Int
            let yards: Int
        }

        let course: String
        let holes: [Hole]
    }

    private struct Reply: Decodable {
        let shapes: CourseShapes?
    }

    /// A server answer, which may be "no shapes for this course".
    struct Answer {
        let value: CourseShapes?
    }

    /// Nil when the server couldn't answer (offline, not deployed, OpenStreetMap down).
    static func lookUp(_ profile: CourseProfile, client: SupabaseClient) async -> Answer? {
        let holes = profile.holes.compactMap { hole in
            hole.yards.map { Request.Hole(number: hole.number, par: hole.par, yards: $0) }
        }
        guard !holes.isEmpty else { return nil }
        do {
            let reply: Reply = try await client.functions.invoke(
                "course-shapes",
                options: FunctionInvokeOptions(
                    query: [],
                    body: Request(course: profile.name, holes: holes),
                    timeoutInterval: 90))
            return Answer(value: reply.shapes)
        } catch {
            return nil
        }
    }
}
