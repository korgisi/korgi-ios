import Foundation

/// Shared JSON encoding and decoding configured for Korgi's `/api/v1` contract.
///
/// Decodes ISO-8601 UTC timestamps both with fractional seconds (including microsecond precision
/// emitted by Python/Pydantic) and without fractional seconds.
public enum KorgiCoding {
    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            if let date = parseISO8601Date(raw) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Expected ISO-8601 date string, got: \(raw)"
            )
        }
        return decoder
    }

    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(formatISO8601Date(date))
        }
        return encoder
    }

    public static func parseISO8601Date(_ string: String) -> Date? {
        let withFractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        if let date = try? withFractional.parse(string) {
            return date
        }
        let wholeSeconds = Date.ISO8601FormatStyle(includingFractionalSeconds: false)
        if let date = try? wholeSeconds.parse(string) {
            return date
        }
        return nil
    }

    public static func formatISO8601Date(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }
}
