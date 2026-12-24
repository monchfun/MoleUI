import Foundation

struct TouchIDStatusPayload: Decodable {
    let command: String?
    let enabled: Bool?
}
