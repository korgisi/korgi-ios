import Foundation
import KorgiCore
import Testing

@Suite("OpenUI Parser, Form State & Syntax Highlighter Tests")
struct OpenUIAndHighlightingTests {
    @Test("OpenUIParser parses all v1 layout and display components")
    func parsesAllDisplayAndLayoutComponents() throws {
        let dsl = """
        # Metrics block
        // Header text
        t1 = Text("Quarterly **summary**", style="lead")
        b1 = Badge("Healthy", tone="success")
        c1 = Callout("Reminder", "EU region active", tone="info")
        kv = KeyValue([{ key: "Region", value: "eu-central" }, { key: "Latency", value: "18 ms" }])
        tbl = Table(["Service", "Uptime"], [["API", "99.98%"], ["Worker", "99.95%"]])
        s1 = Stat("MRR", "$42.8k", delta="+8.2%", trend="up")
        p1 = Progress("Budget", 64, max=100, tone="accent")
        steps = Steps([{ title: "Build", status: "done" }, { title: "Deploy", status: "current" }])
        bar = BarChart("Weekly Runs", [{ label: "Mon", value: 14 }, { label: "Tue", value: 22 }])
        line = LineChart("Latency", [{ label: "09:00", value: 42 }, { label: "10:00", value: 35 }])
        row = Row([s1, p1])
        card = Card("Overview", [t1, b1, row, bar, line], subtitle="Live", badge="v1")
        details = Details("Breakdown", [c1, kv, tbl, steps], open=true)
        tabs = Tabs([{ label: "Summary", content: card }, { label: "Raw", content: details }])
        root = Stack([tabs])
        """

        let doc = try OpenUIParser.parse(dsl)
        #expect(!doc.isInteractive)
        guard case .stack(let rootChildren, _) = doc.root,
              rootChildren.count == 1,
              case .tabs(let tabItems) = rootChildren[0]
        else {
            Issue.record("Expected Stack -> Tabs root")
            return
        }
        #expect(tabItems.count == 2)
        #expect(tabItems[0].label == "Summary")
        #expect(tabItems[1].label == "Raw")
    }

    @Test("OpenUIParser & OpenUIFormDraft handle interactive controls, answers, and reload snapshots")
    func interactiveFormDraftAndAnswerSnapshot() throws {
        let dsl = """
        tier = Choice("tier", "Plan Tier", ["Starter", "Pro", "Enterprise"], multiple=false, default="Pro")
        addons = Choice("addons", "Add-ons", [{ label: "SSO", value: "sso" }, { label: "Audit Logs", value: "audit" }], multiple=true)
        seats = Slider("seats", "Team Seats", 1, 100, step=1, default=12, unit="seats")
        launch = DateInput("launch_date", "Launch Date", mode="date", default="2026-12-20")
        slug = Input("slug", "Workspace Slug", placeholder="korgi-prod")
        submit = Button("Provision", value="provision", tone="primary")
        root = Stack([tier, addons, seats, launch, slug, submit])
        """

        let doc = try OpenUIParser.parse(dsl)
        #expect(doc.isInteractive)
        #expect(doc.hasExplicitButtons)

        var draft = OpenUIFormDraft.seeded(from: doc)
        #expect(draft.isChoiceSelected(fieldId: "tier", value: "Pro"))
        #expect(draft.sliderValues["seats"] == 12)

        draft.toggleChoice(fieldId: "addons", value: "sso", multiple: true)
        draft.toggleChoice(fieldId: "addons", value: "audit", multiple: true)
        draft.sliderValues["seats"] = 25
        draft.textValues["slug"] = "  korgi-eu  "
        draft.note = "  Prefer Frankfurt  "

        let answerJSON = draft.buildAnswerJSON(
            for: doc,
            buttonLabel: "Provision",
            buttonValue: "provision"
        )
        guard let dict = answerJSON.objectValue else {
            Issue.record("Expected object answer JSON")
            return
        }
        #expect(dict["button"]?.stringValue == "Provision")
        #expect(dict["value"]?.stringValue == "provision")
        #expect(dict["note"]?.stringValue == "Prefer Frankfurt")
        #expect(dict["values"]?["tier"]?.stringValue == "Pro")
        #expect(dict["values"]?["seats"]?.intValue == 25)
        #expect(dict["values"]?["slug"]?.stringValue == "korgi-eu")
        #expect(dict["values"]?["launch_date"]?.stringValue == "2026-12-20")

        let snapshot = try #require(OpenUIAnswerSnapshot.from(answerDict: dict))
        let summaries = snapshot.summaries(for: doc)
        #expect(summaries.contains { $0.label == "Action" && $0.displayValue == "Provision" })
        #expect(summaries.contains { $0.label == "Plan Tier" && $0.displayValue == "Pro" })
        #expect(summaries.contains { $0.label == "Add-ons" && $0.displayValue == "SSO, Audit Logs" })
        #expect(summaries.contains { $0.label == "Team Seats" && $0.displayValue == "25 seats" })
        #expect(summaries.contains { $0.label == "Workspace Slug" && $0.displayValue == "korgi-eu" })
        #expect(summaries.contains { $0.label == "Note" && $0.displayValue == "Prefer Frankfurt" })
    }

    @Test("OpenUIParser rejects unknown components, undefined references, and cycles")
    func parserRejectsMalformedPrograms() {
        #expect(throws: OpenUIParseError.self) {
            _ = try OpenUIParser.parse("root = UnknownWidget(\"x\")")
        }
        #expect(throws: OpenUIParseError.self) {
            _ = try OpenUIParser.parse("root = Stack([missing])")
        }
        #expect(throws: OpenUIParseError.self) {
            _ = try OpenUIParser.parse("a = Stack([b])\nb = Stack([a])\nroot = Stack([a])")
        }
        // Single-child unbracketed cycle
        #expect(throws: OpenUIParseError.self) {
            _ = try OpenUIParser.parse("a = Stack(a)\nroot = Stack(a)")
        }
        // Exponential diamond DAG bounded by expansion budget
        var diamond = ["n0 = Text(\"leaf\")"]
        for idx in 1...15 {
            diamond.append("n\(idx) = Stack([n\(idx - 1), n\(idx - 1)])")
        }
        diamond.append("root = Stack([n15])")
        #expect(throws: OpenUIParseError.self) {
            _ = try OpenUIParser.parse(diamond.joined(separator: "\n"))
        }
    }

    @Test("OpenUIParser handles large numbers, duplicate choice options, fine slider steps, submit=false, and longer closing fences safely")
    func edgeCasesAndSanitizerRedaction() throws {
        // Large integer literal exceeding Int64.max must format without trapping
        let bigDoc = try OpenUIParser.parse("root = Text(100000000000000000000)")
        if case .text(let content, _) = bigDoc.root {
            #expect(!content.isEmpty)
        } else {
            Issue.record("Expected Text element")
        }

        // Duplicate Choice values + fine-grained Slider + submit=false Button + 4-backtick closer
        let dsl = """
        ```openui-lang
        c = Choice("dup", "Pick", ["A", "A", "B"], default="A")
        s = Slider("fine", "Ratio", 0, 1, step=0.0001, default=0.0004)
        cancel = Button("Reset", value="reset", tone="secondary", submit=false)
        root = Stack([c, s, cancel])
        ````
        """
        let doc = try OpenUIParser.parse(dsl)
        #expect(doc.hasExplicitButtons)
        #expect(!doc.hasExplicitSubmitButtons)

        let draft = OpenUIFormDraft.seeded(from: doc)
        let answer = draft.buildAnswerJSON(for: doc)
        let values = try #require(answer.objectValue?["values"]?.objectValue)
        #expect(values["fine"]?.doubleValue == 0.0004)

        let snapshot = try #require(OpenUIAnswerSnapshot.from(answerDict: answer.objectValue))
        let summaries = snapshot.summaries(for: doc)
        #expect(summaries.contains { $0.label == "Pick" && $0.displayValue == "A" })
        #expect(summaries.contains { $0.label == "Ratio" && $0.displayValue == "0.0004" })

        // MarkdownBlockParser also recognizes a 4-backtick closer for a 3-backtick opener
        let blocks = MarkdownBlockParser.parse("```mermaid\ngraph TD\nA-->B\n````")
        #expect(blocks == [.codeBlock(language: "mermaid", code: "graph TD\nA-->B", isComplete: true)])

        // SignedURLSanitizer strips embedded signed URLs from answer text while keeping prose & unsigned links
        let req = PendingRunRequest(
            id: "r1",
            runId: "run1",
            kind: .question,
            status: .answered,
            toolCallId: "tc1",
            toolName: "ui_prompt",
            payload: ["prompt": .string("Check")],
            answer: [
                "values": .object([
                    "details": .string("See https://bucket.s3.amazonaws.com/uploads/k1?X-Amz-Signature=secret123 and https://korgi.si/docs."),
                ]),
                "note": .string("Ref https://storage.example/f?signature=abc&expires=999!"),
            ],
            createdAt: Date(timeIntervalSince1970: 1_796_400_000)
        )
        let sanitized = SignedURLSanitizer.sanitize(req)
        let encoded = String(data: try KorgiCoding.makeEncoder().encode(sanitized), encoding: .utf8) ?? ""
        #expect(!encoded.contains("X-Amz-Signature"))
        #expect(!encoded.contains("secret123"))
        #expect(!encoded.contains("signature=abc"))
        #expect(encoded.contains("https://korgi.si/docs.") || encoded.contains("https:\\/\\/korgi.si\\/docs."))

        let scheduledFor = Date(timeIntervalSince1970: 1_893_456_000)
        let createdAt = Date(timeIntervalSince1970: 1_796_400_000)
        let followUp = PendingFollowUp(
            jobId: "fu-sanitize-1",
            chatId: "chat-1",
            title: "Check https://bucket.s3.amazonaws.com/uploads/f.pdf?X-Amz-Signature=secret999 and https://korgi.si/status",
            scheduledFor: scheduledFor,
            timezone: "UTC",
            createdAt: createdAt
        )
        let sanitizedFollowUp = SignedURLSanitizer.sanitize(followUp)
        #expect(sanitizedFollowUp.jobId == "fu-sanitize-1")
        #expect(sanitizedFollowUp.chatId == "chat-1")
        #expect(sanitizedFollowUp.scheduledFor == scheduledFor)
        #expect(sanitizedFollowUp.timezone == "UTC")
        #expect(sanitizedFollowUp.createdAt == createdAt)
        #expect(!sanitizedFollowUp.title.contains("X-Amz-Signature"))
        #expect(!sanitizedFollowUp.title.contains("secret999"))
        #expect(sanitizedFollowUp.title.contains("https://korgi.si/status"))
    }

    @Test("SyntaxHighlighter preserves exact source text across languages and incomplete streaming fences")
    func syntaxHighlighterRoundTripsAndClassifiesTokens() {
        let samples: [(lang: String?, code: String)] = [
            ("swift", "@MainActor\npublic struct Counter: Sendable {\n    let count: Int = 42 // inline\n    func greet() -> String { \"Hello \\\"world\" }\n}"),
            ("python", "# note\n@dataclass\ndef compute(items: list[str]) -> int:\n    return len(items) + 0x10"),
            ("typescript", "export async function load(url: string): Promise<number> {\n  const tag = `item-${url}`;\n  return 3.14;\n}"),
            ("json", "{\n  \"name\": \"korgi\",\n  \"enabled\": true,\n  \"port\": 8080\n}"),
            ("yaml", "id: demo\ntags: [critical]\n# trailing comment"),
            ("html", "<!-- header --><div class=\"card\" data-id='1'>Hello</div>"),
            ("css", "@media (min-width: 600px) { .card { color: #e86443; padding: 12px; } }"),
            ("sql", "-- fetch active\nSELECT id, count(*) FROM chat_run WHERE status = 'running';"),
            ("bash", "export PORT=8080\ncurl -s \"$SERVER_URL/healthz\""),
            ("swift", "let unclosed = \"streaming token without end quote"),
        ]

        for sample in samples {
            let tokens = SyntaxHighlighter.tokenize(code: sample.code, language: sample.lang)
            let reconstructed = tokens.map(\.text).joined()
            #expect(reconstructed == sample.code)
            #expect(!tokens.isEmpty)
        }

        let swiftTokens = SyntaxHighlighter.tokenize(
            code: "public func add(x: Int) -> Int { return x + 1 }",
            language: "swift"
        )
        #expect(swiftTokens.contains { $0.kind == .keyword && $0.text == "func" })
        #expect(swiftTokens.contains { $0.kind == .function && $0.text == "add" })
        #expect(swiftTokens.contains { $0.kind == .type && $0.text == "Int" })
        #expect(swiftTokens.contains { $0.kind == .number && $0.text == "1" })
    }

    @Test("OpenUIAnswerSnapshot preserves fine-grained 7- and 8-decimal slider step precision")
    func sliderFineStepPrecisionPreservedInSnapshotSummaries() throws {
        let source = """
        root = Stack([ratio, micro])
        ratio = Slider("x", "Ratio", 0, 1, step=0.0000001, default=0.0000004)
        micro = Slider("y", "Micro", 0, 1, step=0.00000001, default=0.00000005, unit="mm")
        """
        let doc = try OpenUIParser.parse(source)
        let draft = OpenUIFormDraft.seeded(from: doc)
        let answerJSON = draft.buildAnswerJSON(for: doc, buttonLabel: "Apply", buttonValue: "apply")
        let snapshot = try #require(OpenUIAnswerSnapshot.from(answerDict: answerJSON.objectValue))
        let summaries = snapshot.summaries(for: doc)

        let ratioSummary = try #require(summaries.first(where: { $0.fieldId == "x" }))
        #expect(ratioSummary.displayValue == "0.0000004")

        let microSummary = try #require(summaries.first(where: { $0.fieldId == "y" }))
        #expect(microSummary.displayValue == "0.00000005 mm")
    }

    @Test("OpenUIParser.parseStreaming renders progressively without dropping to nil across character-by-character top-down, bottom-up, and inline streams")
    func parseStreamingMonotonicAcrossEveryCharacterBoundary() throws {
        let topDown = """
        root = Stack([summary, schedule, chart])
        summary = Card("Basket Summary", [Stat("Estimated Total", "£158", delta="-4.2%", trend="down")])
        schedule = Table(["Day", "Breakfast"], [["**Tue**", "Scrambled eggs"], ["**Wed**", "Porridge"]])
        chart = BarChart("Protein (g)", [{ label: "Tue", value: 142.5 }, { label: "Wed", value: 138 }])
        """

        let bottomUp = """
        s1 = Stat("Estimated Total", "£158", delta="+3.5%", trend="up")
        c1 = Card("Overview", [s1], subtitle="Verified")
        t1 = Table(["Day", "Dinner"], [["**Tue**", "Salmon traybake"], ["**Wed**", "Turkey chilli"]])
        root = Stack([c1, t1])
        """

        let inlineNested = """
        root = Stack([
          Card("Highlights", [
            Callout("Tip", "Batch-cook Sunday's mince\\", save 25m", tone="tip"),
            KeyValue([{ key: "Adults", value: "2" }, { key: "Children", value: "2" }])
          ]),
          Table(["Item", "Qty"], [["Salmon", "900g"], ["Oats", "1.5kg"]])
        ])
        """

        for program in [topDown, bottomUp, inlineNested] {
            var sawFirstRenderable = false
            var midStreamRenderedSnapshots = 0

            for length in 1...program.count {
                let endIdx = program.index(program.startIndex, offsetBy: length)
                let prefix = String(program[..<endIdx])
                let streamed = OpenUIParser.parseStreaming(prefix)

                if streamed != nil {
                    if sawFirstRenderable && length < program.count {
                        midStreamRenderedSnapshots += 1
                    }
                    sawFirstRenderable = true
                } else if sawFirstRenderable {
                    Issue.record("parseStreaming regressed to nil at prefix length \(length): \(prefix)")
                    return
                }
            }

            #expect(sawFirstRenderable)
            #expect(midStreamRenderedSnapshots > 20)
            let finalStrict = try OpenUIParser.parse(program)
            let finalStreamed = try #require(OpenUIParser.parseStreaming(program))
            #expect(finalStreamed == finalStrict)
        }

        // Tabs retain original descriptor index when an earlier tab's reference has not yet streamed
        let partialTabs = """
        b = Text("Ready B")
        c = Text("Ready C")
        root = Tabs([{ label: "A", content: a }, { label: "B", content: b }, { label: "C", content: c }])
        """
        let streamedTabs = try #require(OpenUIParser.parseStreaming(partialTabs))
        if case .tabs(let items) = streamedTabs.root {
            #expect(items.map(\.index) == [1, 2])
            #expect(items.map(\.label) == ["B", "C"])
        } else {
            Issue.record("Expected Tabs root")
        }

        // Childless containers with visible titles/headers remain visible during bottom-up streaming
        let bottomUpTitledCard = """
        a = Card("Summary Header")
        b = Text("Ready detail")
        """
        let streamedTitled = try #require(OpenUIParser.parseStreaming(bottomUpTitledCard))
        #expect(
            streamedTitled.root == .stack(
                children: [
                    .card(title: "Summary Header", subtitle: nil, badge: nil, children: []),
                    .text(content: "Ready detail", style: .body),
                ],
                spacing: nil
            )
        )

        // Distinguish incomplete streaming syntax from hard parser limit rejections
        #expect(OpenUIParser.parseStreamingOutcome("root = Text(") == .incomplete)
        let oversized = "root = Text(\"" + String(repeating: "x", count: OpenUIParser.maxSourceUTF8Bytes + 16) + "\""
        #expect(OpenUIParser.parseStreamingOutcome(oversized) == .rejected)

        // Single-root 32-deep chain renders without counting an absent synthetic Stack wrapper,
        // while adding a second top-level sibling (requiring a synthetic Stack wrapper -> depth 33) rejects.
        var chainLines = ["n0 = Text(\"leaf\")"]
        for idx in 1..<OpenUIParser.maxNestingDepth {
            chainLines.append("n\(idx) = Stack([n\(idx - 1)])")
        }
        let maxDepthSingleRoot = chainLines.joined(separator: "\n")
        let strictSingleRoot = try OpenUIParser.parse(maxDepthSingleRoot)
        #expect(OpenUIParser.parseStreamingOutcome(maxDepthSingleRoot) == .document(strictSingleRoot))
        let wrappedOverDepth = maxDepthSingleRoot + "\nextra = Text(\"sibling\")"
        #expect(OpenUIParser.parseStreamingOutcome(wrappedOverDepth) == .rejected)
    }
}
