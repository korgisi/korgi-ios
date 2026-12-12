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
}
