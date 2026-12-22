import Foundation

/// One small example of each file the app imports, for players to copy the
/// columns from. They're also what the acceptance test imports.
public enum ImportExamples {
    public static let files: [ImportFile] = [
        ImportFile(name: "practice-shots.csv", text: shots),
        ImportFile(name: "rounds.csv", text: rounds),
        ImportFile(name: "holes.csv", text: holes),
        ImportFile(name: "handicap.csv", text: handicap),
    ]

    /// Writes the examples to a temporary folder, to share or save to Files.
    public static func write() throws -> [URL] {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("CSV examples", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try files.map { file in
            let url = folder.appendingPathComponent(file.name)
            try Data(file.text.utf8).write(to: url)
            return url
        }
    }

    static let shots = """
    session date,club,club speed (mph),ball speed (mph),launch angle,spin rate,carry (yds),total (yds),carry side (yds),club path,face angle
    2026-10-03 10:00,7 Iron,79.8,105.9,16.8,6480,152.1,157.4,-3.2,-1.1,-2.0
    2026-10-03 10:00,7 Iron,80.6,107.4,16.1,6390,155.0,160.8,4.1,-0.6,1.2
    2026-10-03 10:00,7 Iron,79.1,103.0,17.9,6710,147.3,151.9,6.8,-2.3,1.5
    2026-10-03 10:00,7 Iron,80.2,106.8,16.4,6520,153.6,158.7,-1.0,0.4,-0.3
    2026-10-03 10:00,7 Iron,78.9,104.6,17.2,6600,149.8,154.6,2.7,-1.4,0.5
    2026-10-03 10:00,7 Iron,80.9,107.9,15.9,6350,156.2,162.0,-5.5,0.9,-2.1
    2026-10-03 10:00,Driver,99.4,145.2,12.2,2680,229.5,250.1,12.4,-2.6,1.1
    2026-10-03 10:00,Driver,100.8,147.9,11.6,2590,234.8,256.7,-8.3,-0.9,-1.9
    2026-10-03 10:00,Driver,98.7,142.0,13.4,2910,221.9,239.6,18.9,-3.4,1.8
    2026-10-03 10:00,Driver,101.2,148.6,12.0,2640,236.4,257.9,3.0,-1.2,0.0
    2026-10-03 10:00,Driver,99.9,144.8,12.7,2760,228.3,247.8,-14.1,-0.2,-2.7
    2026-10-03 10:00,Driver,100.3,146.7,12.3,2700,232.0,252.5,6.6,-1.8,0.4
    """

    static let rounds = """
    date,course,tee,holes played,par,score,course handicap,fairways hit,fairways left,fairways right,greens hit,putts,average drive (yds),longest drive (yds)
    2026-09-12,Example Links,White,18,72,86,13,7,3,4,6,33,238,259
    2026-09-26,Example Links,White,18,72,84,12,8,4,2,8,34,241,262
    2026-10-10,Example Links,White,9,36,41,6,4,1,2,3,16,240,255
    """

    static let holes = """
    date,course,hole,par,yards,stroke index,score,putts
    2026-10-10,Example Links,1,4,382,7,4,2
    2026-10-10,Example Links,2,5,510,11,6,2
    2026-10-10,Example Links,3,3,164,15,3,2
    2026-10-10,Example Links,4,4,405,1,5,2
    2026-10-10,Example Links,5,4,352,13,4,2
    2026-10-10,Example Links,6,3,188,9,4,2
    2026-10-10,Example Links,7,5,532,3,5,1
    2026-10-10,Example Links,8,4,368,17,4,1
    2026-10-10,Example Links,9,4,418,5,6,2
    """

    static let handicap = """
    date,handicap
    2026-09-01,13.1
    2026-09-13,12.8
    2026-09-27,12.2
    """
}
