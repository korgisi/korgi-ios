import Foundation
import KorgiCore
import Testing

@Suite("SSE Parser, Stream Reducer & Markdown Parser Tests")
struct StreamingAndMarkdownTests {
    // MARK: - Client ID Generator

    @Test("ClientIDGenerator creates 21-char URL-safe unique NanoIDs")
    func clientIDGenerator() {
        let allowed = CharacterSet(charactersIn: "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_abcdefghijklmnopqrstuvwxyz-")
        var seen: Set<String> = []
        for _ in 0..<100 {
            let id = ClientIDGenerator.makeID()
            #expect(id.count == 21)
            #expect(id.unicodeScalars.allSatisfy { allowed.contains($0) })
            seen.insert(id)
        }
        #expect(seen.count == 100)
    }

    // MARK: - SSE Parser

    @Test("SSEByteParser handles multi-byte UTF-8 splits across chunks, heartbeats, CRLF, and [DONE]")
    func sseParserChunkedUTF8AndHeartbeats() throws {
        var parser = SSEByteParser()
        let rawPayload = """
        : heartbeat\r\n\r\n\
        : keepalive\n\n\
        data: {"type":"text-delta","id":"t1","delta":"Привет 🐶"}\n\n\
        event: custom\r\n\
        data: line1\r\n\
        data: line2\r\n\r\n\
        data: [DONE]\n\n
        """

        let allBytes = Array(rawPayload.utf8)
        var frames: [SSEFrame] = []

        // Feed 1 byte at a time to stress-test multi-byte UTF-8 boundary splitting
        for byte in allBytes {
            frames.append(contentsOf: parser.feed([byte]))
        }
        frames.append(contentsOf: parser.finish())

        #expect(frames.count == 3)
        #expect(frames[0].event == nil)
        #expect(frames[0].data == #"{"type":"text-delta","id":"t1","delta":"Привет 🐶"}"#)
        #expect(!frames[0].isDone)

        #expect(frames[1].event == "custom")
        #expect(frames[1].data == "line1\nline2")

        #expect(frames[2].isDone)
        #expect(frames[2].data == "[DONE]")

        let decoded = try StreamChunk.decode(from: frames[0].data)
        #expect(decoded == .textDelta(id: "t1", delta: "Привет 🐶"))
    }

    @Test("StreamChunk decodes all AI SDK chunk types and falls back cleanly on unknown types")
    func streamChunkDecoding() throws {
        #expect(try StreamChunk.decode(from: #"{"type":"start","messageId":"m-1"}"#) == .start(messageId: "m-1"))
        #expect(try StreamChunk.decode(from: #"{"type":"text-start","id":"t-1"}"#) == .textStart(id: "t-1"))
        #expect(try StreamChunk.decode(from: #"{"type":"text-delta","id":"t-1","delta":"Hello"}"#) == .textDelta(id: "t-1", delta: "Hello"))
        #expect(try StreamChunk.decode(from: #"{"type":"text-end","id":"t-1"}"#) == .textEnd(id: "t-1"))
        #expect(try StreamChunk.decode(from: #"{"type":"reasoning-start","id":"r-1"}"#) == .reasoningStart(id: "r-1"))
        #expect(try StreamChunk.decode(from: #"{"type":"reasoning-delta","id":"r-1","delta":"Thinking..."}"#) == .reasoningDelta(id: "r-1", delta: "Thinking..."))
        #expect(try StreamChunk.decode(from: #"{"type":"reasoning-end","id":"r-1"}"#) == .reasoningEnd(id: "r-1"))
        #expect(try StreamChunk.decode(from: #"{"type":"finish","finishReason":"stop"}"#) == .finish(finishReason: "stop"))
        #expect(try StreamChunk.decode(from: #"{"type":"error","errorText":"Insufficient OpenRouter credits"}"#) == .error(message: "Insufficient OpenRouter credits"))

        let future = try StreamChunk.decode(from: #"{"type":"future-v9-chunk","foo":123}"#)
        guard case .unknown(let type, let raw) = future else {
            Issue.record("Expected .unknown chunk")
            return
        }
        #expect(type == "future-v9-chunk")
        #expect(raw["foo"]?.intValue == 123)
    }

    // MARK: - Chat Stream Reducer

    @Test("ChatStreamReducer folds text, reasoning, tool calls, and data-* parts deterministically")
    func streamReducerEndToEnd() throws {
        var state = StreamingTurnState()

        let chunks: [String] = [
            #"{"type":"start","messageId":"asst-1"}"#,
            #"{"type":"data-run-status","data":{"runId":"run-1","status":"running"}}"#,
            #"{"type":"reasoning-start","id":"r1"}"#,
            #"{"type":"reasoning-delta","id":"r1","delta":"Checking "}"#,
            #"{"type":"reasoning-delta","id":"r1","delta":"weather."}"#,
            #"{"type":"reasoning-end","id":"r1"}"#,
            #"{"type":"tool-input-available","toolCallId":"tc-1","toolName":"web_search","input":{"query":"Ljubljana"}}"#,
            #"{"type":"tool-output-available","toolCallId":"tc-1","output":{"tempC":12}}"#,
            #"{"type":"data-compaction","data":{"status":"start"}}"#,
            #"{"type":"data-compaction","data":{"status":"end","summary":"Earlier chat"}}"#,
            #"{"type":"data-queued-message","id":"q-1","data":{"id":"q-1","messageId":"q-1","runId":"run-1","mode":"steer","status":"queued","parts":[{"type":"text","text":"Keep it brief"}]}}"#,
            #"{"type":"data-bot-call","id":"bc-1","data":{"botName":"Analyst","botAvatar":"📊","handoff":true}}"#,
            #"{"type":"data-todo","id":"todo:c1","data":{"items":[{"id":"td-1","content":"Summarize","status":"completed","priority":"high","position":0,"createdAt":"2026-12-03T10:00:00Z","updatedAt":"2026-12-03T10:01:00Z"}]}}"#,
            #"{"type":"text-start","id":"t1"}"#,
            #"{"type":"text-delta","id":"t1","delta":"It is "}"#,
            #"{"type":"text-delta","id":"t1","delta":"12°C."}"#,
            #"{"type":"text-end","id":"t1"}"#,
            #"{"type":"data-queued-message","id":"q-1","data":{"id":"q-1","messageId":"q-1","runId":"run-1","mode":"steer","status":"delivered"}}"#,
            #"{"type":"data-run-status","data":{"runId":"run-1","status":"completed","stopReason":"end_turn"}}"#,
            #"{"type":"finish","finishReason":"stop"}"#,
        ]

        for raw in chunks {
            let chunk = try StreamChunk.decode(from: raw)
            ChatStreamReducer.reduce(&state, chunk: chunk)
        }

        #expect(state.messageId == "asst-1")
        #expect(state.runId == "run-1")
        #expect(state.combinedReasoning == "Checking weather.")
        #expect(state.combinedText == "It is 12°C.")
        #expect(state.toolCalls.count == 1)
        #expect(state.toolCalls[0].toolName == "web_search")
        #expect(state.toolCalls[0].isCompleted)
        #expect(state.toolCalls[0].output?["tempC"]?.intValue == 12)
        #expect(!state.isCompacting)
        #expect(state.compactionNoticeVisible)
        #expect(state.queuedMessages.isEmpty) // removed on "delivered"
        #expect(state.todos.count == 1)
        #expect(state.todos[0].content == "Summarize")
        #expect(state.speakingBotName == "Analyst")
        #expect(state.speakingBotAvatar == "📊")
        #expect(state.runStatus == .completed)
        #expect(state.stopReason == "end_turn")
        #expect(state.isFinished)
    }

    @Test("ChatStreamReducer captures interrupted, waiting_input, and error states")
    func streamReducerSpecialRunStates() throws {
        var interrupted = StreamingTurnState()
        ChatStreamReducer.reduce(
            &interrupted,
            chunk: try StreamChunk.decode(from: #"{"type":"data-run-status","data":{"runId":"run-9","status":"interrupted","stopReason":"server_restart"}}"#)
        )
        #expect(interrupted.runStatus == .interrupted)
        #expect(interrupted.stopReason == "server_restart")

        var failed = StreamingTurnState()
        ChatStreamReducer.reduce(
            &failed,
            chunk: try StreamChunk.decode(from: #"{"type":"error","errorText":"OpenRouter key rejected (402)"}"#)
        )
        #expect(failed.runStatus == .failed)
        #expect(failed.errorMessage == "OpenRouter key rejected (402)")
    }

    @Test("ChatStreamReducer updates pendingFollowUps on data-follow-up created and cancelled events")
    func streamReducerFollowUpEvents() throws {
        var state = StreamingTurnState()

        ChatStreamReducer.reduce(
            &state,
            chunk: try StreamChunk.decode(
                from: #"{"type":"data-follow-up","id":"follow-up:fu-2","data":{"id":"follow-up:fu-2","action":"created","followUp":{"jobId":"fu-2","chatId":"chat-1","title":"Later check","scheduledFor":"2030-01-15T18:00:00Z","timezone":"UTC","createdAt":"2030-01-15T12:00:00Z"}}}"#
            )
        )
        ChatStreamReducer.reduce(
            &state,
            chunk: try StreamChunk.decode(
                from: #"{"type":"data-follow-up","id":"follow-up:fu-1","data":{"id":"follow-up:fu-1","action":"created","followUp":{"jobId":"fu-1","chatId":"chat-1","title":"Sooner check","scheduledFor":"2030-01-15T15:00:00Z","timezone":"UTC","createdAt":"2030-01-15T12:01:00Z"}}}"#
            )
        )

        #expect(state.hasReceivedFollowUpEvent)
        #expect(state.pendingFollowUps.map(\.jobId) == ["fu-1", "fu-2"])

        ChatStreamReducer.reduce(
            &state,
            chunk: try StreamChunk.decode(
                from: #"{"type":"data-follow-up","id":"follow-up:fu-1","data":{"id":"follow-up:fu-1","action":"cancelled","followUp":{"jobId":"fu-1","chatId":"chat-1"}}}"#
            )
        )

        #expect(state.pendingFollowUps.map(\.jobId) == ["fu-2"])
    }

    // MARK: - Markdown Block Parser

    @Test("MarkdownBlockParser parses headings, code blocks, tables, lists, blockquotes, and streaming fences")
    func markdownBlockParsing() {
        let md = """
        # Summary

        Here is a **bold** paragraph.

        - First item
        - Second item

        1. Step one
        2. Step two

        > Note: keep it simple.

        | Metric | Value |
        | --- | ---: |
        | Latency | 120ms |

        ```swift
        let x = 42
        ```

        ```python
        print("still streaming")
        """

        let blocks = MarkdownBlockParser.parse(md)
        #expect(blocks == [
            .heading(level: 1, text: "Summary"),
            .paragraph("Here is a **bold** paragraph."),
            .list([
                MarkdownListItem(marker: .bullet, indentLevel: 0, text: "First item"),
                MarkdownListItem(marker: .bullet, indentLevel: 0, text: "Second item"),
            ]),
            .list([
                MarkdownListItem(marker: .ordered(1), indentLevel: 0, text: "Step one"),
                MarkdownListItem(marker: .ordered(2), indentLevel: 0, text: "Step two"),
            ]),
            .blockquote("Note: keep it simple."),
            .table(headers: ["Metric", "Value"], rows: [["Latency", "120ms"]]),
            .codeBlock(language: "swift", code: "let x = 42", isComplete: true),
            .codeBlock(language: "python", code: #"print("still streaming")"#, isComplete: false),
        ])
    }

    @Test("MarkdownBlockParser preserves nested lists, loose list numbering, task checkboxes, continuations, and escaped table pipes")
    func markdownRichListsAndEscapedTables() {
        let md = """
        ## Meal Prep ##

        1. First step
           - Sub-bullet A
           - [x] Done sub-task
             - Deep note

        1. Second loose step with lazy number
           wrapped onto an indented continuation line
           - [ ] Pending check

        | Day | Plan \\| Notes |
        | --- | --- |
        | **Tue** | Eggs \\| Toast<br>Fruit |
        """

        let blocks = MarkdownBlockParser.parse(md)
        #expect(blocks == [
            .heading(level: 2, text: "Meal Prep"),
            .list([
                MarkdownListItem(marker: .ordered(1), indentLevel: 0, text: "First step"),
                MarkdownListItem(marker: .bullet, indentLevel: 1, text: "Sub-bullet A"),
                MarkdownListItem(marker: .task(isChecked: true), indentLevel: 1, text: "Done sub-task"),
                MarkdownListItem(marker: .bullet, indentLevel: 2, text: "Deep note"),
                MarkdownListItem(
                    marker: .ordered(2),
                    indentLevel: 0,
                    text: "Second loose step with lazy number\nwrapped onto an indented continuation line"
                ),
                MarkdownListItem(marker: .task(isChecked: false), indentLevel: 1, text: "Pending check"),
            ]),
            .table(
                headers: ["Day", "Plan | Notes"],
                rows: [["**Tue**", "Eggs | Toast<br>Fruit"]]
            ),
        ])

        // Mid-stream openers should not flash raw "#" or "-" paragraphs, while "#tag" remains a paragraph
        #expect(MarkdownBlockParser.parse("#") == [.heading(level: 1, text: "")])
        #expect(MarkdownBlockParser.parse("# ") == [.heading(level: 1, text: "")])
        #expect(MarkdownBlockParser.parse("#tag") == [.paragraph("#tag")])
        #expect(MarkdownBlockParser.parse("- ") == [.list([MarkdownListItem(marker: .bullet, indentLevel: 0, text: "")])])
        #expect(MarkdownBlockParser.parse("1. ") == [.list([MarkdownListItem(marker: .ordered(1), indentLevel: 0, text: "")])])

        // Wrapped Setext H1, task continuation lines, and closing table pipe escape parity
        let edgeMd = """
        Quarterly
        report
        ===

        - [x] Ship
          after review

        | Path | Regex | Literal |
        | --- | --- | --- |
        | C:\\\\| `\\\\d+` | Tail \\|
        """
        #expect(MarkdownBlockParser.parse(edgeMd) == [
            .heading(level: 1, text: "Quarterly\nreport"),
            .list([MarkdownListItem(marker: .task(isChecked: true), indentLevel: 0, text: "Ship\nafter review")]),
            .table(headers: ["Path", "Regex", "Literal"], rows: [["C:\\\\", "`\\\\d+`", "Tail |"]]),
        ])
    }

    // MARK: - Live Reasoning Preview

    @Test("LiveReasoningPreview extracts latest markdown heading and clean trailing clause")
    func liveReasoningPreviewExtraction() throws {
        var state = StreamingTurnState(runId: "run-think", runStatus: .running)

        ChatStreamReducer.reduce(&state, chunk: try StreamChunk.decode(from: #"{"type":"reasoning-start","id":"r1"}"#))
        ChatStreamReducer.reduce(
            &state,
            chunk: try StreamChunk.decode(
                from: #"{"type":"reasoning-delta","id":"r1","delta":"**Understanding the request**\nUser wants a summary.\n\n**Checking recent metrics**\nComparing **latency** across `openrouter` routes."}"#
            )
        )

        let preview = try #require(state.liveReasoningPreview)
        #expect(preview.headline == "Checking recent metrics")
        #expect(preview.snippet == "Comparing latency across openrouter routes.")
        #expect(preview.displayText == "Checking recent metrics — Comparing latency across openrouter routes.")

        // Plain prose without headings extracts clean latest clause
        let plain = try #require(
            LiveReasoningPreview.extract(
                from: "First I should review the inputs. Next I will verify the exact totals for Q4."
            )
        )
        #expect(plain.headline == nil)
        #expect(plain.snippet == "First I should review the inputs. Next I will verify the exact totals for Q4.")

        // Empty or JSON-only payloads (including fenced JSON) return nil
        #expect(LiveReasoningPreview.extract(from: "   \n  ") == nil)
        #expect(LiveReasoningPreview.extract(from: #"{"encrypted":"abc"}"#) == nil)
        #expect(LiveReasoningPreview.extract(from: "```json\n{\"encrypted\":\"abc\"}\n```") == nil)
        #expect(LiveReasoningPreview.extract(from: "```json\n{\"a\":1,\n\n\"b\":2}\n```") == nil)
        #expect(LiveReasoningPreview.extract(from: #"[1, 2, 3]"#) == nil)

        // Reasoning starting with a Markdown link is preserved (not mistaken for a JSON array)
        let linkLead = try #require(
            LiveReasoningPreview.extract(
                from: "[API docs](https://example.com) describe the response format."
            )
        )
        #expect(linkLead.headline == nil)
        #expect(linkLead.snippet == "API docs describe the response format.")

        // Issue reference `#158` without whitespace after `#` is NOT treated as an ATX heading
        let hashRef = try #require(
            LiveReasoningPreview.extract(from: "**Reviewing issues**\n#158 needs review.")
        )
        #expect(hashRef.headline == "Reviewing issues")
        #expect(hashRef.snippet == "#158 needs review.")

        // When a long earlier sentence precedes a short final sentence, keep the latest sentence
        let longEarlier = String(repeating: "Checking every single parameter in detail ", count: 5) + ". Done."
        let tailPreview = try #require(LiveReasoningPreview.extract(from: longEarlier, maxSnippetLength: 100))
        #expect(tailPreview.snippet == "Done.")
    }
}
