import Foundation
import Security

/// Generates URL-safe 21-character NanoID strings for client-created chat IDs and message/run IDs.
public enum ClientIDGenerator {
    public static let defaultLength = 21
    private static let alphabet: [Character] = Array(
        "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_abcdefghijklmnopqrstuvwxyz-"
    )

    public static func makeID(length: Int = defaultLength) -> String {
        guard length > 0 else { return "" }
        var bytes = [UInt8](repeating: 0, count: length)
        let status = SecRandomCopyBytes(kSecRandomDefault, length, &bytes)
        if status != errSecSuccess {
            var rng = SystemRandomNumberGenerator()
            for index in 0..<length {
                bytes[index] = UInt8.random(in: 0...255, using: &rng)
            }
        }
        // Alphabet length is 64 (power of two), so `& 63` is strictly uniform with zero modulo bias.
        return String(bytes.map { alphabet[Int($0 & 63)] })
    }
}
