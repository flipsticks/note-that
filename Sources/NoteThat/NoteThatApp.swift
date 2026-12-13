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

@main
struct NoteThatApp: App {
    @NSApplicationDelegateAdaptor(NoteThatAppDelegate.self) private var appDelegate
    @State private var controller = ClassroomSessionController()
    @Environment(\.openWindow) private var openWindow
    @State private var didOpenInitialBoard = false

    var body: some Scene {
        // Window 1: Teacher's Control Centre (laptop screen)
        Window("Note That — Control Centre", id: "control-centre") {
            ControlCentreView(
                controller: controller,
                onOpenBoardWindow: {
                    openWindow(id: "projector-board")
                }
            )
            .task {
                appDelegate.controller = controller
                if !didOpenInitialBoard {
                    didOpenInitialBoard = true
                    openWindow(id: "projector-board")
                }
                await controller.bootstrapIfNeeded()
            }
        }
        .defaultSize(width: 880, height: 570)
        .defaultPosition(.bottomLeading)
        .commands {
            CommandGroup(replacing: .newItem) {}

            CommandMenu("Classroom") {
                Button(controller.listeningState.isActivelyListening ? "Stop Listening" : "Start Listening") {
                    controller.toggleListening()
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])

                Button("Capture Note Now") {
                    controller.triggerManualCapture()
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Divider()

                Button("Undo Board Change") {
                    controller.undo()
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!controller.canUndo)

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

                Button(controller.showTakeaways ? "Headings Only on Board" : "Show Takeaways on Board") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        controller.showTakeaways.toggle()
                    }
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])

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
