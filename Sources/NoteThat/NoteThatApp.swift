import AppKit
import NoteThatCore
import SwiftUI

@MainActor
final class NoteThatAppDelegate: NSObject, NSApplicationDelegate {
    weak var controller: ClassroomSessionController?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let controller else { return .terminateNow }
        return controller.handleApplicationShouldTerminate()
    }
}

/// Installs a single local NSEvent monitor for modifierless presenter shortcuts (Return, Tab, Space, R, C, D, V, etc.)
/// while respecting text editing, Settings, sheets, and Board Preview hover.
@MainActor
final class DirectKeyMonitor {
    private var monitor: Any?

    func installIfNeeded(
        controller: ClassroomSessionController,
        onOpenBoardWindow: @escaping () -> Void
    ) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated {
                if controller.handleDirectKeyDown(event, onOpenBoardWindow: onOpenBoardWindow) {
                    return nil
                }
                return event
            }
        }
    }
}

@main
struct NoteThatApp: App {
    @NSApplicationDelegateAdaptor(NoteThatAppDelegate.self) private var appDelegate
    @State private var controller = ClassroomSessionController()
    @State private var keyMonitor = DirectKeyMonitor()
    @Environment(\.openWindow) private var openWindow
    @State private var didOpenInitialBoard = false

    var body: some Scene {
        // Window 1: Teacher's Fullscreen Presenter Control Centre (laptop screen)
        Window("Note That — Control Centre", id: "control-centre") {
            ControlCentreView(
                controller: controller,
                onOpenBoardWindow: {
                    openWindow(id: "projector-board")
                }
            )
            .task {
                appDelegate.controller = controller
                keyMonitor.installIfNeeded(controller: controller) {
                    openWindow(id: "projector-board")
                }
                if !didOpenInitialBoard {
                    didOpenInitialBoard = true
                    openWindow(id: "projector-board")
                }
                await controller.bootstrapIfNeeded()
            }
        }
        .defaultSize(width: 1360, height: 860)
        .defaultPosition(.center)
        .commands {
            CommandGroup(replacing: .newItem) {}

            CommandMenu("Classroom") {
                Button(controller.listeningState.isSessionActive ? "Stop Session" : "Start Session") {
                    controller.toggleSession()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Button(controller.listeningState == .listening ? "Pause Mic" : "Resume Mic") {
                    controller.toggleMicPause()
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])

                Divider()

                Button("Note That (Capture Point)") {
                    controller.triggerManualCapture()
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Button("Scrub That (Remove Last)") {
                    controller.scrubLastCapture()
                }
                .disabled(controller.notes.isEmpty)

                Button("Let's Change That (Voice Edit)") {
                    controller.toggleVoiceEditListening()
                }

                Button("Add Drawing Space…") {
                    controller.showDiagramSheet = true
                }

                Button(controller.isReviewMode ? "Exit Review Mode" : "Start Lesson Review Mode") {
                    controller.toggleReviewMode()
                }
                .disabled(!controller.isReviewMode && controller.notes.isEmpty)

                Divider()

                Button("Undo Board Change") {
                    controller.undo()
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!controller.canUndo)

                Button("Controls Overview…") {
                    controller.showControlsOverview = true
                }

                Divider()

                Button("Show Control Centre") {
                    openWindow(id: "control-centre")
                }
                .keyboardShortcut("1", modifiers: .command)

                Button("Show Projector Board") {
                    openWindow(id: "projector-board")
                }
                .keyboardShortcut("2", modifiers: .command)

                Divider()

                Menu("Layout (Board & PDF)") {
                    ForEach(NoteLayoutStyle.allCases) { style in
                        Button {
                            controller.layoutStyle = style
                        } label: {
                            if controller.layoutStyle == style {
                                Label(style.rawValue, systemImage: "checkmark")
                            } else {
                                Text(style.rawValue)
                            }
                        }
                    }
                }

                Menu("Colour Scheme") {
                    ForEach(BoardTheme.allCases) { scheme in
                        Button {
                            controller.theme = scheme
                        } label: {
                            if controller.theme == scheme {
                                Label(scheme.rawValue, systemImage: "checkmark")
                            } else {
                                Text(scheme.rawValue)
                            }
                        }
                    }
                }

                Menu("Board Font") {
                    ForEach(BoardFontStyle.allCases) { font in
                        Button {
                            controller.boardFont = font
                        } label: {
                            if controller.boardFont == font {
                                Label(font.rawValue, systemImage: "checkmark")
                            } else {
                                Text(font.rawValue)
                            }
                        }
                    }
                }

                Button(controller.showTakeaways ? "Headings Only on Board" : "Show Notes on Board") {
                    controller.toggleShowTakeaways()
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])

                Toggle("Differentiated Green-Star Note", isOn: $controller.showDifferentiatedNote)

                Button("Larger Board Text") {
                    controller.increaseTextScale()
                }
                .keyboardShortcut("+", modifiers: .command)

                Button("Smaller Board Text") {
                    controller.decreaseTextScale()
                }
                .keyboardShortcut("-", modifiers: .command)

                Button("Reset Board Text Size") {
                    controller.resetTextScale()
                }
                .keyboardShortcut("0", modifiers: .command)

                Divider()

                Button(controller.layoutStyle == .cornell ? "Export Cornell Notes (PDF)…" : "Export Notes (PDF)…") {
                    controller.exportPDF()
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(controller.notes.isEmpty)

                Button("Export Markdown…") {
                    controller.exportMarkdown()
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(controller.notes.isEmpty)

                Button("Copy Markdown") {
                    controller.copyMarkdown()
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(controller.notes.isEmpty)

                Button("Save Transcript…") {
                    controller.exportTranscript()
                }
                .disabled(controller.liveTranscriptEntries.isEmpty)

                Divider()

                Button("Open Saved Notes Folder") {
                    controller.revealSavedNotesFolder()
                }
            }
        }

        // Window 2: Clean Projector Board (external display / projector)
        Window("Note That — Board", id: "projector-board") {
            ProjectorBoardView(controller: controller)
                .task {
                    appDelegate.controller = controller
                    keyMonitor.installIfNeeded(controller: controller) {
                        openWindow(id: "projector-board")
                    }
                    await controller.bootstrapIfNeeded()
                }
        }
        .defaultSize(width: 1120, height: 740)
        .defaultPosition(.topTrailing)

        // Dedicated Settings window (⌘,)
        Settings {
            SettingsView(controller: controller)
        }
    }
}
