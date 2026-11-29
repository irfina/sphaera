import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ViewerCore

/// The content of one window: the panorama, or the empty-state prompt (US-01). Each window
/// owns its model, and with it its renderer and folder sequence (US-14).
struct ViewerWindow: View {
    /// The photo this window was opened for, if any (US-14).
    let initialOpen: WindowOpen?
    @State private var model = ViewerModel()
    @State private var isDropTargeted = false
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ZStack {
            Color.black
            if let renderer = model.renderer {
                PanoramaView(model: model, renderer: renderer)
                    .opacity(model.isEmpty ? 0 : 1)
            } else {
                Text("This Mac has no Metal graphics device, so Sphaera can't show photos.")
                    .foregroundStyle(.secondary)
                    .padding()
            }
            if model.isEmpty {
                EmptyState { model.isImporterPresented = true }
            }
            if model.isLoading {
                ProgressView().controlSize(.large)
            }
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.accentColor, lineWidth: 3)
                    .padding(4)
                    .allowsHitTesting(false)
            }
        }
        .frame(minWidth: 640, minHeight: 400)
        .inspector(isPresented: $model.isInfoShown) {
            InfoPanel(model: model)
        }
        .navigationTitle(model.title)
        .focusedSceneValue(\.viewerModel, model)
        .fileImporter(
            isPresented: $model.isImporterPresented,
            allowedContentTypes: ImageIODecoder.supportedTypes
        ) { result in
            guard case .success(let url) = result else { return }
            // An empty window opens in place; one showing a photo keeps it and opens a new
            // window (US-14, PLAN.md Scope notes).
            if model.viewer.photo == nil { open(url) } else { openWindow(value: WindowOpen(url: url)) }
        }
        .task {
            if let url = initialOpen?.url, model.viewer.photo == nil { await model.open(url) }
        }
        // Drop always targets this window (US-14). Accept any file: an unsupported one gets a message instead of a silent refusal.
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: \.isFileURL) else { return false }
            open(url)
            return true
        } isTargeted: { isDropTargeted = $0 }
        .alert(
            "“\(model.openFailure?.fileName ?? "")” can't be opened",
            isPresented: Binding(
                get: { model.openFailure != nil },
                set: { if !$0 { model.openFailure = nil } }),
            presenting: model.openFailure
        ) { _ in
            Button("OK") {}
        } message: { failure in
            Text(failure.error.message)
        }
        .alert(
            "“\(model.exportFailure?.fileName ?? "")” can't be saved",
            isPresented: Binding(
                get: { model.exportFailure != nil },
                set: { if !$0 { model.exportFailure = nil } }),
            presenting: model.exportFailure
        ) { _ in
            Button("OK") {}
        } message: { failure in
            Text(failure.error.message)
        }
    }

    private func open(_ url: URL) {
        Task { await model.open(url) }
    }
}

private struct EmptyState: View {
    let open: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "pano")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(.secondary)
            Text("Open a 360° photo")
                .font(.title2)
            Text("Choose File › Open, or drop a photo here.")
                .foregroundStyle(.secondary)
            Button("Open…", action: open)
                .controlSize(.large)
                .padding(.top, 4)
        }
        .foregroundStyle(.white)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("emptyState")
    }
}

extension FocusedValues {
    /// The focused window's viewer, for menu commands.
    @Entry var viewerModel: ViewerModel?
}

/// Menu commands for the focused window. Keys the menus can't carry (held arrows, "+" / "−",
/// Page Up / Page Down, Escape) live in `InteractivePanoramaView`, as does double-click reset.
///
/// Bare-key items are disabled when no viewer window is focused, which is also the case while
/// an open or save panel has focus, so they never swallow typing there.
struct ViewerCommands: Commands {
    @FocusedValue(\.viewerModel) private var model

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Open…") { model?.isImporterPresented = true }
                .keyboardShortcut("o")
                .disabled(model == nil)
        }
        CommandGroup(after: .saveItem) {
            Button("Export View…") { if let model { ExportPanel.begin(for: model) } }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(model?.viewer.photo == nil || model?.isExportPanelShown == true)
        }
        CommandGroup(after: .toolbar) {
            Button("Reset View") { model?.apply(.reset) }
                .keyboardShortcut("0", modifiers: [])
                .disabled(!(model?.hasPanorama ?? false) || bareKeysPaused)
            Button("Show as Panorama") { model?.apply(.showAsPanorama) }
                .disabled(!(model?.viewer.canShowAsPanorama ?? false))
            Divider()
            Button(model?.isInfoShown == true ? "Hide Info" : "Show Info") { model?.isInfoShown.toggle() }
                .keyboardShortcut("i")
                .disabled(model?.isEmpty ?? true)
            Divider()
        }
        CommandMenu("Go") {
            Button("Next Photo") { step(.next) }
                .keyboardShortcut("]", modifiers: [])
                .disabled(!(model?.canStep ?? false) || bareKeysPaused)
            Button("Previous Photo") { step(.previous) }
                .keyboardShortcut("[", modifiers: [])
                .disabled(!(model?.canStep ?? false) || bareKeysPaused)
        }
    }

    /// The save panel is a sheet on the focused window, so that window stays focused for
    /// SwiftUI while its name field has the keys.
    private var bareKeysPaused: Bool { model?.isExportPanelShown == true }

    private func step(_ step: FolderSequence.Step) {
        guard let model else { return }
        Task { await model.step(step) }
    }
}

/// File › Export View…'s save panel, as a sheet on the window being exported (US-15).
@MainActor
enum ExportPanel {
    static func begin(for model: ViewerModel) {
        guard let window = NSApp.keyWindow, let name = model.suggestedExportName else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.jpeg]
        panel.nameFieldStringValue = name
        panel.canCreateDirectories = true
        panel.directoryURL = model.viewer.photo?.url.deletingLastPathComponent()
        model.isExportPanelShown = true
        panel.beginSheetModal(for: window) { response in
            model.isExportPanelShown = false
            guard response == .OK, let url = panel.url else { return }
            let scale = Double(window.backingScaleFactor)
            Task { await model.export(to: url, scale: scale) }
        }
    }
}
