import SwiftUI

/// Dedicated native macOS Settings window (accessible via ⌘, or the Control Centre Settings button).
public struct SettingsView: View {
    @Bindable var controller: ClassroomSessionController

    public init(controller: ClassroomSessionController) {
        self.controller = controller
    }

    private func formatWindowLabel(_ seconds: Double) -> String {
        let secs = Int(seconds)
        if secs < 90 { return "\(secs)s" }
        let mins = Double(secs) / 60.0
        if secs % 60 == 0 { return "\(secs / 60)m" }
        return String(format: "%.1fm", mins)
    }

    public var body: some View {
        Form {
            Section("Audio & Voice Commands") {
                HStack {
                    Picker("Microphone", selection: Binding(
                        get: { controller.selectedMicrophoneID },
                        set: { controller.selectMicrophone($0) }
                    )) {
                        ForEach(controller.availableMicrophones) { device in
                            Text(device.name).tag(Optional(device.id))
                        }
                    }

                    Button {
                        controller.refreshMicrophones()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .help("Refresh microphones")
                }

                TextField("Note Capture Phrase", text: $controller.wakePhrase)
                TextField("Scrub Last Phrase", text: $controller.scrubPhrase)
                TextField("Change / Edit Phrase", text: $controller.editPhrase)
                TextField("Drawing Space Phrase", text: $controller.drawPhrase)
                TextField("New Topic / Heading Phrase", text: $controller.newTopicPhrase)
                TextField("Vocabulary Phrase", text: $controller.vocabPhrase)
                Text("Default triggers accept natural variations (e.g. \"write that down\", \"pop that on the board\", \"scratch that\", \"let's fix that\", \"sketch that\", \"let's move on\", \"next heading\", \"vocab word\", \"key term\") and numbered headings (e.g. \"under heading 2\").")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                Picker("Heading Mode", selection: $controller.headingGroupingMode) {
                    ForEach(HeadingGroupingMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }

                HStack {
                    Text("Conversation Context")
                    Slider(value: $controller.contextWindowSeconds, in: 30...1800, step: 30)
                    Text(formatWindowLabel(controller.contextWindowSeconds))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .frame(width: 46, alignment: .trailing)
                }

                Toggle("Play chime when a note is captured", isOn: $controller.playCaptureChime)
            }

            Section("Board & PDF Layout") {
                Picker("Layout", selection: $controller.layoutStyle) {
                    ForEach(NoteLayoutStyle.allCases) { style in
                        Text(style.rawValue).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                Picker("Colour Scheme", selection: $controller.theme) {
                    ForEach(BoardTheme.allCases) { scheme in
                        Text(scheme.rawValue).tag(scheme)
                    }
                }

                Picker("Display Font", selection: $controller.boardFont) {
                    ForEach(BoardFontStyle.allCases) { font in
                        Text(font.rawValue)
                            .font(font.headingFont(size: 13))
                            .tag(font)
                    }
                }

                Toggle("Show notes under headings", isOn: $controller.showTakeaways)
                Toggle("Numbered headings", isOn: $controller.showNumbers)
                Toggle("Differentiated note (green star when helpful)", isOn: $controller.showDifferentiatedNote)
            }

            Section("Note Generation & Capacity") {
                Picker("Wording Style", selection: Binding(
                    get: { controller.faithfulness },
                    set: { controller.setFaithfulness($0) }
                )) {
                    ForEach(NoteFaithfulness.allCases) { style in
                        Text(style.rawValue).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                Text(controller.faithfulness.shortDescription)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                Picker("Model Quality", selection: Binding(
                    get: { controller.qualityTier },
                    set: { controller.setQualityTier($0) }
                )) {
                    ForEach(LLMQualityTier.allCases) { tier in
                        Text(tier.rawValue).tag(tier)
                    }
                }

                Text(controller.qualityTier.shortDescription)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                optionalLocalModelRow

                Picker("Model Context Capacity", selection: Binding(
                    get: { controller.contextCapacityPreset },
                    set: { controller.setContextCapacityPreset($0) }
                )) {
                    ForEach(ContextCapacityPreset.allCases) { preset in
                        Text(preset.rawValue).tag(preset)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(!controller.hasAnyLocalGGUFModel || controller.qualityTier == .light)

                if !controller.hasAnyLocalGGUFModel || controller.qualityTier == .light {
                    Text("Apple On-Device uses a fixed 4K context window.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                if controller.qualityTier == .highQuality {
                    LabeledContent("Custom Model (.gguf)") {
                        HStack(spacing: 8) {
                            if let customName = controller.customModelDisplayName {
                                Text(customName)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Button {
                                    controller.clearCustomModel()
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.borderless)
                                .help("Use downloaded Qwen 3 4B model")
                            }
                            Button("Choose…") {
                                controller.chooseCustomModelPanel()
                            }
                        }
                    }
                }

                LabeledContent("Engine") {
                    Text("\(controller.intelligenceStatus.shortLabel) · \(controller.resolvedContextCapacityTokens / 1024)K ctx")
                        .foregroundStyle(.secondary)
                }
            }

            Section("Saving & Export") {
                Toggle("Automatically save notes", isOn: $controller.autoSaveNotes)

                LabeledContent("Save Folder") {
                    HStack(spacing: 8) {
                        Text(controller.autoSaveFolderDisplayName)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button("Change…") {
                            controller.chooseAutoSaveFolderPanel()
                        }
                        Button("Open") {
                            controller.revealSavedNotesFolder()
                        }
                    }
                }
            }

            Section("Software Updates") {
                LabeledContent("Installed Version") {
                    Text("v\(controller.updater.currentVersion)")
                        .foregroundStyle(.secondary)
                }

                Toggle("Automatically check GitHub Releases", isOn: Binding(
                    get: { controller.updater.autoCheckForUpdates },
                    set: { controller.updater.autoCheckForUpdates = $0 }
                ))

                updateStatusView
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 520, idealWidth: 550, minHeight: 500, idealHeight: 740)
    }

    @ViewBuilder
    private var optionalLocalModelRow: some View {
        LabeledContent("Local Model (Qwen 3 4B)") {
            switch controller.modelManager.state {
            case .notInstalled:
                HStack(spacing: 8) {
                    Text(controller.qualityTier != .light && controller.customModelURL == nil
                         ? "Not downloaded — using Apple On-Device"
                         : "Optional offline upgrade")
                        .font(.system(size: 11.5))
                        .foregroundStyle(controller.qualityTier != .light && controller.customModelURL == nil ? .orange : .secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if controller.qualityTier != .light && controller.customModelURL == nil {
                        Button("Download (\(LocalModelManager.estimatedDownloadSizeLabel))") {
                            controller.modelManager.startDownload()
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        Button("Download (\(LocalModelManager.estimatedDownloadSizeLabel))") {
                            controller.modelManager.startDownload()
                        }
                    }
                }

            case .downloading(let progress, let bytesWritten, let totalBytes):
                VStack(alignment: .trailing, spacing: 5) {
                    HStack(spacing: 8) {
                        Text("Downloading Qwen 3 4B… \(LocalModelManager.formatByteCount(bytesWritten)) / \(LocalModelManager.formatByteCount(totalBytes)) (\(Int(progress * 100))%)")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                        Button("Cancel") {
                            controller.modelManager.cancelDownload()
                        }
                        .controlSize(.small)
                    }
                    ProgressView(value: progress)
                        .frame(maxWidth: 260)
                }

            case .installed(_, let sizeBytes, let isManagedDownload):
                HStack(spacing: 8) {
                    Label("Installed (\(LocalModelManager.formatByteCount(sizeBytes)))", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.green)
                    Button("Reveal") {
                        controller.modelManager.revealInstalledModelInFinder()
                    }
                    if isManagedDownload {
                        Button("Delete", role: .destructive) {
                            Task { await controller.deleteDownloadedLocalModel() }
                        }
                    }
                }

            case .failed(let message):
                VStack(alignment: .trailing, spacing: 5) {
                    Text(message)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.trailing)
                    Button("Retry Download") {
                        controller.modelManager.startDownload()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var updateStatusView: some View {
        switch controller.updater.state {
        case .idle:
            HStack {
                Text("Check GitHub for newer builds.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Check for Updates") {
                    Task { await controller.updater.checkForUpdates(silent: false) }
                }
            }

        case .checking:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Checking GitHub Releases…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

        case .upToDate(let version):
            HStack {
                Label("Up to date (v\(version))", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.green)
                Spacer()
                Button("Check Again") {
                    Task { await controller.updater.checkForUpdates(silent: false) }
                }
            }

        case .updateAvailable(let release):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("Update available: v\(release.version)", systemImage: "arrow.down.circle.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.blue)
                    Spacer()
                    Button(release.assetDownloadURL != nil ? "Update & Relaunch" : (controller.updater.findLocalGitRepoURL() != nil ? "Rebuild from Git" : "Open Release")) {
                        Task { await controller.updater.installAvailableUpdate() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                if !release.title.isEmpty {
                    Text(release.title)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }

        case .downloading(let progress, let version):
            VStack(alignment: .leading, spacing: 6) {
                Text("Downloading v\(version)… \(Int(progress * 100))%")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                ProgressView(value: progress)
            }

        case .installing(let message):
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                Text(message)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.red)
                Button("Retry Check") {
                    Task { await controller.updater.checkForUpdates(silent: false) }
                }
            }
        }
    }
}
