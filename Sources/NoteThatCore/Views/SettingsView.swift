import SwiftUI

/// Dedicated native macOS Settings window (accessible via ⌘, or the Control Centre Settings button).
public struct SettingsView: View {
    @Bindable var controller: ClassroomSessionController

    public init(controller: ClassroomSessionController) {
        self.controller = controller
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

                HStack {
                    Text("Conversation Context")
                    Slider(value: $controller.contextWindowSeconds, in: 30...180, step: 15)
                    Text("\(Int(controller.contextWindowSeconds))s")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .frame(width: 42, alignment: .trailing)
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
                Toggle("Differentiated note (green star on latest point)", isOn: $controller.showDifferentiatedNote)
            }

            Section("Note Generation") {
                Picker("Wording Style", selection: Binding(
                    get: { controller.faithfulness },
                    set: { controller.setFaithfulness($0) }
                )) {
                    ForEach(NoteFaithfulness.allCases) { style in
                        Text(style.rawValue).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                Picker("Model Quality", selection: Binding(
                    get: { controller.qualityTier },
                    set: { controller.setQualityTier($0) }
                )) {
                    ForEach(LLMQualityTier.allCases) { tier in
                        Text(tier.rawValue).tag(tier)
                    }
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
                                .help("Use built-in model")
                            }
                            Button("Choose…") {
                                controller.chooseCustomModelPanel()
                            }
                        }
                    }
                }

                LabeledContent("Engine") {
                    Text(controller.intelligenceStatus.shortLabel)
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
        }
        .formStyle(.grouped)
        .frame(width: 530, height: 670)
    }
}
