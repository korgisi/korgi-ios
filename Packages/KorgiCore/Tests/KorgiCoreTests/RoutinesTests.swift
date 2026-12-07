import Foundation
import KorgiCore
import Testing

@Suite("Bot Routines DTOs, Formatting, and API Client Tests")
struct RoutinesTests {
    private func makeClient(
        serverURL: String = "https://korgi.example.com",
        handler: @escaping @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)
    ) throws -> KorgiAPIClient {
        let normalized = try ServerURL(rawValue: serverURL)
        let credentials = CredentialStore(keychain: InMemoryKeychainStore())
        try credentials.saveSessionToken("tok-routines-test", for: normalized)
        let sessionStore = InMemoryServerSessionStore(initial: ActiveServerSession(serverURL: normalized))
        let http = KorgiHTTPClient(
            session: MockURLProtocol.makeSession(handler: handler),
            sessionStore: sessionStore,
            credentialStore: credentials
        )
        return KorgiAPIClient(http: http)
    }

    @Test("RoutineLastRunStatus decodes known values and preserves unknown fallback")
    func routineLastRunStatusDefensiveDecoding() throws {
        let decoder = KorgiCoding.makeDecoder()
        #expect(try decoder.decode(RoutineLastRunStatus.self, from: Data("\"completed\"".utf8)) == .completed)
        #expect(try decoder.decode(RoutineLastRunStatus.self, from: Data("\"failed\"".utf8)) == .failed)
        #expect(try decoder.decode(RoutineLastRunStatus.self, from: Data("\"skipped\"".utf8)) == .unknown("skipped"))
    }

    @Test("CronScheduleFormatter describes common schedules and falls back cleanly")
    func cronScheduleFormatter() {
        #expect(CronScheduleFormatter.describeCron("0 8 * * 1-5") == "Weekdays at 8:00 AM")
        #expect(CronScheduleFormatter.describeCron("0 9 * * 1") == "Mondays at 9:00 AM")
        #expect(CronScheduleFormatter.describeCron("30 18 * * *") == "Daily at 6:30 PM")
        #expect(CronScheduleFormatter.describeCron("*/15 * * * *") == "Every 15 minutes")
        #expect(CronScheduleFormatter.describeCron("0 */2 * * *") == "Every 2 hours")
        #expect(CronScheduleFormatter.describeCron("*/7 * * * *") == "*/7 * * * *")
        #expect(CronScheduleFormatter.describeCron("0 */5 * * *") == "0 */5 * * *")
        #expect(CronScheduleFormatter.describeCron("0 9 1 * *") == "0 9 1 * *")
        #expect(
            CronScheduleFormatter.describe(cron: "0 8 * * 1-5", timezone: "America/New_York")
                == "Weekdays at 8:00 AM (New York)"
        )
        #expect(
            CronScheduleFormatter.describe(cron: "0 8 * * 1-5", timezone: "Etc/GMT+5")
                == "Weekdays at 8:00 AM (Etc/GMT+5)"
        )
    }

    @Test("KorgiAPIClient list, pause, resume, and delete bot routines")
    func routineAPIClientEndpoints() async throws {
        let routineJSON = """
        {
          "id": "r-1",
          "botId": "bot-1",
          "chatId": "chat-1",
          "title": "Morning briefing",
          "instruction": "Summarize overnight updates.",
          "cron": "0 8 * * 1-5",
          "timezone": "UTC",
          "enabled": true,
          "nextRunAt": "2026-12-08T08:00:00Z",
          "lastRunAt": null,
          "lastRunStatus": null,
          "lastError": null,
          "createdAt": "2026-12-07T10:00:00Z",
          "updatedAt": "2026-12-07T10:00:00Z"
        }
        """
        let pausedJSON = routineJSON
            .replacingOccurrences(of: "\"enabled\": true", with: "\"enabled\": false")
            .replacingOccurrences(of: "\"nextRunAt\": \"2026-12-08T08:00:00Z\"", with: "\"nextRunAt\": null")

        let client = try makeClient { request in
            let url = request.url!
            let path = url.path
            let method = request.httpMethod ?? "GET"
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            if method == "GET" && path == "/api/v1/bots/bot-1/routines" {
                return (response, Data("[\(routineJSON)]".utf8))
            }
            if method == "POST" && path == "/api/v1/bots/bot-1/routines/r-1/pause" {
                return (response, Data(pausedJSON.utf8))
            }
            if method == "POST" && path == "/api/v1/bots/bot-1/routines/r-1/resume" {
                return (response, Data(routineJSON.utf8))
            }
            if method == "DELETE" && path == "/api/v1/bots/bot-1/routines/r-1" {
                return (response, Data("{\"ok\": true}".utf8))
            }
            Issue.record("Unexpected request: \(method) \(path)")
            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }

        let listed = try await client.listBotRoutines(botId: "bot-1")
        #expect(listed.count == 1)
        #expect(listed[0].id == "r-1")
        #expect(listed[0].enabled)

        let paused = try await client.pauseBotRoutine(botId: "bot-1", routineId: "r-1")
        #expect(!paused.enabled)
        #expect(paused.nextRunAt == nil)

        let resumed = try await client.resumeBotRoutine(botId: "bot-1", routineId: "r-1")
        #expect(resumed.enabled)
        #expect(resumed.nextRunAt != nil)

        let deleted = try await client.deleteBotRoutine(botId: "bot-1", routineId: "r-1")
        #expect(deleted.ok)
    }
}
