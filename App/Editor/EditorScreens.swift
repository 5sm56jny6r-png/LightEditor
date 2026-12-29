import EditorCore
import SwiftUI

/// Owns the `EditorModel` for the selected asset, replacing it (and saving the old
/// one) when the selection changes, e.g. from the filmstrip.
struct EditorContainer<Content: View>: View {
    let app: AppModel
    let asset: PhotoAsset
    @ViewBuilder var content: (EditorModel) -> Content
    @State private var model: EditorModel?

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                Theme.ground
            }
        }
        .task(id: asset.id) {
            model?.close()
            let next = EditorModel(app: app, asset: asset)
            model = next
            app.activeEditor = next
            await next.open()
        }
        .onDisappear { model?.close() }
        .focusedSceneValue(\.editor, model)
    }
}

extension FocusedValues {
    @Entry var editor: EditorModel?
}

// MARK: - iPhone

#if os(iOS)
/// The compact editor: photo on top and tabs below in portrait (or roomy on iPad/Duo
/// upright), and photo on the leading side with a trailing controls column in iPhone
/// landscape (compact vertical size class). Both orientations stay inside the same
/// view and layout hierarchy so rotation preserves the Metal canvas, panel scroll
/// position, open color wheel, active mode and sheets without re-decoding.
struct CompactEditorView: View {
    @Bindable var model: EditorModel
    /// Regular width (iPad in portrait, iPhone Duo's inner screen upright): a taller
    /// photo, and tools kept to a readable width.
    var roomy = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityShowButtonShapes) private var showButtonShapes
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage(CanvasBackground.defaultsKey) private var storedCanvasBackground: String?

    private var canvasBackground: CanvasBackground {
        CanvasBackground.resolved(storedRawValue: storedCanvasBackground, for: interfaceTheme)
    }

    private var isLandscape: Bool { !roomy && verticalSizeClass == .compact }

    /// Crop and Retouch (and placing corners) size their tools to what they hold.
    private var toolMode: CompactEditorLayout.ToolMode {
        if model.isCropping { return model.editingCorners ? .corners : .crop }
        return model.isRetouching ? .retouch : .none
    }

    /// Trailing controls column width in iPhone landscape: leaves the photo as large as
    /// possible while keeping the 7-tab segmented picker, HSL segments, color wheels and
    /// >= 44 pt chrome buttons unclipped (including with Button Shapes and AX5 text).
    private static func landscapePanelWidth(for availableWidth: CGFloat) -> CGFloat {
        min(max((availableWidth * 0.41).rounded(), 284), 320)
    }

    var body: some View {
        GeometryReader { proxy in
            if model.fullScreen {
                PhotoCanvas(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea()
            } else {
                CompactEditorLayout(
                    isLandscape: isLandscape,
                    roomy: roomy,
                    toolMode: toolMode,
                    photoAspect: model.canvasAspect,
                    photoInset: model.isCropping ? Theme.minTouch : 0,
                    panelWidth: Self.landscapePanelWidth(for: proxy.size.width)
                ) {
                    topBar
                    photoSection
                    toolsSection
                }
                // Keep the editor strictly within the viewport so no child can ever
                // expand the layout and shift sibling bars or the canvas off screen.
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
        .background(Theme.ground)
        .animation(.easeInOut(duration: 0.2), value: model.fullScreen)
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        .statusBarHidden(model.fullScreen)
        .persistentSystemOverlays(model.fullScreen ? .hidden : .automatic)
        #endif
        .overlay(alignment: .bottom) { ToastView(message: model.app.toast).padding(.bottom, isLandscape ? 16 : 70) }
        .animation(.default, value: model.app.toast)
        .sheet(isPresented: $model.showExport) { ExportSheet(model: model) }
        .sheet(isPresented: $model.showSavedImage) { SavedImageSheet(model: model) }
        .sheet(isPresented: $model.showPaste) {
            if let clip = model.app.clipboard {
                PasteSheet(clip: clip, count: 1) { tools, mode in model.paste(clip, tools: tools, mode: mode) }
            }
        }
    }

    private var photoSection: some View {
        VStack(spacing: 0) {
            PhotoCanvas(model: model)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            ProgressLine(active: model.isRedecoding || model.phase == .decoding || model.isOpening)
        }
        .background(
            isLandscape ? canvasBackground.color : Theme.ground,
            ignoresSafeAreaEdges: isLandscape ? [.leading, .top, .bottom] : []
        )
    }

    private var toolsSection: some View {
        let horizontalPadding: CGFloat = isLandscape ? 12 : 16
        return VStack(spacing: 0) {
            if model.isCropping {
                CropTools(model: model) { model.isCropping = false }
                    .padding(horizontalPadding)
                    .frame(maxWidth: roomy ? 680 : .infinity)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else if model.isRetouching {
                // RetouchTools scrolls its own controls and keeps Done in view.
                RetouchTools(model: model) { model.isRetouching = false }
                    .padding(horizontalPadding)
                    .frame(maxWidth: roomy ? 680 : .infinity)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                tabPicker
                PanelScroller(model: model) {
                    if model.safeOpenRecovery != nil {
                        SafeOpenBanner(model: model)
                            .padding(.horizontal, horizontalPadding)
                            .padding(.top, horizontalPadding)
                            .frame(maxWidth: roomy ? 680 : .infinity)
                            .frame(maxWidth: .infinity)
                    }
                    if let notice = model.foreignEdit {
                        Label(notice, systemImage: "exclamationmark.triangle")
                            .font(.footnote).foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(Theme.panelRaised, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.divider, lineWidth: 0.75))
                            .padding(.horizontal, horizontalPadding)
                            .padding(.top, horizontalPadding)
                            .frame(maxWidth: roomy ? 680 : .infinity)
                            .frame(maxWidth: .infinity)
                            .accessibilityIdentifier("editNotice")
                    }
                    EditorPanel(model: model, tab: model.tab)
                        .padding(.horizontal, horizontalPadding)
                        .padding(.bottom, 12)
                        .frame(maxWidth: roomy ? 680 : .infinity)
                        .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.immediately)
                bottomBar
            }
        }
        .background(Theme.ground, ignoresSafeAreaEdges: isLandscape ? [.trailing, .bottom] : [])
        .overlay(alignment: .leading) {
            if isLandscape {
                Rectangle()
                    .fill(Theme.divider)
                    .frame(width: 1)
                    .ignoresSafeArea(edges: .bottom)
            }
        }
    }

    /// The trailing buttons stay outside the `ViewThatFits`: the job pill coming and going
    /// changes which row fits, and switching rows rebuilt the More menu and closed it.
    private var topBar: some View {
        HStack(spacing: 2) {
            ViewThatFits(in: .horizontal) {
                topBarLeading(showBackTitle: true, fixedTitle: true)
                topBarLeading(showBackTitle: false, fixedTitle: true)
                topBarLeading(showBackTitle: false, fixedTitle: false)
            }
            topBarTrailing
        }
        .padding(.horizontal, roomy ? 16 : (isLandscape ? 6 : 8))
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(Theme.panel, ignoresSafeAreaEdges: isLandscape ? [.top, .trailing] : .top)
        .overlay(alignment: .leading) {
            if isLandscape {
                Rectangle()
                    .fill(Theme.divider)
                    .frame(width: 1)
                    .ignoresSafeArea(edges: .top)
            }
        }
    }

    private func topBarLeading(showBackTitle: Bool, fixedTitle: Bool) -> some View {
        HStack(spacing: 2) {
            backButton(titled: showBackTitle)
            Spacer(minLength: 4)
            titleView(fixed: fixedTitle)
            Spacer(minLength: 4)
        }
    }

    private func backButton(titled: Bool) -> some View {
        Button {
            dismiss()
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                if titled {
                    Text("Library")
                        .font(.body)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .padding(.horizontal, titled ? 8 : 0)
            .frame(minWidth: Theme.minTouch, minHeight: Theme.minTouch)
            .contentShape(Rectangle())
        }
        .buttonStyle(ChromeButtonStyle(
            accented: true,
            shapePadding: EdgeInsets(top: 4, leading: titled ? 0 : 4, bottom: 4, trailing: titled ? 0 : 4)
        ))
        .fixedSize()
        .accessibilityLabel("Library")
        .chromeLargeContentViewer("Library", systemImage: "chevron.left")
        .accessibilityIdentifier("editor.back")
    }

    private func titleView(fixed: Bool) -> some View {
        Group {
            if model.isRedecoding {
                Label("Re-decoding RAW \(model.info?.decoderVersion ?? "")", systemImage: "arrow.triangle.2.circlepath")
                    .accessibilityIdentifier("editor.title")
            } else if model.phase == .decoding {
                Label("Decoding RAW \(model.info?.decoderVersion ?? "")", systemImage: "hourglass")
                    .accessibilityIdentifier("editor.title")
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        // The identifier sits on each part, so the badge keeps its own.
                        Text(model.filename)
                            .accessibilityIdentifier("editor.title")
                        PreviewStatusIndicator(model: model)
                    }
                    // The camera and decoder, under the name rather than on the photo.
                    if !model.badge.isEmpty && !dynamicTypeSize.isAccessibilitySize {
                        Text(model.badge)
                            .font(.caption2)
                            .foregroundStyle(Theme.textSecondary)
                            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                            .accessibilityIdentifier("decoderBadge")
                    }
                }
            }
        }
        .font(.subheadline.weight(.medium))
        .dynamicTypeSize(...(isLandscape ? DynamicTypeSize.xxLarge : DynamicTypeSize.accessibility5))
        .lineLimit(1)
        .truncationMode(.middle)
        .minimumScaleFactor(fixed ? 1 : (isLandscape ? 0.55 : 0.6))
        .fixedSize(horizontal: fixed, vertical: false)
        .layoutPriority(1)
        .foregroundStyle(Theme.textPrimary)
        .chromeLargeContentViewer(model.filename, systemImage: "photo")
    }

    private var topBarTrailing: some View {
        HStack(spacing: 0) {
            JobTrayPill(jobs: model.app.jobs)
                .padding(.trailing, 4)
            if roomy && (model.isCropping || model.isRetouching) {
                topBarIconButton(systemImage: "arrow.uturn.backward", label: "Undo", id: "editor.topUndo") { model.undo() }
                    .disabled(!model.canUndo)
                topBarIconButton(systemImage: "arrow.uturn.forward", label: "Redo", id: "editor.topRedo") { model.redo() }
                    .disabled(!model.canRedo)
            } else if !roomy {
                topBarIconButton(systemImage: "arrow.uturn.backward", label: "Undo", id: "editor.undo") { model.undo() }
                    .disabled(!model.canUndo)
                topBarIconButton(systemImage: "arrow.uturn.forward", label: "Redo", id: "editor.redo") { model.redo() }
                    .disabled(!model.canRedo)
            }
            EditorMoreMenu(model: model, pasting: $model.showPaste)
        }
    }

    private func topBarIconButton(systemImage: String, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .frame(width: Theme.minTouch, height: Theme.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(ChromeButtonStyle(shapePadding: EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4)))
        .accessibilityLabel(label)
        .chromeLargeContentViewer(label, systemImage: systemImage)
        .accessibilityIdentifier(id)
    }

    private var tabPicker: some View {
        // Names where they fit (iPad); seven don't on an iPhone, so icons there,
        // with the current tab's name below, like the inspector.
        ViewThatFits(in: .horizontal) {
            Picker("Tab", selection: $model.tab) {
                ForEach(EditorModel.Tab.allCases) { tab in
                    Text(tab.title).fixedSize().tag(tab)
                }
            }
            .pickerStyle(.segmented)
            VStack(spacing: isLandscape ? 2 : 4) {
                Picker("Tab", selection: $model.tab) {
                    ForEach(EditorModel.Tab.allCases) { tab in
                        Image(systemName: tab.systemImage).accessibilityLabel(tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                Text(model.tab.title)
                    .font(.caption.weight(.semibold))
                    .dynamicTypeSize(...(isLandscape ? DynamicTypeSize.accessibility1 : DynamicTypeSize.accessibility5))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.horizontal, isLandscape ? 12 : 16)
        .padding(.vertical, isLandscape ? 5 : 8)
        .frame(maxWidth: roomy ? 680 : .infinity)
        .accessibilityIdentifier("editor.tabs")
    }

    private enum BottomBarDensity {
        case full
        case compactLabels
        case iconsWithExportLabel
        case iconsWithExportText
        case iconsOnly
    }

    private var bottomBar: some View {
        ViewThatFits(in: .horizontal) {
            bottomBarContent(density: .full)
            bottomBarContent(density: .compactLabels)
            bottomBarContent(density: .iconsWithExportLabel)
            bottomBarContent(density: .iconsWithExportText)
            bottomBarContent(density: .iconsOnly)
        }
        .padding(.horizontal, roomy ? 16 : (isLandscape ? 8 : 12))
        .padding(.vertical, isLandscape ? 4 : 6)
        .frame(maxWidth: roomy ? 680 : .infinity)
        .frame(maxWidth: .infinity)
        .background(Theme.panel, ignoresSafeAreaEdges: isLandscape ? [.bottom, .trailing] : .bottom)
    }

    private func bottomBarContent(density: BottomBarDensity) -> some View {
        let showTitles = density == .full || density == .compactLabels
        let copyTitle = density == .compactLabels ? "Copy" : "Copy edits"
        return HStack(spacing: 4) {
            copyButton(copyTitle, showTitle: showTitles)
            Spacer(minLength: 2)
            bottomButton("Crop", accessibilityLabel: "Crop", systemImage: "crop.rotate", id: "crop", showTitle: showTitles) {
                model.isCropping = true
            }
            .disabled(model.phase != .ready)
            Spacer(minLength: 2)
            bottomButton("Retouch", accessibilityLabel: "Retouch", systemImage: "bandage", id: "retouch", showTitle: showTitles) {
                model.isRetouching = true
            }
            .disabled(model.phase != .ready)
            if roomy {
                Spacer(minLength: 2)
                bottomButton("Undo", accessibilityLabel: "Undo", systemImage: "arrow.uturn.backward", id: "undo", showTitle: showTitles) {
                    model.undo()
                }
                .disabled(!model.canUndo)
                Spacer(minLength: 2)
                bottomButton("Redo", accessibilityLabel: "Redo", systemImage: "arrow.uturn.forward", id: "redo", showTitle: showTitles) {
                    model.redo()
                }
                .disabled(!model.canRedo)
            }
            Spacer(minLength: 2)
            exportButton(density: density)
        }
    }

    private func exportButton(density: BottomBarDensity) -> some View {
        let padding: CGFloat = density == .full ? 16 : 12
        return Button {
            model.showExport = true
        } label: {
            switch density {
            case .full, .compactLabels, .iconsWithExportLabel:
                Label("Export", systemImage: "square.and.arrow.up")
                    .lineLimit(1)
                    .fixedSize()
            case .iconsWithExportText:
                Text("Export")
                    .lineLimit(1)
                    .fixedSize()
            case .iconsOnly:
                Image(systemName: "square.and.arrow.up")
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            }
        }
        .buttonStyle(AccentButtonStyle(horizontalPadding: padding, minWidth: density == .iconsOnly ? 52 : Theme.minTouch))
        .fixedSize()
        .disabled(model.phase != .ready)
        .accessibilityLabel("Export")
        .chromeLargeContentViewer("Export", systemImage: "square.and.arrow.up")
        .accessibilityIdentifier("editor.export")
    }

    private func bottomButton(
        _ title: String,
        accessibilityLabel: String,
        systemImage: String,
        id: String,
        showTitle: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            bottomButtonLabel(title, systemImage: systemImage, showTitle: showTitle)
        }
        .buttonStyle(bottomButtonStyle(showTitle: showTitle))
        .fixedSize()
        .accessibilityLabel(accessibilityLabel)
        .chromeLargeContentViewer(accessibilityLabel, systemImage: systemImage)
        .accessibilityIdentifier("editor.\(id)")
    }

    /// Copy edits: a tap copies, or says why it can't; press and hold says what it copies.
    private func copyButton(_ title: String, showTitle: Bool) -> some View {
        CopyEditsMenu(model: model) {
            bottomButtonLabel(title, systemImage: "doc.on.doc", showTitle: showTitle)
        }
        .menuStyle(.button)
        .buttonStyle(bottomButtonStyle(showTitle: showTitle))
        .fixedSize()
        .accessibilityLabel("Copy edits")
        .chromeLargeContentViewer("Copy edits", systemImage: "doc.on.doc")
        .accessibilityIdentifier("editor.copy")
    }

    private func bottomButtonLabel(_ title: String, systemImage: String, showTitle: Bool) -> some View {
        VStack(spacing: 2) {
            Image(systemName: systemImage)
                .font(.body)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            if showTitle {
                Text(title)
                    .font(.caption2)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .padding(.horizontal, showTitle ? (showButtonShapes ? 6 : 2) : 0)
        .frame(minWidth: Theme.minTouch, minHeight: Theme.minTouch)
        .contentShape(Rectangle())
    }

    private func bottomButtonStyle(showTitle: Bool) -> ChromeButtonStyle {
        ChromeButtonStyle(
            shapePadding: showTitle
                ? EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0)
                : EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4),
            cornerRadius: showTitle ? 10 : nil
        )
    }
}

/// Arranges `CompactEditorView`'s three persistent subviews (`topBar`, `photoSection`,
/// `toolsSection`) either stacked vertically (portrait / roomy) or side by side
/// (iPhone landscape) without changing structural identity on rotation.
///
/// Stacked, the photo gets as much of the height as it can use, since seeing it is the
/// point. While editing, that's the height the photo needs to fill the width, between
/// a floor (room for its overlays; a panorama doesn't shrink to a strip) and a ceiling
/// that keeps a few sliders in view: a portrait photo grows to the ceiling, and a
/// landscape one fills the width with room to spare, which goes to the panel. Crop and
/// Retouch take only the height their tools need, and the photo the rest.
private struct CompactEditorLayout: Layout {
    enum ToolMode { case none, crop, corners, retouch }

    let isLandscape: Bool
    let roomy: Bool
    let toolMode: ToolMode
    /// The photo's width over height at Fit, when known (`EditorModel.canvasAspect`).
    let photoAspect: Double?
    /// Space the canvas keeps around the photo (Crop's inset for its corner handles).
    let photoInset: CGFloat
    let panelWidth: CGFloat

    /// The re-decode progress line under the photo.
    private static let progressLine: CGFloat = 2

    /// The tools' height for the open tool. It only grows while the tool stays open, so
    /// the photo doesn't jump as controls come and go (a selected spot's settings, Crop's
    /// straighten badge); what doesn't fit scrolls. A new width or photo shape (Rotate)
    /// starts it over.
    struct Cache {
        var mode: ToolMode = .none
        var width: CGFloat = 0
        var photoAspect: Double?
        var toolsHeight: CGFloat = 0
    }

    func makeCache(subviews: Subviews) -> Cache { Cache() }
    // Keep the tools' height when the subviews update; the default would start over.
    func updateCache(_ cache: inout Cache, subviews: Subviews) {}

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        guard subviews.count == 3 else { return }
        let topBar = subviews[0]
        let photo = subviews[1]
        let tools = subviews[2]

        if isLandscape {
            let panelW = min(panelWidth, max(bounds.width * 0.5, 0))
            let photoW = max(bounds.width - panelW, 0)
            let topH = min(topBar.sizeThatFits(ProposedViewSize(width: panelW, height: nil)).height, bounds.height)
            let toolsH = max(bounds.height - topH, 0)

            photo.place(
                at: CGPoint(x: bounds.minX, y: bounds.minY),
                proposal: ProposedViewSize(width: photoW, height: bounds.height)
            )
            topBar.place(
                at: CGPoint(x: bounds.minX + photoW, y: bounds.minY),
                proposal: ProposedViewSize(width: panelW, height: topH)
            )
            tools.place(
                at: CGPoint(x: bounds.minX + photoW, y: bounds.minY + topH),
                proposal: ProposedViewSize(width: panelW, height: toolsH)
            )
        } else {
            let topH = min(topBar.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height, bounds.height)
            let available = max(bounds.height - topH, 0)
            let photoH: CGFloat
            if toolMode == .none {
                cache.mode = .none
                photoH = editingPhotoHeight(in: bounds, available: available)
            } else {
                if cache.mode != toolMode || cache.width != bounds.width || cache.photoAspect != photoAspect {
                    cache = Cache(mode: toolMode, width: bounds.width, photoAspect: photoAspect)
                }
                // At most the share the tools had before they fit their contents, or
                // more where the photo fills the width with height to spare (Crop's
                // sliders on an iPhone, with a landscape photo).
                let share = max(available - bounds.height * (roomy ? 0.6 : 0.55) - Self.progressLine, 0)
                let limit = max(share, available - (neededPhotoHeight(width: bounds.width) ?? available))
                let needed = tools.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
                cache.toolsHeight = max(cache.toolsHeight, min(needed, limit))
                photoH = max(available - cache.toolsHeight, 0)
            }
            let toolsH = max(available - photoH, 0)

            topBar.place(
                at: CGPoint(x: bounds.minX, y: bounds.minY),
                proposal: ProposedViewSize(width: bounds.width, height: topH)
            )
            photo.place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + topH),
                proposal: ProposedViewSize(width: bounds.width, height: photoH)
            )
            tools.place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + topH + photoH),
                proposal: ProposedViewSize(width: bounds.width, height: toolsH)
            )
        }
    }

    /// The photo's height while the panel shows sliders: what it needs to fill the
    /// width, kept between the floor and the ceiling.
    private func editingPhotoHeight(in bounds: CGRect, available: CGFloat) -> CGFloat {
        // The panel keeps the tab picker, the bottom bar and two or three sliders.
        let minPanel: CGFloat = roomy ? 380 : 300
        let floor = min(bounds.height * 0.3, available)
        let ceiling = max(min(bounds.height * (roomy ? 0.6 : 0.5), available - minPanel), floor)
        let needed = neededPhotoHeight(width: bounds.width) ?? bounds.height * (roomy ? 0.5 : 0.42) + Self.progressLine
        return min(max(needed, floor), ceiling)
    }

    /// The height the photo needs to fill the width, with the canvas's inset and the
    /// progress line; nil while its shape isn't known.
    private func neededPhotoHeight(width: CGFloat) -> CGFloat? {
        guard let photoAspect, photoAspect > 0 else { return nil }
        return max(width - photoInset, 0) / photoAspect + photoInset + Self.progressLine
    }
}
#endif

/// The thin line under the photo while a RAW re-decode runs.
struct ProgressLine: View {
    let active: Bool
    @State private var phase: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            if active {
                Capsule()
                    .fill(Theme.accent)
                    .frame(width: proxy.size.width * 0.3)
                    .offset(x: phase * proxy.size.width * 1.3 - proxy.size.width * 0.3)
                    .onAppear {
                        phase = 0
                        withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { phase = 1 }
                    }
            }
        }
        .frame(height: 2)
        .clipped()
        .accessibilityHidden(!active)
        .accessibilityLabel("Decoding")
    }
}

/// Paste, match previous, snapshots, clipping, reset and revert.
struct EditorMoreMenu: View {
    @Bindable var model: EditorModel
    @Binding var pasting: Bool
    /// System toolbars (iPad landscape, Mac) style the menu button themselves.
    var inToolbar = false
    #if os(iOS)
    @Environment(\.accessibilityShowButtonShapes) private var showButtonShapes
    #endif

    var body: some View {
        let menu = Menu {
            Button("Paste edits…", systemImage: "doc.on.clipboard") { model.showPaste = true }
                .disabled(model.app.clipboard == nil)
            Button("Match previous", systemImage: "arrow.turn.down.right") { model.matchPrevious() }
                .disabled(model.app.previousEdit == nil)
            Divider()
            Toggle("Show clipping", systemImage: "exclamationmark.triangle", isOn: $model.showClipping)
            Toggle("Before/after split", systemImage: "rectangle.split.2x1", isOn: $model.splitView)
            InterfaceThemePicker()
                .pickerStyle(.menu)
            CanvasBackgroundPicker()
                .pickerStyle(.menu)
            Button("Take snapshot", systemImage: "camera.on.rectangle") { model.takeSnapshot() }
            if !model.snapshots.isEmpty {
                Menu("Snapshots") {
                    ForEach(model.snapshots) { step in
                        Button(step.label) { model.jump(to: step) }
                    }
                }
            }
            Divider()
            Button("Save edit now", systemImage: "square.and.arrow.down") { model.saveIfNeeded(priority: .now) }
                .disabled(!model.isDirty)
            Button("Saved image size…", systemImage: "arrow.down.right.and.arrow.up.left") { model.showSavedImage = true }
                .accessibilityIdentifier("editor.savedImage")
            Button("Back to when opened", systemImage: "clock.arrow.circlepath") { model.returnToOpened() }
                .disabled(!model.canReturnToOpened)
            Button("Reset all edits", systemImage: "arrow.counterclockwise", role: .destructive) { model.resetAll() }
                .disabled(model.recipe.isIdentity)
            Button("Revert to original", systemImage: "arrow.uturn.backward.circle", role: .destructive) { model.revertToOriginal() }
                .disabled(!model.asset.hasAdjustments && model.foreignEdit == nil)
        } label: {
            #if os(iOS)
            Image(systemName: "ellipsis.circle")
                .font(.title3)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .frame(width: Theme.minTouch, height: Theme.minTouch)
                .contentShape(Rectangle())
                .foregroundStyle(Theme.accent)
                .chromeButtonShape(
                    visible: !inToolbar && showButtonShapes,
                    accented: true,
                    padding: EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4)
                )
            #else
            Image(systemName: "ellipsis.circle")
                .font(.title3)
                .frame(width: Theme.minTouch, height: Theme.minTouch)
            #endif
        }
        .accessibilityLabel("More")
        .chromeLargeContentViewer("More", systemImage: "ellipsis.circle")
        .accessibilityIdentifier("editor.more")

        #if os(iOS)
        if inToolbar {
            menu
        } else {
            menu
                .menuStyle(.button)
                .buttonStyle(.plain)
        }
        #else
        menu
        #endif
    }
}

// MARK: - iPad and Mac

/// The regular-width editor: filmstrip, photo with a view bar, and an inspector.
/// Crop and Retouch take over the inspector, so the photo keeps its size.
struct WorkspaceEditorView: View {
    /// Below this the filmstrip, photo and inspector don't fit side by side; see `RootView`.
    static let minimumWidth: CGFloat = 1100
    /// Wide, short windows down to this width get the workspace without a filmstrip:
    /// iPhone Duo's inner screen in landscape (951 pt, about 860 pt once the vertical
    /// status bar takes its share), iPad Split View and Stage Manager.
    static let minimumWidthWithoutFilmstrip: CGFloat = 800

    @Bindable var model: EditorModel
    /// Where the filmstrip goes, or nil for none.
    let filmstrip: Filmstrip.Axis?
    let onSelect: (PhotoAsset) -> Void
    @Environment(\.interfaceTheme) private var interfaceTheme
    @State private var showInspector = true
    @State private var showHistory = false
    /// The filmstrip can be hidden to give the photo its width (an 11-inch iPad in
    /// landscape). Remembered across photos and launches; the Mac's View menu has it too.
    @AppStorage(Self.showsFilmstripKey) private var showsFilmstrip = true
    static let showsFilmstripKey = "editor.showsFilmstrip"
    #if os(macOS)
    private static let filmstripShortcut = " (⌥⌘F)"
    #else
    private static let filmstripShortcut = ""
    #endif

    var body: some View {
        Group {
            if model.fullScreen {
                photoColumn
            } else {
                switch showsFilmstrip ? filmstrip : nil {
                case .vertical:
                    HStack(spacing: 0) {
                        Filmstrip(app: model.app, current: model.asset.id, axis: .vertical, onSelect: onSelect)
                            .frame(width: 100)
                        Divider()
                        photoColumn
                    }
                case .horizontal:
                    VStack(spacing: 0) {
                        photoColumn
                        Divider()
                        Filmstrip(app: model.app, current: model.asset.id, axis: .horizontal, onSelect: onSelect)
                            .frame(height: 88)
                    }
                case nil:
                    photoColumn
                }
            }
        }
        .background(Theme.ground)
        .animation(.easeInOut(duration: 0.2), value: model.fullScreen)
        .animation(.easeInOut(duration: 0.2), value: showsFilmstrip)
        .inspector(isPresented: Binding(
            get: { showInspector && !model.fullScreen },
            set: { if !model.fullScreen { showInspector = $0 } }
        )) {
            EditorInspector(model: model)
                .inspectorColumnWidth(min: 320, ideal: 340, max: 360)
        }
        // Crop and Retouch live in the inspector, so it opens for them.
        .onChange(of: model.isCropping || model.isRetouching) { _, tool in
            if tool { showInspector = true }
        }
        .toolbar { toolbar }
        .navigationTitle(model.filename)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(model.fullScreen ? .hidden : .visible, for: .navigationBar)
        .statusBarHidden(model.fullScreen)
        #else
        // The window's own title, with the camera and decoder below it, is the only title:
        // the toolbar's center has just the status and job pill. (Removing the window
        // title instead left the window without a name for VoiceOver and the Window menu.)
        .navigationSubtitle(model.isRedecoding ? "Re-decoding RAW \(model.info?.decoderVersion ?? "")" : model.badge)
        .onExitCommand { if model.fullScreen { model.fullScreen = false } }
        #endif
        .overlay(alignment: .bottom) { ToastView(message: model.app.toast).padding(.bottom, 60) }
        .animation(.default, value: model.app.toast)
        .sheet(isPresented: $model.showExport) { ExportSheet(model: model).frame(minWidth: 420, minHeight: 360) }
        .sheet(isPresented: $model.showSavedImage) { SavedImageSheet(model: model).frame(minWidth: 420, minHeight: 460) }
        .sheet(isPresented: $model.showPaste) {
            if let clip = model.app.clipboard {
                PasteSheet(clip: clip, count: 1) { tools, mode in model.paste(clip, tools: tools, mode: mode) }
                    .frame(minWidth: 420, minHeight: 480)
            }
        }
    }

    private var photoColumn: some View {
        VStack(spacing: 0) {
            // The inspector has the histogram.
            PhotoCanvas(model: model, showsHistogram: false)
            if !model.fullScreen {
                ProgressLine(active: model.isRedecoding || model.phase == .decoding || model.isOpening)
                viewBar
            }
        }
    }

    private var viewBar: some View {
        // Every control stays on screen: where the labels don't fit (iPhone Duo's inner
        // screen sideways, narrow Split View), the buttons drop to icons instead of scrolling.
        // The view toggles lose their labels first; Crop, Retouch and History keep theirs
        // as long as they can, since their icons alone don't say much.
        ViewThatFits(in: .horizontal) {
            viewBarContent(compact: false, iconViews: false, iconTools: false)
            viewBarContent(compact: true, iconViews: true, iconTools: false)
            viewBarContent(compact: true, iconViews: true, iconTools: true)
        }
        .font(.subheadline)
        .frame(height: 48)
        .background(Theme.panel)
    }

    private func viewBarContent(compact: Bool, iconViews: Bool, iconTools: Bool) -> some View {
        HStack(spacing: compact ? 10 : 14) {
            if let filmstrip {
                Toggle(isOn: $showsFilmstrip) {
                    viewBarLabel("Filmstrip", systemImage: filmstrip == .vertical ? "sidebar.leading" : "rectangle.bottomthird.inset.filled", iconOnly: true)
                }
                .toggleStyle(.button)
                .fixedSize()
                .help(showsFilmstrip ? "Hide the filmstrip, for a bigger photo\(Self.filmstripShortcut)" : "Show the filmstrip\(Self.filmstripShortcut)")
                .accessibilityLabel(showsFilmstrip ? "Hide filmstrip" : "Show filmstrip")
                .accessibilityIdentifier("view.filmstrip")
            }
            Picker("Zoom", selection: Binding(
                get: {
                    switch model.zoom {
                    case .fit: 0
                    case .actual(let scale): abs(scale - 1) < 0.005 ? 1 : -1
                    }
                },
                set: { model.zoom = $0 == 0 ? .fit : .actual(scale: 1) }
            )) {
                Text("Fit").tag(0)
                Text("100%").tag(1)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: compact ? 120 : 140)
            .accessibilityIdentifier("view.zoom")
            let drawableSize = model.viewport.drawableSize.width > 0 ? model.viewport.drawableSize : model.renderer.lastDrawableSize
            Text("\(Int((model.zoomScale(drawableSize: drawableSize) * 100).rounded()))%")
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.textSecondary)
                .frame(minWidth: 40, alignment: .leading)
                .fixedSize()
                .accessibilityIdentifier("view.zoomPercent")
            Toggle(isOn: $model.showClipping) { viewBarLabel("Clipping", systemImage: "exclamationmark.triangle", iconOnly: iconViews) }
                .toggleStyle(.button)
                .fixedSize()
                .help("Show clipped highlights in red and shadows in blue (J)")
                .accessibilityIdentifier("view.clipping")
            Toggle(isOn: $model.splitView) { viewBarLabel("Split", systemImage: "rectangle.split.2x1", iconOnly: iconViews) }
                .toggleStyle(.button)
                .fixedSize()
                .help("Before and after side by side, with a divider to drag")
                .accessibilityIdentifier("view.split")
            Menu {
                Section("Canvas background") {
                    CanvasBackgroundPicker()
                        .pickerStyle(.inline)
                        .labelsHidden()
                }
                Section("Interface") {
                    InterfaceThemePicker()
                        .pickerStyle(.inline)
                        .labelsHidden()
                }
            } label: {
                viewBarLabel("Background", systemImage: "circle.lefthalf.filled", iconOnly: iconViews)
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .help("The color around the photo, and the interface's")
            .accessibilityIdentifier("view.background")
            // On while their tools are in the inspector; turning one off is Done.
            Toggle(isOn: Binding(get: { model.isCropping }, set: { on in
                if on { model.isRetouching = false }
                model.isCropping = on
            })) {
                viewBarLabel("Crop", systemImage: "crop.rotate", iconOnly: iconTools)
            }
            .toggleStyle(.button)
            .fixedSize()
            .disabled(model.phase != .ready)
            .help("Crop, straighten, rotate and fix perspective")
            .accessibilityIdentifier("view.crop")
            Toggle(isOn: Binding(get: { model.isRetouching }, set: { on in
                if on { model.isCropping = false }
                model.isRetouching = on
            })) {
                viewBarLabel("Retouch", systemImage: "bandage", iconOnly: iconTools)
            }
            .toggleStyle(.button)
            .fixedSize()
            .disabled(model.phase != .ready)
            .help("Remove, heal or clone spots")
            .accessibilityIdentifier("view.retouch")
            Spacer(minLength: compact ? 4 : 8)
            Button { showHistory.toggle() } label: {
                viewBarLabel("History · \(max(model.history.count - 1, 0))", systemImage: "clock.arrow.circlepath", iconOnly: iconTools)
            }
                .fixedSize()
                .help("Every change since the photo opened; click one to go back to it")
                .popover(isPresented: $showHistory) {
                    HistoryList(model: model).frame(width: 280, height: 380)
                }
                .accessibilityIdentifier("view.history")
        }
        .padding(.horizontal)
    }

    /// A view bar control's label: its title where there's room, and a full touch
    /// target either way. The frame has to be inside the label: one outside a button
    /// doesn't grow what it takes touches on.
    private func viewBarLabel(_ title: String, systemImage: String, iconOnly: Bool) -> some View {
        Label(title, systemImage: systemImage)
            .iconOnlyLabels(iconOnly)
            .frame(minWidth: Theme.minTouch, minHeight: Theme.minTouch)
            .contentShape(Rectangle())
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        #if os(iOS)
        ToolbarItemGroup(placement: .topBarLeading) {
            Button("Undo", systemImage: "arrow.uturn.backward") { model.undo() }
                .disabled(!model.canUndo)
                .accessibilityIdentifier("toolbar.undo")
            Button("Redo", systemImage: "arrow.uturn.forward") { model.redo() }
                .disabled(!model.canRedo)
                .accessibilityIdentifier("toolbar.redo")
        }
        #else
        ToolbarItemGroup(placement: .navigation) {
            Button("Undo", systemImage: "arrow.uturn.backward") { model.undo() }
                .disabled(!model.canUndo)
                .help(model.undoLabel.map { "Undo \($0) (⌘Z)" } ?? "Undo (⌘Z)")
                .accessibilityIdentifier("toolbar.undo")
            Button("Redo", systemImage: "arrow.uturn.forward") { model.redo() }
                .disabled(!model.canRedo)
                .help(model.redoLabel.map { "Redo \($0) (⇧⌘Z)" } ?? "Redo (⇧⌘Z)")
                .accessibilityIdentifier("toolbar.redo")
        }
        #endif
        #if os(macOS)
        // The window's title has the filename; the center holds only what's going on, and
        // only while something is (an empty item still gets a glass capsule).
        if model.previewStatus != nil || JobTrayPill.hasJobs(model.app.jobs) {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 12) {
                    PreviewStatusIndicator(model: model, showsLabel: true)
                    JobTrayPill(jobs: model.app.jobs)
                }
                .environment(\.interfaceTheme, interfaceTheme)
                // macOS 27 clips toolbar items to their glass capsule; the padding keeps
                // the pill's edge inside it.
                .padding(.horizontal, 10)
            }
        }
        #else
        ToolbarItem(placement: .principal) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(model.isRedecoding ? "Re-decoding RAW \(model.info?.decoderVersion ?? "")" : model.filename)
                        .font(.headline)
                        .lineLimit(1)
                    Text(model.badge).font(.caption).foregroundStyle(interfaceTheme.textSecondaryColor)
                }
                .accessibilityIdentifier("editor.title")
                PreviewStatusIndicator(model: model, showsLabel: true)
                // Shows while jobs run, or finished ones are left to look at; an idle
                // "No jobs running" only took room.
                JobTrayPill(jobs: model.app.jobs)
            }
            .environment(\.interfaceTheme, interfaceTheme)
            // Toolbar items clip to their glass capsule; without room inside, the title's
            // first letters and the pill's edge were cut off.
            .padding(.horizontal, 10)
        }
        #endif
        ToolbarItemGroup(placement: .primaryAction) {
            #if os(macOS)
            // The Mac explains in the tooltip and on a right-click; a press-and-hold
            // menu in a Mac toolbar reads as a button with no action.
            Button { model.copyEdits() } label: {
                Label("Copy Edits", systemImage: "doc.on.doc")
                    .opacity(model.copyState.isBlocked ? 0.5 : 1)
            }
            .help("\(model.copyExplanation) (⇧⌘C)")
            .contextMenu { Text(model.copyExplanation) }
            .accessibilityIdentifier("toolbar.copy")
            #else
            CopyEditsMenu(model: model) {
                Label("Copy Edits", systemImage: "doc.on.doc")
            }
            .accessibilityIdentifier("toolbar.copy")
            #endif
            Button("Paste Edits", systemImage: "doc.on.clipboard") { model.showPaste = true }
                .disabled(model.app.clipboard == nil)
                .help(model.app.clipboard == nil ? "Paste edits: copy a photo's edits first" : "Paste the copied edits onto this photo (⇧⌘V)")
                .accessibilityIdentifier("toolbar.paste")
            Toggle(isOn: $model.compare) { Label("Before / After", systemImage: "square.split.2x1") }
                .help("Show the photo before editing (\\)")
                .accessibilityIdentifier("toolbar.compare")
            EditorMoreMenu(model: model, pasting: $model.showPaste, inToolbar: true)
                .environment(\.interfaceTheme, interfaceTheme)
            Button("Export", systemImage: "square.and.arrow.up") { model.showExport = true }
                .buttonStyle(.borderedProminent)
                // Toolbars host tint/foreground outside custom SwiftUI environment entries on
                // iPad/Mac, so pass concrete theme colors here to keep Export in Gray's amber.
                .tint(interfaceTheme.accentColor)
                .foregroundStyle(interfaceTheme.onAccentColor)
                .disabled(model.phase != .ready)
                // The one action that finishes a photo says what it does, not only an icon.
                .labelStyle(.titleAndIcon)
                .help("Save or share a copy (⌘E)")
                .accessibilityIdentifier("toolbar.export")
            Button(showInspector ? "Hide Inspector" : "Show Inspector", systemImage: "sidebar.trailing") { showInspector.toggle() }
                .help(showInspector ? "Hide the editing panel (⌃⌘I)" : "Show the editing panel (⌃⌘I)")
        }
    }
}

/// Tab picker, histogram and the active panel; or the Crop or Retouch tools, which
/// take it over while they're on (beside the photo, not under it, so it stays big).
struct EditorInspector: View {
    @Bindable var model: EditorModel
    @Environment(\.interfaceTheme) private var interfaceTheme

    var body: some View {
        if model.isCropping || model.isRetouching {
            toolPanel
        } else {
            tabs
        }
    }

    private var toolPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(model.isCropping ? "Crop" : "Retouch")
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
                .padding([.horizontal, .top])
                .padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
            Group {
                if model.isCropping {
                    // CropTools scrolls its own controls and keeps Reset and Done in view.
                    CropTools(model: model) { model.isCropping = false }
                } else {
                    RetouchTools(model: model, pinsFooterToBottom: true) { model.isRetouching = false }
                }
            }
            .padding([.horizontal, .bottom])
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .background(Theme.panel)
        // A container of its own, so its buttons keep their identifiers.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("inspector.tool")
    }

    private var tabs: some View {
        VStack(spacing: 0) {
            #if os(macOS)
            InspectorTabStrip(selection: $model.tab)
                .padding([.horizontal, .top])
            #else
            // Icons fit seven tabs in the inspector's width; the name below says which is open.
            Picker("Tab", selection: $model.tab) {
                ForEach(EditorModel.Tab.allCases) { tab in
                    Image(systemName: tab.systemImage).accessibilityLabel(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding([.horizontal, .top])
            Text(model.tab.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
                .padding(.top, 4)
            #endif
            #if os(macOS)
            HistogramView(histogram: model.histogram)
                .frame(height: 70)
                .padding(interfaceTheme == .gray ? 6 : 0)
                .background(interfaceTheme == .gray ? Theme.controlWell : .clear, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(interfaceTheme == .gray ? Theme.divider : .clear, lineWidth: 0.5))
                .padding(.horizontal)
                .padding(.top, interfaceTheme == .gray ? 6 : 0)
            #endif
            PanelScroller(model: model) {
                if model.safeOpenRecovery != nil {
                    SafeOpenBanner(model: model)
                        .padding(.top, 8)
                }
                if let notice = model.foreignEdit {
                    Label(notice, systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(Theme.textSecondary)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.panelRaised, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.divider, lineWidth: 0.75))
                        .padding(.top, 8)
                        .accessibilityIdentifier("editNotice")
                }
                EditorPanel(model: model, tab: model.tab)
                    .padding(.bottom)
            }
            .padding(.horizontal)
        }
        .background(Theme.panel)
    }
}

#if os(macOS)
/// The Mac inspector's tabs, each with its icon and name, so every tab says what it
/// is without clicking through them (⌘1 to ⌘7 pick them from the keyboard).
struct InspectorTabStrip: View {
    @Binding var selection: EditorModel.Tab

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(EditorModel.Tab.allCases.enumerated()), id: \.element) { index, tab in
                let selected = tab == selection
                Button { selection = tab } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 14, weight: selected ? .semibold : .regular))
                            .frame(height: 16)
                        Text(tab.title)
                            .font(.caption2.weight(selected ? .semibold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .foregroundStyle(selected ? Theme.accent : Theme.textSecondary)
                    .background(selected ? Theme.panelRaised : .clear, in: RoundedRectangle(cornerRadius: 7))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("\(tab.title) (⌘\(index + 1))")
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("tab.\(tab.rawValue)")
            }
        }
        .padding(3)
        .background(Theme.controlWell, in: RoundedRectangle(cornerRadius: 9))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editor.tabs")
    }
}
#endif

/// Copy edits. It's never disabled: a tap copies, or says why it can't yet, and
/// pressing and holding (or the Mac's menu arrow) says what it copies.
struct CopyEditsMenu<Label: View>: View {
    let model: EditorModel
    @ViewBuilder var label: () -> Label

    var body: some View {
        Menu {
            Text(model.copyExplanation)
            Button("Copy Edits", systemImage: "doc.on.doc") { model.copyEdits() }
                .accessibilityIdentifier("copy.confirm")
        } label: {
            label()
                .opacity(model.copyState.isBlocked ? 0.5 : 1)
        } primaryAction: {
            model.copyEdits()
        }
        .menuIndicator(.hidden)
        .accessibilityHint("Press and hold to see what's copied")
    }
}

/// Shown when a photo opened in safe mode because a previous launch quit unexpectedly
/// while it was open. Lets the user restore or discard the edits without touching the
/// stored edit unless they act.
struct SafeOpenBanner: View {
    @Bindable var model: EditorModel
    @Environment(\.interfaceTheme) private var interfaceTheme
    @State private var showsAllSteps = false

    /// Recent steps shown before "Show all".
    private static let recentCount = 5

    var body: some View {
        if let recovery = model.safeOpenRecovery {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.accent)
                        .accessibilityHidden(true)
                    Text("LightEditor quit unexpectedly while this photo was open, so it opened without its edits. Restore or discard them, or start editing from the original to replace them.")
                        .font(.footnote)
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !recovery.steps.isEmpty {
                    stepList(recovery.steps)
                } else if recovery.tools.count > 1 {
                    toolList(recovery.tools)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        restoreButton
                        discardButton
                        Spacer(minLength: 0)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        restoreButton
                        discardButton
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.panelRaised, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.accent.opacity(interfaceTheme == .gray ? 0.65 : 0.4), lineWidth: 1))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("safeOpen.banner")
        }
    }

    private var restoreButton: some View {
        let left = model.recoveryExcludedSteps.count + model.recoveryExcludedTools.count
        return Button(left == 0 ? "Restore edits" : "Restore the rest") { model.restoreSafeOpenEdits() }
            .buttonStyle(AccentButtonStyle())
            .accessibilityIdentifier("safeOpen.restore")
    }

    /// The draft's steps, newest first: whatever was done last is the likeliest cause,
    /// so it's the one at the top to untick.
    private func stepList(_ steps: [DraftHistory.Step]) -> some View {
        let newestFirst = Array(steps.enumerated().reversed())
        let shown = showsAllSteps ? newestFirst : Array(newestFirst.prefix(Self.recentCount))
        return VStack(alignment: .leading, spacing: 0) {
            Text("If something you did last made it quit, untick it and restore the rest.")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 4)
            ForEach(shown, id: \.offset) { index, step in
                checkRow(
                    title: step.label,
                    detail: step.tools.first.map { "\($0.group.displayName) · \(step.date.formatted(.relative(presentation: .named)))" }
                        ?? step.date.formatted(.relative(presentation: .named)),
                    included: !model.recoveryExcludedSteps.contains(index),
                    id: "safeOpen.step.\(steps.count - 1 - index)"
                ) {
                    if model.recoveryExcludedSteps.contains(index) {
                        model.recoveryExcludedSteps.remove(index)
                    } else {
                        model.recoveryExcludedSteps.insert(index)
                    }
                }
            }
            if steps.count > Self.recentCount {
                Button(showsAllSteps ? "Show recent only" : "Show all \(steps.count) steps") { showsAllSteps.toggle() }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .buttonStyle(.plain)
                    .frame(minHeight: Theme.minTouch)
                    .accessibilityIdentifier("safeOpen.showAll")
            }
        }
    }

    /// For an edit recovered without steps (a saved edit, or a draft from an older
    /// version): the tools it uses, to leave one out.
    private func toolList(_ tools: [EditTool]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("If one of these made it quit, untick it and restore the rest.")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 4)
            ForEach(tools) { tool in
                checkRow(
                    title: tool.displayName,
                    detail: tool.group.tools.count > 1 ? tool.group.displayName : nil,
                    included: !model.recoveryExcludedTools.contains(tool),
                    id: "safeOpen.tool.\(tool.rawValue)"
                ) {
                    if model.recoveryExcludedTools.contains(tool) {
                        model.recoveryExcludedTools.remove(tool)
                    } else {
                        model.recoveryExcludedTools.insert(tool)
                    }
                }
            }
        }
    }

    private func checkRow(title: String, detail: String?, included: Bool, id: String, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            HStack(spacing: 10) {
                Image(systemName: included ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(included ? Theme.accent : Theme.textSecondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.subheadline)
                        .foregroundStyle(included ? Theme.textPrimary : Theme.textSecondary)
                        .strikethrough(!included, color: Theme.textSecondary)
                        .lineLimit(2)
                    if let detail {
                        Text(detail).font(.caption).foregroundStyle(Theme.textSecondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: Theme.minTouch)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(included ? .isSelected : [])
        .accessibilityHint(included ? "Restored. Tap to leave it out." : "Left out. Tap to restore it.")
        .accessibilityIdentifier(id)
    }

    private var discardButton: some View {
        Button(role: .destructive) {
            model.discardSafeOpenEdits()
        } label: {
            Text("Discard")
                .font(.body.weight(.medium))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 16)
                .frame(minHeight: Theme.minTouch)
                .background(interfaceTheme == .gray ? Theme.controlWell : Theme.panel, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.divider, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("safeOpen.discard")
    }
}

/// The control panel's scroll view. Each tab opens at its top, and it scrolls to
/// `EditorModel.panelScrollTarget` when one is set.
struct PanelScroller<Content: View>: View {
    let model: EditorModel
    @ViewBuilder let content: Content

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView { content }
                .onChange(of: model.panelScrollTarget, initial: true) { _, target in
                    guard let target else { return }
                    Task {
                        // After the tab's content has laid out.
                        try? await Task.sleep(for: .milliseconds(300))
                        proxy.scrollTo(target, anchor: .top)
                        model.panelScrollTarget = nil
                    }
                }
        }
        .id(model.tab)  // Each tab opens at its top.
    }
}

/// History steps, newest first, plus snapshots.
struct HistoryList: View {
    let model: EditorModel

    var body: some View {
        List {
            Group {
                Section {
                    Button("Take snapshot", systemImage: "camera.on.rectangle") { model.takeSnapshot() }
                }
                if !model.snapshots.isEmpty {
                    Section("Snapshots") {
                        ForEach(model.snapshots) { step in
                            Button(step.label) { model.jump(to: step) }
                        }
                    }
                }
                Section("History") {
                    ForEach(Array(model.history.enumerated()).reversed(), id: \.element.id) { index, step in
                        Button {
                            model.jump(to: step)
                        } label: {
                            HStack {
                                Text(step.label).foregroundStyle(index == model.historyIndex ? Theme.accent : Theme.textPrimary)
                                Spacer()
                                if index == model.historyIndex { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .themedListRows()
        }
        .themedSheetList()
        .themedSheetSurface()
    }
}

/// Thumbnails of the current album for quick switching.
struct Filmstrip: View {
    enum Axis { case vertical, horizontal }

    let app: AppModel
    let current: String
    let axis: Axis
    let onSelect: (PhotoAsset) -> Void

    var body: some View {
        let size: CGFloat = axis == .vertical ? 84 : 72
        ScrollViewReader { proxy in
            ScrollView(axis == .vertical ? .vertical : .horizontal) {
                if axis == .vertical {
                    LazyVStack(spacing: 6) { tiles(size: size) }.padding(8)
                } else {
                    LazyHStack(spacing: 6) { tiles(size: size) }.padding(8)
                }
            }
            .onAppear { proxy.scrollTo(current, anchor: .center) }
            .onChange(of: current) { withAnimation { proxy.scrollTo(current, anchor: .center) } }
        }
        .background(Theme.panel)
    }

    private func tiles(size: CGFloat) -> some View {
        let assets = app.assets
        return ForEach(0..<assets.count, id: \.self) { index in
            let asset = assets[index]
            Button { onSelect(asset) } label: {
                AssetThumbnail(app: app, asset: asset, side: size)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.accent, lineWidth: asset.id == current ? 2.5 : 0))
            }
            .buttonStyle(.plain)
            .id(asset.id)
            .accessibilityLabel(asset.id == current ? "\(asset.id), open" : asset.id)
            .accessibilityIdentifier("filmstrip.\(index)")
        }
    }
}

/// A small spinner by the title while the on-screen preview is catching up: a
/// quick low-resolution frame during a drag, or detail still decoding when zoomed
/// in. Saving and exporting the full image show in the job tray instead.
struct PreviewStatusIndicator: View {
    let model: EditorModel
    var showsLabel = false

    var body: some View {
        if let status = model.previewStatus {
            let text = switch status {
            case .refining: "Refining preview"
            case .loadingDetail: "Loading detail"
            }
            HStack(spacing: 4) {
                ProgressView()
                    .controlSize(.mini)
                if showsLabel {
                    Text(text)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .help(text)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
            .accessibilityIdentifier("editor.previewStatus")
            .transition(.opacity)
        }
    }
}

private extension View {
    /// Icon-only labels when space is short; titles stay as accessibility labels.
    @ViewBuilder func iconOnlyLabels(_ iconOnly: Bool) -> some View {
        if iconOnly { labelStyle(.iconOnly) } else { self }
    }
}
