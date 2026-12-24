import Foundation

/// "Share your net score": whether shared rounds carry the net score and
/// course handicap. Off until the player turns it on, because together with
/// the gross score they give away the handicap. Kept on this phone.
enum NetSharing {
    static let key = "shareNetScore"

    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }
}
