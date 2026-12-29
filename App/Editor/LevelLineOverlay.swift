import EditorCore
import SwiftUI

/// Level by line, in Crop: two points placed along something that should be level or
/// upright, and the photo straightens to match.
extension EditorModel {
    /// Whether the photo takes touches for placing the line's points.
    var drawsLevelLine: Bool {
        isDrawingLevelLine && isCropping && !editingCorners && phase == .ready && !compare
    }

    func toggleLevelLine() {
        isDrawingLevelLine.toggle()
        if isDrawingLevelLine { splitView = false }
    }

    /// Refreshes the loupe for the point being placed. The work runs off the main
    /// thread, one at a time, and only the latest point waits.
    func refreshLevelLoupe(at point: NormalizedPoint, pointsWide: CGFloat, span: CGFloat) {
        levelLoupeWaiting = (point, pointsWide, span)
        guard levelLoupeTask == nil else { return }
        levelLoupeTask = Task { [weak self] in
            while let self, let next = self.levelLoupeWaiting, let shown = self.renderer.image {
                self.levelLoupeWaiting = nil
                let image = UncheckedImage(shown)
                let loupe = await Task.detached(priority: .userInitiated) {
                    Self.loupeImage(image.image, at: next.point, pointsWide: next.pointsWide, span: next.span).map(SendableImage.init)
                }.value
                if self.isDrawingLevelLine, let loupe { self.levelLoupe = loupe }
            }
            self?.levelLoupeTask = nil
        }
    }

    /// Straightens so the line from `a` to `b` (points on the photo as shown, in view
    /// points) is level or upright, whichever it's nearer, as one undo step.
    func level(from a: CGPoint, to b: CGPoint) {
        guard let found = LevelLine.correction(from: a, to: b) else {
            app.showToast("Those points are too close · Place them farther apart")
            return
        }
        let geometry = LevelLine.leveling(crop, by: found.degrees)
        isDrawingLevelLine = false
        updateRecipe(String(format: "Level by line %+.1f°", found.degrees)) { recipe, stamp in
            recipe.set(.crop, .crop(geometry), at: stamp)
        }
        app.showToast(String(format: "Made it %@ · %+.1f°", found.orientation.displayName, found.degrees))
    }
}

/// Places the two points. A finger moves a loupe that sits above it, as in the tone
/// picker, and the point lands under the loupe's crosshair when the finger lifts; a
/// tap places it right there. After the first point, a line follows to the second,
/// and the loupe shows the turn it would make. Two fingers zoom and pan.
struct LevelLineOverlay: View {
    let model: EditorModel
    let viewSize: CGSize
    @Environment(\.displayScale) private var displayScale

    /// The first point, on the photo, so it stays put while the photo zooms and pans.
    @State private var first: NormalizedPoint?
    /// Where the point being placed is, in view points, while a finger is down.
    @State private var aim: CGPoint?

    private static let loupeSize: CGFloat = 104
    private static let loupeZoom: CGFloat = 3
    #if os(iOS)
    private static let loupeLift: CGFloat = loupeSize / 2 + 30
    #else
    private static let loupeLift: CGFloat = 0
    #endif

    private var frame: CGRect { model.photoFrame(in: viewSize) }

    private func onScreen(_ point: NormalizedPoint) -> CGPoint {
        CGPoint(x: frame.minX + point.x * frame.width, y: frame.minY + point.y * frame.height)
    }

    private func onPhoto(_ point: CGPoint) -> NormalizedPoint {
        NormalizedPoint(x: (point.x - frame.minX) / frame.width, y: (point.y - frame.minY) / frame.height)
    }

    var body: some View {
        ZStack {
            input
                .accessibilityLabel(first == nil
                    ? "Level by line. Place a point on something that should be level or upright."
                    : "Level by line. Now place the other end.")
                .accessibilityIdentifier("levelLine.canvas")
            line
            if let first {
                marker.position(onScreen(first))
            }
            if let aim {
                marker.position(aim)
                loupe(at: aim)
            }
        }
        .frame(width: viewSize.width, height: viewSize.height)
        .sensoryFeedback(.selection, trigger: first != nil)
    }

    // MARK: Touches

    private func moved(_ point: CGPoint) {
        guard frame.width > 0, frame.height > 0 else { return }
        // Stops at the photo's edges; a finger can go on past them to reach the bottom.
        let lifted = CGPoint(x: min(max(point.x, frame.minX), frame.maxX),
                             y: min(max(point.y - Self.loupeLift, frame.minY), frame.maxY))
        aim = lifted
        model.refreshLevelLoupe(at: onPhoto(lifted), pointsWide: frame.width, span: Self.loupeSize / Self.loupeZoom)
    }

    private func ended() {
        guard let aim else { return }
        self.aim = nil
        place(aim)
    }

    private func place(_ point: CGPoint) {
        guard frame.contains(point) || frame.insetBy(dx: -1, dy: -1).contains(point) else { return }
        if let first {
            let start = onScreen(first)
            self.first = nil
            model.level(from: start, to: point)
        } else {
            first = onPhoto(point)
        }
    }

    @ViewBuilder
    private var input: some View {
        #if os(iOS)
        CanvasInput(handlers: CanvasInputHandlers(
            paintBegan: moved,
            paintMoved: moved,
            paintEnded: { _ in ended() },
            paintCancelled: { aim = nil },
            tapped: place,
            zoomBegan: { model.beginCanvasZoom(at: $0, displayScale: displayScale) },
            zoomChanged: { model.changeCanvasZoom(scale: $0, center: $1, displayScale: displayScale) },
            zoomEnded: { model.endCanvasZoom() },
            paintsOnHold: true
        ))
        #else
        Color.clear
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { moved($0.location) }
                    .onEnded { _ in ended() }
            )
        #endif
    }

    // MARK: Drawing

    /// From the first point to the one being placed, carried on faintly across the
    /// photo so it's easy to lay along a long edge.
    @ViewBuilder
    private var line: some View {
        if let first, let aim {
            let start = onScreen(first)
            let dx = aim.x - start.x, dy = aim.y - start.y
            let length = max(hypot(dx, dy), 1)
            let reach = hypot(frame.width, frame.height)
            let ux = dx / length, uy = dy / length
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: start.x - ux * reach, y: start.y - uy * reach))
                    path.addLine(to: CGPoint(x: start.x + ux * reach, y: start.y + uy * reach))
                }
                .stroke(.white.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
                Path { path in
                    path.move(to: start)
                    path.addLine(to: aim)
                }
                .stroke(Theme.accent, lineWidth: 2)
                .shadow(color: .black.opacity(0.7), radius: 1.5)
            }
            .clipShape(Rectangle().path(in: frame))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private var marker: some View {
        Circle()
            .strokeBorder(.white, lineWidth: 2)
            .background(Circle().fill(Theme.accent.opacity(0.5)))
            .frame(width: 14, height: 14)
            .shadow(color: .black.opacity(0.8), radius: 1.5)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// The photo under the point being placed, magnified, with a crosshair on the
    /// point. With the first point down, it reads the turn the line would make.
    private func loupe(at point: CGPoint) -> some View {
        let half = Self.loupeSize / 2
        let center = CGPoint(x: min(max(point.x, half + 4), max(viewSize.width - half - 4, half + 4)),
                             y: min(max(point.y, half + 4), max(viewSize.height - half - 4, half + 4)))
        let turn = first.flatMap { LevelLine.correction(from: onScreen($0), to: point) }
        return ZStack {
            Circle().fill(.black)
            if let image = model.levelLoupe?.image {
                Image(decorative: image, scale: 1).resizable().interpolation(.medium)
            }
            Path { path in
                path.move(to: CGPoint(x: half, y: half - 12)); path.addLine(to: CGPoint(x: half, y: half + 12))
                path.move(to: CGPoint(x: half - 12, y: half)); path.addLine(to: CGPoint(x: half + 12, y: half))
            }
            .stroke(.white, lineWidth: 1)
            .shadow(color: .black, radius: 1)
            if let turn {
                Text(String(format: "%+.1f°", turn.degrees))
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.black.opacity(0.65), in: Capsule())
                    .foregroundStyle(.white)
                    .offset(y: half - 18)
            }
        }
        .frame(width: Self.loupeSize, height: Self.loupeSize)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(.white, lineWidth: 2))
        .shadow(color: .black.opacity(0.5), radius: 6, y: 2)
        .position(center)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Says what to do while placing the line, with the way out. Stands in for the
/// camera badge, as the tone picker's bar does.
struct LevelLineBar: View {
    let model: EditorModel

    var body: some View {
        HStack(spacing: 8) {
            Text("Place two points along something level or upright")
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .foregroundStyle(.white)
            Button { model.isDrawingLevelLine = false } label: {
                Text("Cancel").fontWeight(.semibold).foregroundStyle(Theme.accent).touchTarget(layoutHeight: 28)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .accessibilityIdentifier("levelLine.cancel")
        }
        .font(.caption.weight(.medium))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.leading, 12).padding(.trailing, 6)
        .padding(.vertical, 2)
        .background(.black.opacity(0.65), in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("levelLine.bar")
    }
}
