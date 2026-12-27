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

    /// A made-up Garmin Golf practice session, for the acceptance test. Not
    /// one of the examples to copy: Garmin's app writes this file itself. Its
    /// columns and units are those of a 2026 export.
    public static let garmin = ImportFile(name: "DrivingRange-2026-10-04 20_31_08 +0000.csv", text: """
    Date,Player,Club Name,Brand/Model,Club Type,Club Speed,Attack Angle,Club Path,Club Face,Face to Path,Ball Speed,Smash Factor,Launch Angle,Launch Direction,Backspin,Sidespin,Spin Rate,Spin Rate Type,Spin Axis,Apex Height,Carry Distance,Carry Deviation Angle,Carry Deviation Distance,Total Distance,Total Deviation Angle,Total Deviation Distance,Target Total Distance,Target Carry Distance,Note,Tag,Air Density,Temperature,Air Pressure,Relative Humidity,Backswing Time,Downswing Time,Swing Tempo
    ,,,,,[mph],[deg],[deg],[deg],[deg],[mph],,[deg],[deg],[rpm],[rpm],[rpm],,[deg],[yds],[Yards],[deg],[Yards],[Yards],[deg],[Yards],[Yards],[Yards],,,[g/L],[deg F],[kPa],[%],[sec],[sec],
    10/4/26 16:10:00,Player,,,7 Iron,80.4,-3.1,1.2,0.4,-0.8,106.3,1.32,17.2,0.6,6306,-231,6310,Estimated,-2.1,28.7,151.8,-0.5,-1.2,157.0,-0.5,-1.2,,,,,1.18,66.0,99.4,58,0.80,0.27,3.0
    10/4/26 16:12:17,Player,,,7 Iron,79.2,-2.6,2.4,1.9,-0.5,103.8,1.31,18.0,2.0,6479,-113,6480,Measured,-1.0,29.2,147.1,1.5,3.9,151.9,1.5,4.0,,,,,1.18,66.0,99.4,58,0.80,0.27,3.0
    10/4/26 16:14:34,Player,,,7 Iron,81.1,-3.8,0.3,-1.1,-1.4,107.9,1.33,16.5,-0.8,6231,-327,6240,Measured,-3.0,28.4,155.3,-2.3,-6.2,160.9,-2.3,-6.5,,,,,1.18,66.0,99.4,58,0.80,0.27,3.0
    10/4/26 16:16:51,Player,,,7 Iron,80.0,-3.3,1.7,2.6,0.9,105.2,1.31,17.6,2.4,6395,246,6400,Estimated,2.2,29.0,149.9,3.5,9.2,154.8,3.5,9.5,,,,,1.18,66.0,99.4,58,0.80,0.27,3.0
    10/4/26 16:24:08,Player,,,Driver,99.1,1.4,-1.6,0.2,1.8,144.3,1.46,12.9,-0.1,2733,196,2740,Measured,4.1,29.5,227.6,1.9,7.7,247.5,1.9,8.4,,,,,1.18,66.0,99.4,58,0.80,0.27,3.0
    10/4/26 16:26:25,Player,,,Driver,100.6,0.8,-2.2,-1.4,0.8,147.1,1.46,12.1,-1.5,2648,106,2650,Measured,2.3,28.3,233.0,-0.4,-1.4,254.2,-0.4,-1.6,,,,,1.18,66.0,99.4,58,0.80,0.27,3.0
    10/4/26 16:28:42,Player,,,Driver,98.3,1.9,-3.0,1.1,4.1,141.5,1.44,13.8,0.5,2863,397,2890,Estimated,7.9,30.9,220.4,4.5,17.1,238.1,4.5,18.5,,,,,1.18,66.0,99.4,58,0.80,0.27,3.0
    10/4/26 16:30:59,Player,,,Driver,101.0,1.1,-0.9,-0.6,0.3,148.2,1.47,11.8,-0.7,2600,36,2600,Measured,0.8,27.9,235.7,-0.3,-1.2,257.3,-0.3,-1.3,,,,,1.18,66.0,99.4,58,0.80,0.27,3.0
    """)
}
