import KorgiCore
import SwiftUI

/// Sheet to add a new remote MCP server (from the catalog or a custom URL) or edit an existing one.
/// Secret header values use write-only secure text entry; existing server headers display masked previews.
struct McpServerEditorSheet: View {
    enum Mode {
        case create(initialPreset: McpServerPreset?)
        case createFromCatalog(McpCatalogServer)
        case edit(McpServerResponse)

        var isEditing: Bool {
            if case .edit = self { return true }
            return false
        }

        var catalogServer: McpCatalogServer? {
            if case .createFromCatalog(let server) = self { return server }
            return nil
        }
    }

    let mode: Mode
    let supportsApprovalPolicy: Bool
    let onCreate: (CreateMcpServerRequest) async throws -> Void
    let onUpdate: (String, UpdateMcpServerRequest) async throws -> Void
    let onProbe: ((String) async throws -> McpProbeResponse)?

    private let originalUnknownAuthType: McpAuthType?
    private let urlTemplate: String?
    private let urlVariableNames: [String]
    private let urlVariableSpecs: [String: McpCatalogUrlVariable]

    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var url: String = ""
    @State private var urlVariableValues: [String: String] = [:]
    @State private var authType: McpAuthType = .none
    @State private var approvalPolicy: McpApprovalPolicy = .auto
    @State private var enabled: Bool = true
    @State private var headerRows: [McpHeaderDraftRow] = []
    @State private var isSaving: Bool = false
    @State private var isProbing: Bool = false
    @State private var probeInputGeneration: Int = 0
    @State private var isApplyingProbeResult: Bool = false
    @State private var probeBanner: McpBannerMessage?
    @State private var errorMessage: String?

    init(
        mode: Mode,
        supportsApprovalPolicy: Bool = true,
        onCreate: @escaping (CreateMcpServerRequest) async throws -> Void,
        onUpdate: @escaping (String, UpdateMcpServerRequest) async throws -> Void,
        onProbe: ((String) async throws -> McpProbeResponse)? = nil
    ) {
        self.mode = mode
        self.supportsApprovalPolicy = supportsApprovalPolicy
        self.onCreate = onCreate
        self.onUpdate = onUpdate
        self.onProbe = onProbe

        switch mode {
        case .create(let preset):
            self.originalUnknownAuthType = nil
            self.urlTemplate = nil
            self.urlVariableNames = []
            self.urlVariableSpecs = [:]
            if let preset {
                self._name = State(initialValue: preset.name)
                self._url = State(initialValue: preset.url)
                self._authType = State(initialValue: preset.authType)
                self._enabled = State(initialValue: true)
                let rows = preset.headerTemplates.map(McpHeaderDraftRow.fromTemplate)
                self._headerRows = State(initialValue: rows.isEmpty && preset.authType == .headers ? [McpHeaderDraftRow()] : rows)
            } else {
                self._name = State(initialValue: "")
                self._url = State(initialValue: "")
                self._authType = State(initialValue: .none)
                self._enabled = State(initialValue: true)
                self._headerRows = State(initialValue: [])
            }
        case .createFromCatalog(let catalogServer):
            self.originalUnknownAuthType = nil
            let varNames = McpCatalogUrlTemplate.extractVariableNames(from: catalogServer.url)
            self.urlTemplate = varNames.isEmpty ? nil : catalogServer.url
            self.urlVariableNames = varNames
            self.urlVariableSpecs = catalogServer.urlVariables
            var initialValues: [String: String] = [:]
            for varName in varNames {
                if let defaultValue = catalogServer.urlVariables[varName]?.defaultValue {
                    initialValues[varName] = defaultValue
                } else if let firstChoice = catalogServer.urlVariables[varName]?.choices.first {
                    initialValues[varName] = firstChoice
                } else {
                    initialValues[varName] = ""
                }
            }
            self._urlVariableValues = State(initialValue: initialValues)
            self._name = State(initialValue: catalogServer.name)
            self._url = State(
                initialValue: varNames.isEmpty
                    ? catalogServer.url
                    : McpCatalogUrlTemplate.resolve(template: catalogServer.url, values: initialValues)
            )
            self._authType = State(initialValue: catalogServer.authType)
            self._enabled = State(initialValue: true)
            let rows = catalogServer.headers.map(McpHeaderDraftRow.fromCatalogTemplate)
            self._headerRows = State(initialValue: rows.isEmpty && catalogServer.authType == .headers ? [McpHeaderDraftRow()] : rows)
        case .edit(let server):
            if case .unknown = server.authType {
                self.originalUnknownAuthType = server.authType
            } else {
                self.originalUnknownAuthType = nil
            }
            self.urlTemplate = nil
            self.urlVariableNames = []
            self.urlVariableSpecs = [:]
            self._name = State(initialValue: server.name)
            self._url = State(initialValue: server.url)
            self._authType = State(initialValue: server.authType)
            self._approvalPolicy = State(initialValue: server.approvalPolicy)
            self._enabled = State(initialValue: server.enabled)
            let existingRows = server.headers.keys.sorted().map { key in
                McpHeaderDraftRow.existing(key: key, maskedPreview: server.headers[key] ?? "")
            }
            self._headerRows = State(initialValue: existingRows)
        }
    }

    private var titleText: String {
        mode.isEditing
            ? NSLocalizedString("settings.mcp.editor.edit_title", comment: "")
            : NSLocalizedString("settings.mcp.editor.add_title", comment: "")
    }

    private var inlineURLWarning: String? {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !McpCatalogUrlTemplate.extractVariableNames(from: trimmed).isEmpty {
            return NSLocalizedString("settings.mcp.editor.url_variables_pending", comment: "")
        }
        switch McpServerValidator.validateRemoteURL(trimmed) {
        case .success:
            return nil
        case .failure(let error):
            return Self.validationMessage(for: error)
        }
    }

    private var canProbeURL: Bool {
        guard onProbe != nil, !isProbing, !isSaving else { return false }
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              McpCatalogUrlTemplate.extractVariableNames(from: trimmed).isEmpty
        else { return false }
        if case .success = McpServerValidator.validateRemoteURL(trimmed) {
            return true
        }
        return false
    }

    private var canSubmit: Bool {
        !isSaving
            && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let errorMessage {
                        SettingsStatusBanner(message: errorMessage, tone: .error)
                    }

                    if let catalogServer = mode.catalogServer, !catalogServer.description.isEmpty {
                        SettingsStatusBanner(message: catalogServer.description, tone: .info)
                    }

                    if !urlVariableNames.isEmpty {
                        urlVariablesSection
                    }

                    connectionFieldsSection

                    if let probeBanner {
                        SettingsStatusBanner(
                            message: probeBanner.text,
                            tone: probeBanner.tone == .error ? .error : (probeBanner.tone == .success ? .success : .info)
                        )
                    }

                    authenticationSection

                    if supportsApprovalPolicy {
                        approvalPolicySection
                    }

                    if authType == .headers {
                        headersEditorSection
                    } else if authType == .oauth {
                        SettingsStatusBanner(
                            message: NSLocalizedString("settings.mcp.editor.oauth_hint", comment: ""),
                            tone: .info
                        )
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(KorgiSunbeamBackground())
            .navigationTitle(titleText)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(NSLocalizedString("common.cancel", comment: "")) {
                        dismiss()
                    }
                    .disabled(isSaving)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text(
                                mode.isEditing
                                    ? NSLocalizedString("sidebar.rename.save", comment: "")
                                    : NSLocalizedString("settings.mcp.editor.add_button", comment: "")
                            )
                            .fontWeight(.semibold)
                        }
                    }
                    .disabled(!canSubmit)
                }
            }
        }
        .presentationCornerRadius(28)
        .onChange(of: url) { _, _ in
            probeInputGeneration += 1
            probeBanner = nil
        }
        .onChange(of: authType) { _, newType in
            if !isApplyingProbeResult {
                probeInputGeneration += 1
                probeBanner = nil
            }
            if newType == .headers && headerRows.isEmpty {
                headerRows.append(McpHeaderDraftRow())
            }
        }
    }

    // MARK: - URL Template Variables

    private var urlVariablesSection: some View {
        SettingsSectionCard(
            title: NSLocalizedString("settings.mcp.editor.url_variables_title", comment: ""),
            footer: NSLocalizedString("settings.mcp.editor.url_variables_footer", comment: "")
        ) {
            ForEach(Array(urlVariableNames.enumerated()), id: \.element) { index, varName in
                let spec = urlVariableSpecs[varName]
                VStack(alignment: .leading, spacing: 4) {
                    Text(varName)
                        .font(.caption.monospaced().weight(.semibold))
                        .foregroundStyle(KorgiTheme.textMuted)

                    if let desc = spec?.description, !desc.isEmpty {
                        Text(desc)
                            .font(.caption2)
                            .foregroundStyle(KorgiTheme.textSecondary)
                    }

                    if let choices = spec?.choices, !choices.isEmpty {
                        Picker(varName, selection: bindingForUrlVariable(varName)) {
                            ForEach(choices, id: \.self) { choice in
                                Text(choice).tag(choice)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.top, 2)
                    } else {
                        TextField(
                            "",
                            text: bindingForUrlVariable(varName),
                            prompt: Text(spec?.defaultValue ?? varName)
                                .foregroundStyle(KorgiTheme.textMuted)
                        )
                        .font(.subheadline.monospaced())
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                if index < urlVariableNames.count - 1 {
                    Divider().padding(.leading, 16)
                }
            }
        }
    }

    private func bindingForUrlVariable(_ varName: String) -> Binding<String> {
        Binding(
            get: { urlVariableValues[varName] ?? "" },
            set: { newValue in
                urlVariableValues[varName] = newValue
                if let urlTemplate {
                    url = McpCatalogUrlTemplate.resolve(template: urlTemplate, values: urlVariableValues)
                }
            }
        )
    }

    // MARK: - Connection Section

    private var connectionFieldsSection: some View {
        SettingsSectionCard(
            title: NSLocalizedString("settings.mcp.detail.section.connection", comment: ""),
            footer: inlineURLWarning
        ) {
            VStack(alignment: .leading, spacing: 4) {
                Text(NSLocalizedString("settings.mcp.editor.name_label", comment: ""))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(KorgiTheme.textMuted)
                TextField(
                    "",
                    text: $name,
                    prompt: Text(NSLocalizedString("settings.mcp.editor.name_placeholder", comment: ""))
                        .foregroundStyle(KorgiTheme.textMuted)
                )
                .font(.body)
                .foregroundStyle(KorgiTheme.textPrimary)
                .textInputAutocapitalization(.words)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider().padding(.leading, 16)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(NSLocalizedString("settings.mcp.editor.url_label", comment: ""))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(KorgiTheme.textMuted)
                    Spacer()
                    if onProbe != nil {
                        Button {
                            Task { await runProbe() }
                        } label: {
                            HStack(spacing: 4) {
                                if isProbing {
                                    ProgressView()
                                        .controlSize(.mini)
                                } else {
                                    Image(systemName: "wand.and.stars")
                                        .font(.caption2.weight(.semibold))
                                }
                                Text(NSLocalizedString("settings.mcp.probe.action", comment: ""))
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(canProbeURL ? KorgiTheme.primary : KorgiTheme.textMuted)
                        }
                        .buttonStyle(.plain)
                        .disabled(!canProbeURL)
                    }
                }
                TextField(
                    "",
                    text: $url,
                    prompt: Text("https://mcp.example.com/mcp")
                        .foregroundStyle(KorgiTheme.textMuted)
                )
                .font(.subheadline.monospaced())
                .foregroundStyle(KorgiTheme.textPrimary)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider().padding(.leading, 16)

            HStack {
                Text(NSLocalizedString("settings.mcp.editor.transport_label", comment: ""))
                    .font(.body)
                    .foregroundStyle(KorgiTheme.textPrimary)
                Spacer()
                Text(NSLocalizedString("settings.mcp.transport.streamable_http", comment: ""))
                    .font(.caption.monospaced())
                    .foregroundStyle(KorgiTheme.textMuted)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(KorgiTheme.surfaceSubtle, in: Capsule())
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider().padding(.leading, 16)

            Toggle(isOn: $enabled) {
                Text(NSLocalizedString("settings.mcp.detail.enabled", comment: ""))
                    .font(.body)
                    .foregroundStyle(KorgiTheme.textPrimary)
            }
            .tint(KorgiTheme.primary)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    // MARK: - Authentication Section

    private var authenticationSection: some View {
        SettingsSectionCard(title: NSLocalizedString("settings.mcp.editor.auth_section", comment: "")) {
            VStack(alignment: .leading, spacing: 10) {
                Picker("", selection: $authType) {
                    Text(NSLocalizedString("settings.mcp.auth_type.none", comment: "")).tag(McpAuthType.none)
                    Text(NSLocalizedString("settings.mcp.auth_type.headers", comment: "")).tag(McpAuthType.headers)
                    Text(NSLocalizedString("settings.mcp.auth_type.oauth", comment: "")).tag(McpAuthType.oauth)
                    if let originalUnknownAuthType, case .unknown(let raw) = originalUnknownAuthType {
                        Text(raw).tag(originalUnknownAuthType)
                    }
                }
                .pickerStyle(.segmented)
            }
            .padding(14)
        }
    }

    private var activeHeaderRowCount: Int {
        headerRows.count(where: { !$0.isMarkedForRemoval })
    }

    // MARK: - Write-Only Headers Editor

    private var headersEditorSection: some View {
        SettingsSectionCard(
            title: NSLocalizedString("settings.mcp.detail.section.headers", comment: ""),
            footer: NSLocalizedString("settings.mcp.headers.write_only_footer", comment: "")
        ) {
            ForEach(Array($headerRows.enumerated()), id: \.element.id) { index, $row in
                headerRowEditor(row: $row)
                if index < headerRows.count - 1 {
                    Divider().padding(.leading, 16)
                }
            }

            if !headerRows.isEmpty {
                Divider().padding(.leading, 16)
            }

            Button {
                headerRows.append(McpHeaderDraftRow())
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "plus.circle.fill")
                        .font(.subheadline)
                    Text(NSLocalizedString("settings.mcp.headers.add_row", comment: ""))
                        .font(.subheadline.weight(.medium))
                    Spacer()
                }
                .foregroundStyle(KorgiTheme.primary)
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(activeHeaderRowCount >= McpServerLimits.maxHeaderCount)
        }
    }

    @ViewBuilder
    private func headerRowEditor(row: Binding<McpHeaderDraftRow>) -> some View {
        let current = row.wrappedValue
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if current.isExisting {
                    Text(current.key)
                        .font(.subheadline.monospaced().weight(.semibold))
                        .foregroundStyle(current.isMarkedForRemoval ? KorgiTheme.textMuted : KorgiTheme.textPrimary)
                        .strikethrough(current.isMarkedForRemoval)
                        .lineLimit(1)

                    Spacer()

                    if let preview = current.existingMaskedPreview, !current.isMarkedForRemoval {
                        Text(preview)
                            .font(.caption2.monospaced())
                            .foregroundStyle(KorgiTheme.textMuted)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }

                    Button {
                        row.wrappedValue.isMarkedForRemoval.toggle()
                        if row.wrappedValue.isMarkedForRemoval {
                            row.wrappedValue.value = ""
                        }
                    } label: {
                        Text(
                            current.isMarkedForRemoval
                                ? NSLocalizedString("settings.mcp.headers.undo_remove", comment: "")
                                : NSLocalizedString("sidebar.action.delete", comment: "")
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(current.isMarkedForRemoval ? KorgiTheme.primary : .red)
                    }
                    .buttonStyle(.plain)
                } else {
                    TextField(
                        "",
                        text: row.key,
                        prompt: Text(NSLocalizedString("settings.mcp.headers.key_placeholder", comment: ""))
                            .foregroundStyle(KorgiTheme.textMuted)
                    )
                    .font(.subheadline.monospaced())
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)

                    Button(role: .destructive) {
                        headerRows.removeAll { $0.id == current.id }
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.red.opacity(0.85))
                            .frame(minWidth: 32, minHeight: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(NSLocalizedString("sidebar.action.delete", comment: ""))
                }
            }

            if !current.isMarkedForRemoval {
                if let desc = current.fieldDescription, !desc.isEmpty {
                    Text(desc)
                        .font(.caption2)
                        .foregroundStyle(KorgiTheme.textMuted)
                }

                let promptText = Text(
                    current.isExisting
                        ? NSLocalizedString("settings.mcp.headers.replace_placeholder", comment: "")
                        : (current.valuePlaceholder ?? NSLocalizedString("settings.mcp.headers.value_placeholder", comment: ""))
                )
                .foregroundStyle(KorgiTheme.textMuted)

                Group {
                    if current.isSecret || current.isExisting {
                        SecureField("", text: row.value, prompt: promptText)
                    } else {
                        TextField("", text: row.value, prompt: promptText)
                    }
                }
                .font(.subheadline.monospaced())
                .foregroundStyle(KorgiTheme.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: - Auth Probe

    private func runProbe() async {
        guard let onProbe, canProbeURL else { return }
        let trimmedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let startGeneration = probeInputGeneration
        isProbing = true
        probeBanner = nil
        errorMessage = nil
        defer { isProbing = false }

        do {
            let result = try await onProbe(trimmedURL)
            guard probeInputGeneration == startGeneration else { return }
            if !result.reachable {
                probeBanner = McpBannerMessage(
                    text: result.error ?? NSLocalizedString("settings.mcp.probe.unreachable", comment: ""),
                    tone: .error
                )
                return
            }
            if let detected = result.detectedAuthType {
                isApplyingProbeResult = true
                authType = detected
                isApplyingProbeResult = false
                switch detected {
                case .oauth:
                    probeBanner = McpBannerMessage(
                        text: NSLocalizedString("settings.mcp.probe.detected_oauth", comment: ""),
                        tone: .success
                    )
                case .headers:
                    if headerRows.isEmpty {
                        headerRows = [McpHeaderDraftRow(key: "Authorization", valuePlaceholder: "Bearer ...")]
                    }
                    probeBanner = McpBannerMessage(
                        text: NSLocalizedString("settings.mcp.probe.detected_headers", comment: ""),
                        tone: .info
                    )
                case .none:
                    probeBanner = McpBannerMessage(
                        text: NSLocalizedString("settings.mcp.probe.detected_open", comment: ""),
                        tone: .success
                    )
                case .unknown:
                    probeBanner = nil
                }
            }
        } catch {
            guard probeInputGeneration == startGeneration else { return }
            probeBanner = McpBannerMessage(text: error.localizedDescription, tone: .error)
        }
    }

    // MARK: - Submission

    private func submit() async {
        guard !isSaving else { return }
        errorMessage = nil

        if let urlTemplate, !McpCatalogUrlTemplate.extractVariableNames(from: url).isEmpty {
            let missing = McpCatalogUrlTemplate.missingRequiredVariables(
                template: urlTemplate,
                specs: urlVariableSpecs,
                values: urlVariableValues
            )
            if let firstMissing = missing.first {
                errorMessage = String(
                    format: NSLocalizedString("settings.mcp.validation.missing_url_variable", comment: ""),
                    firstMissing
                )
                return
            }
        }

        let validatedName: String
        switch McpServerValidator.validateName(name) {
        case .success(let value): validatedName = value
        case .failure(let error):
            errorMessage = Self.validationMessage(for: error)
            return
        }

        let validatedURL: String
        switch McpServerValidator.validateRemoteURL(url) {
        case .success(let value): validatedURL = value
        case .failure(let error):
            errorMessage = Self.validationMessage(for: error)
            return
        }

        isSaving = true
        defer { isSaving = false }

        do {
            switch mode {
            case .create, .createFromCatalog:
                let headers: [String: String]?
                if authType == .headers {
                    switch McpServerValidator.buildCreateHeaders(from: headerRows) {
                    case .success(let dict):
                        headers = dict
                    case .failure(let error):
                        errorMessage = Self.validationMessage(for: error)
                        return
                    }
                } else {
                    headers = nil
                }

                let request = CreateMcpServerRequest(
                    name: validatedName,
                    url: validatedURL,
                    transport: McpServerLimits.remoteTransport,
                    enabled: enabled,
                    authType: authType,
                    approvalPolicy: supportsApprovalPolicy ? approvalPolicy : nil,
                    headers: headers
                )
                try await onCreate(request)
                dismiss()

            case .edit(let existing):
                let originChanged = !McpServerValidator.isSameOrigin(existing.url, validatedURL)
                if originChanged && authType == .headers {
                    let hasUntouchedExistingHeader = headerRows.contains { row in
                        row.isExisting
                            && !row.isMarkedForRemoval
                            && row.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    }
                    if hasUntouchedExistingHeader {
                        errorMessage = NSLocalizedString("settings.mcp.validation.origin_change_headers", comment: "")
                        return
                    }
                }

                let headersPatch: [String: String?]?
                if authType == .headers {
                    switch McpServerValidator.buildUpdateHeadersPatch(from: headerRows) {
                    case .success(let patch):
                        headersPatch = patch
                    case .failure(let error):
                        errorMessage = Self.validationMessage(for: error)
                        return
                    }
                } else if existing.authType == .headers, !existing.headers.isEmpty {
                    var clearPatch: [String: String?] = [:]
                    for key in existing.headers.keys {
                        clearPatch.updateValue(nil, forKey: key)
                    }
                    headersPatch = clearPatch
                } else {
                    headersPatch = nil
                }

                let request = UpdateMcpServerRequest(
                    name: validatedName != existing.name ? validatedName : nil,
                    url: validatedURL != existing.url ? validatedURL : nil,
                    enabled: enabled != existing.enabled ? enabled : nil,
                    authType: authType != existing.authType ? authType : nil,
                    approvalPolicy: (supportsApprovalPolicy && approvalPolicy != existing.approvalPolicy) ? approvalPolicy : nil,
                    headers: headersPatch
                )

                if request.name == nil,
                   request.url == nil,
                   request.enabled == nil,
                   request.authType == nil,
                   request.approvalPolicy == nil,
                   request.headers == nil
                {
                    dismiss()
                    return
                }

                try await onUpdate(existing.id, request)
                dismiss()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var approvalPolicySection: some View {
        SettingsSectionCard(
            title: NSLocalizedString("settings.mcp.approval_policy.title", comment: ""),
            footer: McpServerDetailView.approvalPolicySubtitle(for: approvalPolicy)
        ) {
            HStack {
                Text(NSLocalizedString("settings.mcp.approval_policy.default_behavior", comment: ""))
                    .font(.body)
                    .foregroundStyle(KorgiTheme.textPrimary)

                Spacer(minLength: 8)

                Menu {
                    ForEach([McpApprovalPolicy.auto, .allow, .ask], id: \.rawValue) { policy in
                        Button {
                            approvalPolicy = policy
                        } label: {
                            if approvalPolicy == policy {
                                Label(McpServerDetailView.approvalPolicyLabel(for: policy), systemImage: "checkmark")
                            } else {
                                Text(McpServerDetailView.approvalPolicyLabel(for: policy))
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(McpServerDetailView.approvalPolicyLabel(for: approvalPolicy))
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(KorgiTheme.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(KorgiTheme.primarySoft, in: Capsule())
                }
                .disabled(isSaving)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    private func authLabel(for authType: McpAuthType) -> String {
        switch authType {
        case .none: NSLocalizedString("settings.mcp.auth_type.none", comment: "")
        case .headers: NSLocalizedString("settings.mcp.auth_type.headers", comment: "")
        case .oauth: NSLocalizedString("settings.mcp.auth_type.oauth", comment: "")
        case .unknown(let raw): raw
        }
    }

    static func validationMessage(for error: McpServerValidationError) -> String {
        switch error {
        case .emptyName:
            NSLocalizedString("settings.mcp.validation.empty_name", comment: "")
        case .nameTooLong(let max):
            String(format: NSLocalizedString("settings.mcp.validation.name_too_long", comment: ""), max)
        case .invalidURL:
            NSLocalizedString("settings.mcp.validation.invalid_url", comment: "")
        case .urlContainsCredentials:
            NSLocalizedString("settings.mcp.validation.url_credentials", comment: "")
        case .urlContainsSecretQueryParam(let param):
            String(format: NSLocalizedString("settings.mcp.validation.url_secret_param", comment: ""), param)
        case .tooManyHeaders(let max):
            String(format: NSLocalizedString("settings.mcp.validation.too_many_headers", comment: ""), max)
        case .emptyHeaderName:
            NSLocalizedString("settings.mcp.validation.empty_header_name", comment: "")
        case .emptyHeaderValue(let key):
            String(format: NSLocalizedString("settings.mcp.validation.empty_header_value", comment: ""), key)
        case .invalidHeaderName(let key):
            String(format: NSLocalizedString("settings.mcp.validation.invalid_header_name", comment: ""), key)
        case .invalidHeaderValue(let key):
            String(format: NSLocalizedString("settings.mcp.validation.invalid_header_value", comment: ""), key)
        case .duplicateHeaderName(let key):
            String(format: NSLocalizedString("settings.mcp.validation.duplicate_header_name", comment: ""), key)
        }
    }
}

/// Optional OAuth client override sheet for providers that do not support RFC 7591 dynamic client registration.
struct McpOAuthCredentialsSheet: View {
    let serverName: String
    let hintMessage: String?
    let onSubmit: (StartMcpOAuthRequest) async -> String?

    @Environment(\.dismiss) private var dismiss

    @State private var clientId: String = ""
    @State private var clientSecret: String = ""
    @State private var scope: String = ""
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String?

    private var trimmedClientId: String {
        clientId.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let errorMessage {
                        SettingsStatusBanner(message: errorMessage, tone: .error)
                    } else if let hintMessage, !hintMessage.isEmpty {
                        SettingsStatusBanner(message: hintMessage, tone: .info)
                    } else {
                        SettingsStatusBanner(
                            message: NSLocalizedString("settings.mcp.oauth.credentials.subtitle", comment: ""),
                            tone: .info
                        )
                    }

                    SettingsSectionCard(
                        title: NSLocalizedString("settings.mcp.oauth.credentials.section", comment: ""),
                        footer: NSLocalizedString("settings.mcp.oauth.credentials.footer", comment: "")
                    ) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(NSLocalizedString("settings.mcp.oauth.credentials.client_id", comment: ""))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(KorgiTheme.textMuted)
                            TextField(
                                "",
                                text: $clientId,
                                prompt: Text("oauth_client_id").foregroundStyle(KorgiTheme.textMuted)
                            )
                            .font(.subheadline.monospaced())
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        Divider().padding(.leading, 16)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(NSLocalizedString("settings.mcp.oauth.credentials.client_secret", comment: ""))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(KorgiTheme.textMuted)
                            SecureField(
                                "",
                                text: $clientSecret,
                                prompt: Text(NSLocalizedString("settings.mcp.oauth.credentials.optional", comment: ""))
                                    .foregroundStyle(KorgiTheme.textMuted)
                            )
                            .font(.subheadline.monospaced())
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        Divider().padding(.leading, 16)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(NSLocalizedString("settings.mcp.oauth.credentials.scope", comment: ""))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(KorgiTheme.textMuted)
                            TextField(
                                "",
                                text: $scope,
                                prompt: Text(NSLocalizedString("settings.mcp.oauth.credentials.optional", comment: ""))
                                    .foregroundStyle(KorgiTheme.textMuted)
                            )
                            .font(.subheadline.monospaced())
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(KorgiSunbeamBackground())
            .navigationTitle(
                serverName.isEmpty
                    ? NSLocalizedString("settings.mcp.oauth.credentials.title", comment: "")
                    : serverName
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(NSLocalizedString("common.cancel", comment: "")) {
                        dismiss()
                    }
                    .disabled(isSubmitting)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if isSubmitting {
                            ProgressView()
                        } else {
                            Text(NSLocalizedString("settings.mcp.oauth.action.sign_in", comment: ""))
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(isSubmitting || trimmedClientId.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(28)
    }

    private func submit() async {
        guard !isSubmitting, !trimmedClientId.isEmpty else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        let trimmedSecret = clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedScope = scope.trimmingCharacters(in: .whitespacesAndNewlines)
        let request = StartMcpOAuthRequest(
            clientId: trimmedClientId,
            clientSecret: trimmedSecret.isEmpty ? nil : trimmedSecret,
            scope: trimmedScope.isEmpty ? nil : trimmedScope
        )
        if let err = await onSubmit(request) {
            errorMessage = err
        } else {
            dismiss()
        }
    }
}
