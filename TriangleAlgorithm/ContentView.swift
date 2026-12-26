import SwiftUI
import Photos

@main struct TriangulographyApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .macWindowFrame()
        }
        .macDefaultSize()
        .commands {
            TraceMenuCommands()
        }
    }
}

// MARK: - Menu bar commands

/// The actions the menu bar can trigger on the frontmost canvas. The
/// canvas publishes these through the focused scene so the commands
/// stay in sync with its state (Run vs. Stop, what can be undone).
struct TraceCommands {
    var runTitle: String
    var runEnabled: Bool
    var run: () -> Void
    var clearEnabled: Bool
    var clearAll: () -> Void
    var restart: () -> Void
    var randomExample: () -> Void
    var ambient: () -> Void
    var openSettings: () -> Void
    var openHelp: () -> Void
}

struct TraceCommandsKey: FocusedValueKey {
    typealias Value = TraceCommands
}

extension FocusedValues {
    var traceCommands: TraceCommands? {
        get { self[TraceCommandsKey.self] }
        set { self[TraceCommandsKey.self] = newValue }
    }
}

/// Menu bar items with the shortcuts a Mac (or iPad with a keyboard)
/// user expects: Run/Stop, Clear, Restart, Settings, and Help.
struct TraceMenuCommands: Commands {
    @FocusedValue(\.traceCommands) private var commands

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { commands?.openSettings() }
                .keyboardShortcut(",")
                .disabled(commands == nil)
        }
        // The canvas has no document-style undo, so the stock Undo/Redo
        // items would be dead; drop them rather than show disabled items.
        CommandGroup(replacing: .undoRedo) { }
        CommandMenu("Trace") {
            Button(commands?.runTitle ?? "Run") { commands?.run() }
                .keyboardShortcut("r")
                .disabled(commands?.runEnabled != true)
            Button("Random Example") { commands?.randomExample() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(commands == nil)
            Divider()
            Button("Clear All Points") { commands?.clearAll() }
                .keyboardShortcut(.delete)
                .disabled(commands?.clearEnabled != true)
            Button("Restart…") { commands?.restart() }
                .keyboardShortcut(.delete, modifiers: [.command, .shift])
                .disabled(commands == nil)
            Divider()
            Button("Ambient Mode") { commands?.ambient() }
                .disabled(commands == nil)
        }
        CommandGroup(replacing: .help) {
            Button("Triangulography Help") { commands?.openHelp() }
                .keyboardShortcut("?")
                .disabled(commands == nil)
        }
    }
}

extension Scene {
    /// A roomy first window on the Mac; iOS windows fill the screen anyway.
    @SceneBuilder func macDefaultSize() -> some Scene {
#if os(macOS)
        defaultSize(width: 1000, height: 760)
#else
        self
#endif
    }
}

extension View {
    /// Keeps the Mac window large enough for the mode picker, the control
    /// bar, and a usable canvas; a no-op on iOS.
    @ViewBuilder func macWindowFrame() -> some View {
#if os(macOS)
        frame(minWidth: 680, minHeight: 600)
#else
        self
#endif
    }
}

// MARK: - Geometry helpers

nonisolated func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
    hypot(a.x - b.x, a.y - b.y)
}

/// The point on segment [a, b] closest to `target`.
nonisolated func closestPointOnSegment(from a: CGPoint, to b: CGPoint, target: CGPoint) -> CGPoint {
    let dx = b.x - a.x
    let dy = b.y - a.y
    let lengthSquared = dx * dx + dy * dy
    guard lengthSquared > 0 else { return a }
    let t = ((target.x - a.x) * dx + (target.y - a.y) * dy) / lengthSquared
    let clamped = min(max(t, 0), 1)
    return CGPoint(x: a.x + clamped * dx, y: a.y + clamped * dy)
}

/// Convex hull via Andrew's monotone chain, for drawing the hull outline.
nonisolated func convexHull(of points: [CGPoint]) -> [CGPoint] {
    guard points.count >= 3 else { return points }
    let sorted = points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
    func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
    }
    var lower: [CGPoint] = []
    for p in sorted {
        while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 {
            lower.removeLast()
        }
        lower.append(p)
    }
    var upper: [CGPoint] = []
    for p in sorted.reversed() {
        while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 {
            upper.removeLast()
        }
        upper.append(p)
    }
    return lower.dropLast() + upper.dropLast()
}

/// True if `point` lies inside or on the boundary of the convex polygon `hull`.
nonisolated func isInsideConvexHull(_ point: CGPoint, hull: [CGPoint]) -> Bool {
    guard hull.count >= 3 else { return false }
    var sign: CGFloat = 0
    for i in hull.indices {
        let a = hull[i]
        let b = hull[(i + 1) % hull.count]
        let cross = (b.x - a.x) * (point.y - a.y) - (b.y - a.y) * (point.x - a.x)
        if cross != 0 {
            if sign == 0 {
                sign = cross > 0 ? 1 : -1
            } else if (cross > 0 ? 1 : -1) != sign {
                return false
            }
        }
    }
    return true
}

/// `point` unchanged if it's inside `hull`; otherwise the nearest point on
/// the hull's boundary.
nonisolated func clampToConvexHull(_ point: CGPoint, hull: [CGPoint]) -> CGPoint {
    guard hull.count >= 3 else { return hull.first ?? point }
    if isInsideConvexHull(point, hull: hull) { return point }
    var best = hull[0]
    var bestGap = CGFloat.greatestFiniteMagnitude
    for i in hull.indices {
        let candidate = closestPointOnSegment(from: hull[i], to: hull[(i + 1) % hull.count], target: point)
        let gap = distance(candidate, point)
        if gap < bestGap {
            bestGap = gap
            best = candidate
        }
    }
    return best
}

// MARK: - Triangle Algorithm (Kalantari)

/// How a trace ended. The three cases carry different evidentiary weight:
/// a convergence proves p is inside the hull, a witness proves it is
/// outside, and an exhausted run proves nothing either way.
enum TraceOutcome {
    /// The iterate got within epsilon of the query point.
    case converged
    /// No valid pivot remained (or no progress was possible), so the final
    /// iterate is a witness.
    case witness
    /// The iteration budget ran out before either proof.
    case exhausted
}

struct Trajectory: Identifiable {
    let id = UUID()
    let points: [CGPoint]
    /// What each step did: `steps[i]` carried the iterate from `points[i]`
    /// to `points[i + 1]`, naming the vertices it moved toward or away from.
    let steps: [TraceStep]
    let outcome: TraceOutcome
    /// Launched from a point of S inside the hull rather than from one of
    /// the scheme's iterates. Drawn like the others, but left out of the
    /// wedge fills, whose order follows the iterates around the hull.
    var fromInteriorPoint = false
    var converged: Bool { outcome == .converged }
    /// The vertex called out as each step's pivot.
    var pivots: [CGPoint] { steps.map(\.pivot) }
}

enum TriangleAlgorithm {
    /// Traces iterates from `start` toward query point `p` over the vertex set.
    /// Each step pivots on a vertex v with d(x, v) >= d(p, v) and moves to the
    /// point on segment [x, v] nearest to p. Stops with a witness if no pivot exists.
    /// One iteration from `x`: the best valid pivot and the point on
    /// segment [x, pivot] nearest to p. Nil when no pivot exists (x is a
    /// witness) — the shared kernel of `trace` and `stepCount`.
    nonisolated static func step(
        from x: CGPoint,
        vertices: [CGPoint],
        target p: CGPoint
    ) -> (next: CGPoint, pivotIndex: Int, gap: CGFloat)? {
        var best: (next: CGPoint, pivotIndex: Int, gap: CGFloat)? = nil
        for (index, v) in vertices.enumerated() where distance(x, v) >= distance(p, v) {
            let candidate = closestPointOnSegment(from: x, to: v, target: p)
            let gap = distance(candidate, p)
            if gap < (best?.gap ?? .greatestFiniteMagnitude) {
                best = (candidate, index, gap)
            }
        }
        return best
    }

    /// Traces iterates under the chosen step strategy. Every strategy stops
    /// the same way: converged within epsilon of p, a witness once no valid
    /// pivot (or no progress) remains, or exhausted at the iteration cap.
    nonisolated static func trace(
        from start: CGPoint,
        vertices: [CGPoint],
        target p: CGPoint,
        strategy: StepStrategy = .toward,
        blockSize: Int = 4,
        epsilon: CGFloat = 1.0,
        maxIterations: Int = 500
    ) -> (points: [CGPoint], steps: [TraceStep], outcome: TraceOutcome) {
        var solver = StepSolver(start: start, vertices: vertices, target: p,
                                strategy: strategy, blockSize: blockSize)
        var path = [start]
        var steps: [TraceStep] = []
        guard !vertices.isEmpty else { return (path, steps, .witness) }

        for _ in 0..<maxIterations {
            if solver.gap <= epsilon { return (path, steps, .converged) }
            // No pivot (or no progress possible): x is a witness.
            guard let step = solver.advance() else { return (path, steps, .witness) }
            path.append(solver.x)
            steps.append(step)
        }
        return (path, steps, solver.gap <= epsilon ? .converged : .exhausted)
    }

    /// Like `trace`, but only counts steps — cheap enough to sample many
    /// starting points, as the iteration-intensity field does.
    nonisolated static func stepCount(
        from start: CGPoint,
        vertices: [CGPoint],
        target p: CGPoint,
        strategy: StepStrategy = .toward,
        blockSize: Int = 4,
        epsilon: CGFloat = 1.0,
        maxIterations: Int = 150
    ) -> Int {
        guard !vertices.isEmpty else { return 0 }
        var solver = StepSolver(start: start, vertices: vertices, target: p,
                                strategy: strategy, blockSize: blockSize)
        for iteration in 0..<maxIterations {
            if solver.gap <= epsilon { return iteration }
            guard solver.advance() != nil else { return iteration }
        }
        return maxIterations
    }
}

/// A grid of triangle-algorithm step counts sampled across the canvas,
/// backing the iteration-intensity coloring mode and the partition mode.
struct IterationField {
    let cellSize: CGFloat
    let columns: Int
    let rows: Int
    let counts: [Int]
    let maxCount: Int

    /// Renders the sampled counts into a bitmap with one pixel per cell.
    /// Drawing it scaled up with interpolation smooths the gradient far
    /// beyond the sampling resolution. Unsampled cells stay transparent.
    func makeImage(baseColor: PlatformColor) -> CGImage? {
        let (red, green, blue, baseAlpha) = baseColor.rgbaComponents
        var pixels = [UInt8](repeating: 0, count: columns * rows * 4)
        for index in counts.indices {
            let steps = counts[index]
            guard steps >= 0 else { continue }
            let alpha = (0.05 + 0.95 * Double(steps) / Double(maxCount)) * baseAlpha
            func component(_ value: CGFloat) -> UInt8 {
                UInt8(max(0, min(255, value * alpha * 255)))
            }
            let offset = index * 4
            pixels[offset] = component(red)
            pixels[offset + 1] = component(green)
            pixels[offset + 2] = component(blue)
            pixels[offset + 3] = UInt8(max(0, min(255, alpha * 255)))
        }
        return pixels.withUnsafeMutableBytes { buffer in
            CGContext(data: buffer.baseAddress, width: columns, height: rows,
                      bitsPerComponent: 8, bytesPerRow: columns * 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
                .makeImage()
        }
    }
}

// MARK: - Content view

struct ContentView: View {
    /// The app's feature tiers, from a single demonstrated path up to the
    /// full generative canvas. Each mode reveals only the controls it needs.
    enum AppMode: String, CaseIterable, Identifiable {
        /// One triangle, one target, one start iterate — the algorithm
        /// itself, traced slowly with each pivot pointed out.
        case basic = "Basic"
        /// Many starting iterates at once. The coloring button picks how the
        /// run is shown: plain paths, palette-filled regions between them,
        /// or the iteration-intensity field.
        case paths = "Paths"
        /// Every point of the hull shaded in one color, its intensity set
        /// by how many iterations the algorithm needs from there.
        case partition = "Partition"

        var id: String { rawValue }

        /// What the picker and tutorials call the mode. The raw values stay
        /// as they were so saved preferences keep decoding.
        var title: String {
            switch self {
            case .basic: "Learn"
            case .paths: "Studio"
            case .partition: "Partition"
            }
        }

        /// The modes offered in the picker and the tutorials menu. Partition
        /// is hidden for now: Paths' iteration-intensity coloring shows the
        /// same picture, so the extra tab only duplicated it.
        static let visible: [AppMode] = [.basic, .paths]
    }

    enum DragTarget: Hashable {
        case query
        case hull(Int)
        case start(Int)
    }

    /// Preset outlines the vertex set S can be sampled from: random points
    /// scattered along the shape's boundary.
    enum ShapePreset: String, CaseIterable, Identifiable {
        case square = "Square"
        case circle = "Circle"
        case ellipse = "Ellipse"
        case diamond = "Diamond"
        case pentagon = "Pentagon"
        case hexagon = "Hexagon"
        case star = "Star"

        var id: String { rawValue }

        var symbol: String {
            switch self {
            case .square: "square"
            case .circle: "circle"
            case .ellipse: "oval"
            case .diamond: "diamond"
            case .pentagon: "pentagon"
            case .hexagon: "hexagon"
            case .star: "star"
            }
        }
    }

    /// The interactive walkthroughs, one flow per mode. Each step drives
    /// the real canvas and, where possible, advances on the user's own
    /// action — placing the third triangle point, a trace finishing, a
    /// wedge getting painted — with a Next button as the manual fallback.
    enum TutorialStep: Int, CaseIterable {
        // Basic: the algorithm itself, one slow trace at a time.
        case placeTriangle
        case dragTarget
        case runIt
        case watchTrace
        case readResult
        case tryOtherSide
        case explore
        // Paths: a whole set of starting iterates at once, then the
        // coloring button turns the paths into a painting.
        case pathsLoadShape
        case pathsWatch
        case pathsSchemes
        case pathsColoring
        case regionsWatch
        case regionsPaint
        case regionsThemes
        // Partition: the hull shaded by how many iterations each point needs.
        case partitionRun
        case partitionRead
        case partitionLive

        /// The mode whose walkthrough this step belongs to.
        var flow: AppMode {
            switch self {
            case .placeTriangle, .dragTarget, .runIt, .watchTrace,
                 .readResult, .tryOtherSide, .explore: .basic
            case .pathsLoadShape, .pathsWatch, .pathsSchemes, .pathsColoring,
                 .regionsWatch, .regionsPaint, .regionsThemes: .paths
            case .partitionRun, .partitionRead, .partitionLive: .partition
            }
        }

        static func first(for mode: AppMode) -> TutorialStep {
            switch mode {
            case .basic: .placeTriangle
            case .paths: .pathsLoadShape
            case .partition: .partitionRun
            }
        }

        /// The next step within the same flow; nil at the flow's end.
        var next: TutorialStep? {
            guard let candidate = TutorialStep(rawValue: rawValue + 1),
                  candidate.flow == flow else { return nil }
            return candidate
        }

        var indexInFlow: Int { rawValue - Self.first(for: flow).rawValue }
        var flowLength: Int { Self.allCases.filter { $0.flow == flow }.count }

        /// The step's instruction; result-dependent steps read the current
        /// membership verdict so the text matches what's on screen.
        func instruction(inside: Bool?) -> String {
            switch self {
            case .placeTriangle:
                "Tap three spots on the canvas. They become S — the corner points of a triangle."
            case .dragTarget:
                "The bullseye dot is the target p. Drag it anywhere — the algorithm will test whether p lies inside the triangle."
            case .runIt:
                "The small square is the starting iterate. The algorithm will walk it toward p, one pivot at a time. Press Run."
            case .watchTrace:
                "Watch each step: the ring marks the pivot — a corner at least as far from the iterate as from p — and the iterate slides along the dashed direction to the spot nearest p."
            case .readResult:
                inside == false
                    ? "The iterate stopped at a ✕ — a witness. No valid pivot was left, which proves p is outside the triangle; the red verdict pill up top says the same."
                    : "The iterate reached p, so p is inside the triangle — the green verdict pill up top confirms it."
            case .tryOtherSide:
                inside == false
                    ? "Now drag p inside the triangle and press Run again — this time the iterate should reach it."
                    : "Now drag p outside the triangle and press Run again — with no valid pivot left, the iterate stops as a ✕ witness."
            case .explore:
                "That's the whole algorithm! Switch to Studio up top to trace many starts at once, paint slices, or inspect iteration intensity. You can replay any walkthrough anytime from ? up top."
            case .pathsLoadShape:
                "Studio traces many starting iterates at once. Pick a point set from Shapes below — Circle is a great start — or tap points by hand and press Run."
            case .pathsWatch:
                "Every small square is a starting iterate. They all walk toward p at the same time, each picking its own pivots along the way."
            case .pathsSchemes:
                "Each path either reached p or stopped at a ✕ witness. Tap Style below to change the Starting iterates layout — Border, Corners, Points of S, Ring, Spiral, or Custom — then Run again."
            case .pathsColoring:
                "Everything updates live as you drag p or any vertex. Now turn the paths into art — open Style below and switch Look to Slices."
            case .regionsWatch:
                "The areas between neighboring paths now fill with your theme's colors. Press Run to watch each wedge sweep into place."
            case .regionsPaint:
                "Now paint by hand: open Style, tap Paint wedges on canvas, pick a color in the dock below, and tap any wedge to recolor it."
            case .regionsThemes:
                "Nice! Style also offers visual art themes, a custom palette editor, and Intensity shading. Tap Share up top to export your print, or ? anytime to revisit a tour."
            case .partitionRun:
                "Partition shades every point inside the hull by how many iterations it takes to reach p. Load a shape from Shapes below or tap your own points, then press Run."
            case .partitionRead:
                "One color, many shades: the deeper the tint, the more iterations the algorithm takes from that point. Pale regions converge almost at once."
            case .partitionLive:
                "Drag p and watch the shading reshape around it. Replay any walkthrough from ? up top."
            }
        }
    }

    /// Snapshot of editable canvas geometry and hand-painted wedges, used for
    /// both Undo history and preserving separate canvases across modes.
    struct CanvasSnapshot: Equatable {
        var hullPoints: [CGPoint]
        var queryPoint: CGPoint?
        var startPoints: [CGPoint]
        var wedgeOverrides: [Int: Color]
        var iterateScheme: IterateScheme
    }

    /// A rendered poster ready for previewing and the share sheet.
    /// The identity is stable so re-rendering at a new resolution updates
    /// the presented sheet in place instead of dismissing and re-presenting.
    struct PosterImage: Identifiable {
        var id: String { "poster" }
        let image: Image
        let platformImage: PlatformImage
        let pixelSize: CGSize
    }

    /// Render scale for poster export, as a multiple of the on-screen size.
    enum ExportResolution: String, CaseIterable, Identifiable {
        case standard = "2×"
        case high = "4×"
        case ultra = "8×"

        var id: String { rawValue }

        var scale: CGFloat {
            switch self {
            case .standard: 2
            case .high: 4
            case .ultra: 8
            }
        }
    }

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Namespace private var dockNamespace

    private var isAccessibilityText: Bool { dynamicTypeSize.isAccessibilitySize }

    @AppStorage("appMode") private var mode: AppMode = .basic
    @State private var hullPoints: [CGPoint] = []
    @State private var queryPoint: CGPoint? = nil
    @State private var hasUserEditedCanvas: Bool

    init(seedHullPoints: [CGPoint] = [], seedQueryPoint: CGPoint? = nil) {
        _hullPoints = State(initialValue: seedHullPoints)
        _queryPoint = State(initialValue: seedQueryPoint)
        _hasUserEditedCanvas = State(initialValue: !seedHullPoints.isEmpty)
    }
    @State private var trajectories: [Trajectory] = []
    @State private var runStart: Date? = nil
    @State private var isAnimating = false
    @State private var canvasSize: CGSize = .zero
    @State private var activeDrag: DragTarget? = nil
    @State private var dragResolved = false
    @State private var didRecordDragUndo = false
    @State private var selectedPoint: DragTarget? = nil
    @State private var undoStack: [CanvasSnapshot] = []
    @State private var savedCanvasByMode: [AppMode: CanvasSnapshot] = [:]
    @State private var showGuide = false
    @State private var showCustomize = false
    @State private var customizeTab: CustomizeTab = .style
    @State private var tutorialStep: TutorialStep? = nil
    /// The verdict of the run the tutorial is narrating, captured when the
    /// trace finishes so the step text doesn't flip while the user drags
    /// p around for the next step.
    @State private var tutorialVerdict: Bool? = nil
    @State private var palette: Palette = .mondrian
    @State private var showPaletteEditor = false
    @AppStorage("customPalette") private var customPaletteJSON = ""
    /// Shows the compact membership verdict pill beneath the top bar.
    /// On by default so the core inside/outside answer is always readable.
    @AppStorage("showVerdict") private var showVerdict = true
    /// Represents hull points as high-rise buildings, target p as Green Goblin,
    /// and iterates as Spider-Man.
    @AppStorage("useStoryIcons") private var useStoryIcons = false

    /// The iterate layout a coloring opens with — the single source for the
    /// launch, mode-switch, and coloring-switch paths. Palette slices start
    /// from the points of S so every wedge is anchored at a vertex; plain
    /// paths spread along the border. Intensity ignores iterates, so nil.
    private func defaultScheme(for coloring: ColoringMode) -> IterateScheme? {
        switch coloring {
        case .paths: .border
        case .palette: .pointsOfS
        case .intensity: nil
        }
    }

    /// How a Paths run is shown; chosen in Style and remembered across launches.
    @AppStorage("coloringMode") private var coloringMode: ColoringMode = .paths
    @State private var iterationField: IterationField? = nil
    @State private var fieldImage: CGImage? = nil
    @State private var fieldTask: Task<Void, Never>? = nil
    @State private var isBuildingField = false
    @State private var fieldProgress: Double = 0
    @State private var partitionField: IterationField? = nil
    @State private var partitionImage: CGImage? = nil
    @State private var iterateScheme: IterateScheme = .border
    /// The step rule every trace (and the intensity field) runs under.
    @AppStorage("stepStrategy") private var stepStrategy: StepStrategy = .toward
    /// Pairs per scan for the guarded block strategy.
    @AppStorage("blockSize") private var blockSize = 4
    @AppStorage("iterateCount") private var iterateCount = 8
    /// Studio: points of S that aren't hull corners launch their own
    /// trajectories, so no point sits idle on the canvas.
    @AppStorage("traceInteriorPoints") private var traceInteriorPoints = true
    @AppStorage("trajectoryLineWidth") private var trajectoryLineWidth = 4.0
    @AppStorage("hullLineWidth") private var hullLineWidth = 3.0
    @AppStorage("pointMarkerSize") private var pointMarkerSize = 6.0
    /// Asks before Restart wipes the canvas and resets every setting.
    @State private var showRestartConfirmation = false
    /// Basic mode's unified step walkthrough card; collapses back to the dock.
    @State private var showPivotExplanation = true
    /// Basic mode: reveal the trace one step per tap instead of on a timer.
    @AppStorage("basicManualStepping") private var manualStepping = false
    /// How many steps of a manual run have been taken so far.
    @State private var revealedSteps = 0
    /// The step the card (and the pivot demo) is showing once a run has
    /// finished and the user is paging through it.
    @State private var reviewedStep = 0
    @State private var startPoints: [CGPoint] = []
    @State private var isEditingIterates = false
    @State private var isPaintingWedges = false
    @State private var paintColor: Color = .orange
    /// User-picked wedge fills, keyed by wedge index. Painted on top of the
    /// palette's own coloring, and never cleared by theme or run changes —
    /// the user works on top of the existing canvas.
    @State private var wedgeOverrides: [Int: Color] = [:]
    @State private var showAddHullPointsAlert = false
    @State private var showOutsideHullWarning = false
    @State private var outsideHullWarningNonce = 0
    @State private var soundOn = true
    @State private var showBisector = false
    @State private var isAmbient = false
    @State private var poster: PosterImage? = nil
    @State private var exportResolution: ExportResolution = .high
    @State private var isRenderingPoster = false
    @State private var isSavingToPhotos = false
    @State private var didSaveToPhotos = false
    @State private var showSaveFailedAlert = false
    @State private var showPosterRenderFailedAlert = false
    @State private var soundEngine = SoundEngine()

    private var usesInspectorColumn: Bool {
        horizontalSizeClass == .regular
    }

    private var inspectorBinding: Binding<Bool> {
        Binding(
            get: { showCustomize && usesInspectorColumn },
            set: { showCustomize = $0 }
        )
    }

    private var customizeSheetBinding: Binding<Bool> {
        Binding(
            get: { showCustomize && !usesInspectorColumn },
            set: { showCustomize = $0 }
        )
    }

    /// Basic mode traces slowly enough to follow each pivot; the other
    /// modes favor a lively composition.
    private var stepsPerSecond: Double { mode == .basic ? 1.6 : 7 }

    /// The schedule the current run plays on: the base pace for its opening
    /// steps, then an accelerated tail so a run that zig-zags to the
    /// iteration cap finishes in seconds instead of looking frozen.
    private var runTimeline: RunTimeline {
        let maxPoints = trajectories.map(\.points.count).max() ?? 0
        return RunTimeline(stepCount: max(maxPoints - 1, 0), stepsPerSecond: stepsPerSecond)
    }
    private let grabRadius: CGFloat = 30

    private var hasRun: Bool { !trajectories.isEmpty }

    /// The trajectories the palette's wedges are built between: the
    /// scheme's iterates in order around the hull. Trajectories from
    /// interior points of S are drawn but take no part in the fills.
    private var wedgeTrajectories: [Trajectory] { trajectories.filter { !$0.fromInteriorPoint } }

    /// Steps in Basic mode's single trace.
    private var totalSteps: Int { trajectories.first?.steps.count ?? 0 }

    /// A Basic-mode run being revealed by hand rather than on the timer.
    private var isManualRun: Bool { mode == .basic && manualStepping && hasRun }

    /// A manual run with steps still to take: the picture and verdict are
    /// incomplete, exactly as during an animated trace.
    private var isManualStepping: Bool { isManualRun && revealedSteps < totalSteps }

    /// Whether the current mode has a finished picture worth exporting.
    private var hasResult: Bool { mode == .partition ? partitionField != nil : hasRun }

    /// The membership verdict: true (inside), false (outside), or nil when
    /// there is no result — or when every trajectory merely ran out of
    /// iterations, which proves nothing.
    private var membershipResult: Bool? {
        guard hasResult else { return nil }
        if mode == .partition {
            guard let p = queryPoint else { return nil }
            return isInsideConvexHull(p, hull: convexHull(of: hullPoints))
        }
        if trajectories.contains(where: { $0.outcome == .converged }) { return true }
        if trajectories.contains(where: { $0.outcome == .witness }) { return false }
        return nil
    }

    /// The iterations the result took: the longest trace in Basic and Paths
    /// (the picture is finished once it settles), and the most demanding
    /// sampled point in Partition.
    private var resultIterations: Int? {
        guard hasResult else { return nil }
        if mode == .partition { return partitionField?.maxCount }
        return trajectories.map(\.steps.count).max()
    }

    var body: some View {
        ZStack {
            canvas

            if hullPoints.isEmpty && !isAmbient && !isEditingIterates && tutorialStep == nil {
                emptyStateHint
            }

            if isAmbient {
                ambientHint
                    .transition(.opacity)
            } else {
                VStack(spacing: 12) {
                    topOverlay
                    Spacer()
                    if let step = tutorialStep {
                        tutorialCard(step)
                    }
                    bottomDock
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .transition(.opacity)
            }
        }
        .onAppear {
            // Migrate legacy saved modes cleanly.
            if UserDefaults.standard.string(forKey: "appMode") == "Regions" {
                mode = .paths
                coloringMode = .palette
            }
            if !AppMode.visible.contains(mode) {
                mode = .paths
                coloringMode = .intensity
            }
            if mode == .paths, let scheme = defaultScheme(for: coloringMode) {
                iterateScheme = scheme
            }
        }
        .animation(.easeInOut(duration: 0.3), value: isAmbient)
        .animation(.spring(duration: 0.32), value: isPaintingWedges)
        .animation(.spring(duration: 0.32), value: isEditingIterates)
        .animation(.spring(duration: 0.3), value: selectedPoint)
        .sensoryFeedback(trigger: isAnimating) { oldValue, newValue in
            guard oldValue && !newValue, let inside = membershipResult else { return nil }
            return inside ? .success : .error
        }
        .task(id: runStart) {
            guard runStart != nil, isAnimating else { return }
            try? await Task.sleep(for: .seconds(runTimeline.duration + 0.4))
            withAnimation(.spring(duration: 0.4)) { isAnimating = false }
        }
        .task(id: isAmbient) {
            guard isAmbient else { return }
            while isAmbient && !Task.isCancelled {
                randomExample(recordUndo: false)
                try? await Task.sleep(for: .seconds(runTimeline.duration + 0.4 + 3.5))
            }
        }
        .sensoryFeedback(.warning, trigger: outsideHullWarningNonce)
        .task(id: outsideHullWarningNonce) {
            guard showOutsideHullWarning else { return }
            try? await Task.sleep(for: .seconds(2))
            withAnimation(.easeInOut(duration: 0.3)) { showOutsideHullWarning = false }
        }
        .onChange(of: soundOn) { _, isOn in
            if !isOn { soundEngine.stop() }
        }
        .onChange(of: isAnimating) { _, animating in
            guard let step = tutorialStep else { return }
            let advanced: TutorialStep?
            if animating {
                switch step {
                case .dragTarget, .runIt: advanced = .watchTrace
                case .pathsLoadShape: advanced = .pathsWatch
                default: advanced = nil
                }
            } else {
                switch step {
                case .watchTrace:
                    tutorialVerdict = membershipResult
                    advanced = .readResult
                case .tryOtherSide where hasRun: advanced = .explore
                case .pathsWatch: advanced = .pathsSchemes
                case .regionsWatch: advanced = .regionsPaint
                default: advanced = nil
                }
            }
            if let advanced {
                withAnimation(.spring(duration: 0.35)) { tutorialStep = advanced }
            }
        }
        .onChange(of: isBuildingField) { _, building in
            if !building, tutorialStep == .partitionRun, partitionField != nil {
                withAnimation(.spring(duration: 0.35)) { tutorialStep = .partitionRead }
            }
        }
        .onChange(of: wedgeOverrides) { _, overrides in
            if !overrides.isEmpty, tutorialStep == .regionsPaint {
                withAnimation(.spring(duration: 0.35)) { tutorialStep = .regionsThemes }
            }
        }
        .onChange(of: coloringMode) { _, newMode in
            if newMode == .intensity {
                isEditingIterates = false
                isPaintingWedges = false
                if startPoints.isEmpty { iterateScheme = .border }
            } else if newMode == .paths {
                isPaintingWedges = false
            }
            if mode == .paths, iterateScheme != .custom, let scheme = defaultScheme(for: newMode) {
                iterateScheme = scheme
            }
            rebuildIterationField()
            if newMode == .palette, tutorialStep == .pathsColoring {
                withAnimation(.spring(duration: 0.35)) { tutorialStep = .regionsWatch }
            }
        }
        .onChange(of: palette) { _, newPalette in
            if let field = iterationField {
                fieldImage = field.makeImage(baseColor: PlatformColor(newPalette.intensityBase))
            }
            if let field = partitionField {
                partitionImage = field.makeImage(baseColor: PlatformColor(newPalette.intensityBase))
            }
        }
        .onChange(of: mode) { oldMode, newMode in
            // Preserve the outgoing mode's canvas so toggling Learn ↔ Studio
            // never destroys the user's carefully placed points.
            savedCanvasByMode[oldMode] = currentSnapshot()

            if let step = tutorialStep, step.flow != newMode {
                tutorialStep = nil
            }
            selectedPoint = nil
            undoStack = []
            trajectories = []
            runStart = nil
            isAnimating = false
            soundEngine.stop()
            cancelFieldBuild()
            iterationField = nil
            fieldImage = nil
            partitionField = nil
            partitionImage = nil
            isEditingIterates = false
            isPaintingWedges = false

            if newMode == .basic && customizeTab == .style {
                customizeTab = .algorithm
            }

            if let saved = savedCanvasByMode[newMode] {
                applySnapshot(saved)
            } else if tutorialStep == nil, canvasSize != .zero {
                seedStarterCanvas(for: newMode, in: canvasSize)
            } else {
                hullPoints = []
                startPoints = []
                wedgeOverrides = [:]
            }

            if iterateScheme != .custom, newMode == .paths,
               let scheme = defaultScheme(for: coloringMode) {
                iterateScheme = scheme
            }
            syncIteratesToHull()
        }
        .onChange(of: iterateScheme) { _, newScheme in
            guard mode != .basic,
                  let points = newScheme.points(inHull: convexHull(of: hullPoints), vertices: hullPoints, count: iterateCount) else { return }
            startPoints = points
            if hasRun { recompute(animated: false) }
        }
        .onChange(of: iterateCount) { _, newCount in
            guard mode != .basic,
                  let points = iterateScheme.points(inHull: convexHull(of: hullPoints), vertices: hullPoints, count: newCount) else { return }
            startPoints = points
            if hasRun { recompute(animated: false) }
        }
        .onChange(of: manualStepping) { _, _ in
            guard mode == .basic else { return }
            stopTrace()
            revealedSteps = totalSteps
        }
        .onChange(of: revealedSteps) { _, taken in
            guard isManualRun, taken >= totalSteps, let step = tutorialStep else { return }
            let advanced: TutorialStep?
            switch step {
            case .watchTrace:
                tutorialVerdict = membershipResult
                advanced = .readResult
            case .tryOtherSide: advanced = .explore
            default: advanced = nil
            }
            if let advanced {
                withAnimation(.spring(duration: 0.35)) { tutorialStep = advanced }
            }
        }
        .sensoryFeedback(trigger: revealedSteps) { _, taken in
            guard isManualRun else { return nil }
            if taken >= totalSteps, let inside = membershipResult { return inside ? .success : .error }
            return .selection
        }
        .onChange(of: stepStrategy) { _, _ in
            if hasResult { recompute(animated: false) }
        }
        .onChange(of: blockSize) { _, _ in
            if hasResult, stepStrategy == .block { recompute(animated: false) }
        }
        .onChange(of: traceInteriorPoints) { _, _ in
            if hasRun, mode == .paths { recompute(animated: false) }
        }
        .alert("Add hull points first", isPresented: $showAddHullPointsAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Place at least three points to form a hull, then edit the iterates inside it.")
        }
        .alert("Couldn't render the poster", isPresented: $showPosterRenderFailedAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("There wasn't enough memory to render at this size. Try a lower export resolution.")
        }
        .confirmationDialog("Reset all settings & canvas?", isPresented: $showRestartConfirmation, titleVisibility: .visible) {
            Button("Reset Everything", role: .destructive, action: restart)
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Clears the canvas and returns every mode, strategy, coloring, and appearance setting to its default.")
        }
        .sheet(item: $poster) { poster in
            posterSheet(for: poster)
        }
        .sheet(isPresented: $showGuide) {
            GuideSheet(
                palette: palette,
                useStoryIcons: useStoryIcons,
                startLearnTutorial: { startTutorial(for: .basic) },
                startStudioTutorial: { startTutorial(for: .paths) },
                dismiss: { showGuide = false }
            )
        }
        .sheet(isPresented: customizeSheetBinding) {
            let initialDetent: PresentationDetent = isAccessibilityText ? .fraction(0.62) : .fraction(0.46)
            customizePanelView
                .presentationDetents([initialDetent, .large])
                .presentationDragIndicator(.visible)
                .presentationBackgroundInteraction(.enabled(upThrough: initialDetent))
        }
        .inspector(isPresented: inspectorBinding) {
            customizePanelView
                .inspectorColumnWidth(min: 300, ideal: 340, max: 400)
        }
        .sheet(isPresented: $showPaletteEditor) {
            CustomPaletteEditor(data: customPaletteBinding)
        }
        .focusedSceneValue(\.traceCommands, traceCommands)
    }

    private var customizePanelView: some View {
        CustomizePanel(
            isStudioMode: mode != .basic,
            hasRun: hasRun,
            canEditIterates: convexHull(of: hullPoints).count >= 3,
            selectedTab: $customizeTab,
            palette: $palette,
            customPalette: .custom(from: customPaletteData),
            coloringMode: $coloringMode,
            iterateScheme: $iterateScheme,
            iterateCount: $iterateCount,
            stepStrategy: $stepStrategy,
            blockSize: $blockSize,
            showBisector: $showBisector,
            traceInteriorPoints: $traceInteriorPoints,
            trajectoryLineWidth: $trajectoryLineWidth,
            hullLineWidth: $hullLineWidth,
            pointMarkerSize: $pointMarkerSize,
            soundOn: $soundOn,
            showVerdict: $showVerdict,
            useStoryIcons: $useStoryIcons,
            onEditCustomPalette: {
                palette = .custom(from: customPaletteData)
                showPaletteEditor = true
            },
            onStartPainting: {
                guard hasRun, coloringMode == .palette else { return }
                selectedPoint = nil
                isEditingIterates = false
                isPaintingWedges = true
                if !usesInspectorColumn { showCustomize = false }
            },
            onStartEditingIterates: {
                guard convexHull(of: hullPoints).count >= 3 else {
                    showAddHullPointsAlert = true
                    return
                }
                selectedPoint = nil
                isPaintingWedges = false
                isEditingIterates = true
                if !usesInspectorColumn { showCustomize = false }
            },
            onRequestRestart: {
                showCustomize = false
                showRestartConfirmation = true
            },
            onDismiss: {
                showCustomize = false
            }
        )
    }

    /// What the hardware keyboard / menu bar can do right now.
    private var traceCommands: TraceCommands {
        TraceCommands(
            runTitle: isAnimating || isBuildingField ? "Stop" : hasResult ? "Replay" : "Run",
            runEnabled: isAnimating || isBuildingField || !runDisabled,
            run: runOrStop,
            clearEnabled: !hullPoints.isEmpty || hasRun,
            clearAll: { clearAll() },
            restart: { showRestartConfirmation = true },
            randomExample: { randomExample() },
            ambient: {
                tutorialStep = nil
                showCustomize = false
                isAmbient = true
            },
            openSettings: {
                customizeTab = mode == .basic ? .algorithm : .style
                showCustomize = true
            },
            openHelp: { showGuide = true }
        )
    }

    /// The stored custom palette, falling back to the starter set.
    private var customPaletteData: CustomPaletteData {
        CustomPaletteData(json: customPaletteJSON) ?? .initial
    }

    /// Writes edits back to storage and, when the custom palette is the one
    /// on screen, applies them immediately so the canvas previews live.
    private var customPaletteBinding: Binding<CustomPaletteData> {
        Binding(
            get: { customPaletteData },
            set: { newValue in
                customPaletteJSON = newValue.jsonString
                if palette.id == "Custom" {
                    palette = .custom(from: newValue)
                }
            }
        )
    }

    // MARK: Overlays

    private var emptyStateHint: some View {
        VStack(spacing: 16) {
            VStack(spacing: 8) {
                Image(systemName: "hand.tap")
                    .font(.largeTitle)
                Text(mode == .basic
                     ? "Tap 3 points to build a triangle"
                     : "Tap anywhere to place points of S")
                    .font(.headline)
                Text(mode == .basic
                     ? "Or start with a ready-made triangle below"
                     : "Or drop a preset shape to begin")
                    .font(.subheadline)
            }
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .allowsHitTesting(false)

            GlassEffectContainer(spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        emptyStateButtons(fixedLabel: true)
                    }
                    VStack(spacing: 10) {
                        emptyStateButtons(fixedLabel: false)
                    }
                }
                .font(.subheadline.weight(.medium))
            }
        }
        .padding(.horizontal, 28)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    @ViewBuilder
    private func emptyStateButtons(fixedLabel: Bool) -> some View {
        if mode == .basic {
            Button {
                if canvasSize != .zero {
                    recordUndoSnapshot()
                    seedStarterCanvas(for: .basic, in: canvasSize)
                }
            } label: {
                Label("Triangle", systemImage: "triangle")
                    .fixedSize(horizontal: fixedLabel, vertical: false)
            }
            .buttonStyle(.glass)

            Button {
                randomExample()
            } label: {
                Label("Random", systemImage: "die.face.5")
                    .fixedSize(horizontal: fixedLabel, vertical: false)
            }
            .buttonStyle(.glass)
        } else {
            Button {
                applyShapePreset(.circle)
            } label: {
                Label("Circle", systemImage: "circle")
                    .fixedSize(horizontal: fixedLabel, vertical: false)
            }
            .buttonStyle(.glass)

            Button {
                applyShapePreset(.pentagon)
            } label: {
                Label("Pentagon", systemImage: "pentagon")
                    .fixedSize(horizontal: fixedLabel, vertical: false)
            }
            .buttonStyle(.glass)

            Button {
                applyShapePreset(.star)
            } label: {
                Label("Star", systemImage: "star")
                    .fixedSize(horizontal: fixedLabel, vertical: false)
            }
            .buttonStyle(.glass)
        }
    }

    private var ambientHint: some View {
        VStack {
            Spacer()
            Text("Ambient mode — tap anywhere to exit")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .glassEffect()
                .padding(.bottom, 30)
        }
        .allowsHitTesting(false)
    }

    /// Clean top navigation bar with at most one contextual status pill tucked
    /// underneath so the artwork stays unobstructed. At large Dynamic Type sizes
    /// on iPhone, the mode picker drops onto its own row so it never collides
    /// with the Undo, Help, and Share controls.
    private var topOverlay: some View {
        VStack(spacing: 10) {
            if dynamicTypeSize >= .xxxLarge && !usesInspectorColumn {
                VStack(spacing: 8) {
                    topActionRow
                    modePicker
                        .frame(maxWidth: 320)
                }
            } else {
                HStack(spacing: 8) {
                    undoButton
                    Spacer(minLength: 4)
                    modePicker
                        .frame(minWidth: 148, maxWidth: usesInspectorColumn ? 220 : 196)
                    Spacer(minLength: 4)
                    trailingTopButtons
                }
            }

            topStatusPill
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .animation(.spring(duration: 0.35), value: isAnimating)
        .animation(.spring(duration: 0.35), value: hasRun)
        .animation(.spring(duration: 0.3), value: isBuildingField)
        .animation(.spring(duration: 0.3), value: selectedPoint)
        .animation(.spring(duration: 0.3), value: showVerdict)
    }

    private var topActionRow: some View {
        HStack(spacing: 8) {
            undoButton
            Spacer(minLength: 4)
            trailingTopButtons
        }
    }

    private var undoButton: some View {
        GlassEffectContainer(spacing: 8) {
            Button(action: undo) {
                Image(systemName: "arrow.uturn.backward")
            }
            .buttonStyle(.glass)
            .disabled(undoStack.isEmpty || isAnimating)
            .accessibilityLabel("Undo")
        }
    }

    private var trailingTopButtons: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    showGuide = true
                } label: {
                    Image(systemName: "questionmark")
                }
                .buttonStyle(.glass)
                .accessibilityLabel("Guide and about")

                shareButton
            }
        }
    }

    @ViewBuilder
    private var modePicker: some View {
        if isAccessibilityText {
            GlassEffectContainer(spacing: 4) {
                HStack(spacing: 4) {
                    ForEach(AppMode.visible) { appMode in
                        let isSelected = mode == appMode
                        if isSelected {
                            Button {
                                mode = appMode
                            } label: {
                                Text(appMode.title)
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glassProminent)
                            .accessibilityAddTraits([.isSelected])
                        } else {
                            Button {
                                mode = appMode
                            } label: {
                                Text(appMode.title)
                                    .font(.subheadline.weight(.medium))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glass)
                        }
                    }
                }
            }
        } else {
            Picker("Mode", selection: $mode) {
                ForEach(AppMode.visible) { appMode in
                    Text(appMode.title).tag(appMode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    private var shareButton: some View {
        Button(action: sharePoster) {
            if isRenderingPoster {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: "square.and.arrow.up")
            }
        }
        .buttonStyle(.glass)
        .disabled(!hasResult || isAnimating || isRenderingPoster)
        .accessibilityLabel(isRenderingPoster ? "Rendering poster" : "Export poster")
    }

    /// At most one compact floating pill below the top bar, ordered by urgency:
    /// field progress > selected point deletion > hull warning > membership verdict > gentle nudge.
    @ViewBuilder
    private var topStatusPill: some View {
        if isBuildingField {
            fieldProgressChip
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
        } else if let selected = selectedPoint, !isAnimating {
            selectedPointPill(for: selected)
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
        } else if let hint = hullHint {
            Text(hint)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .glassEffect(in: .rect(cornerRadius: 18))
                .transition(.opacity)
        } else if hasResult, !isAnimating, !isManualStepping,
                  (mode != .partition || (!isBuildingField && activeDrag == nil)),
                  (showVerdict || tutorialStep != nil) {
            verdictPill
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
        } else if mode == .basic, !hasRun, !isAnimating, hullPoints.count >= 3, tutorialStep == nil {
            Text("Drag p or any corner, then press Run")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .glassEffect(in: .rect(cornerRadius: 18))
                .transition(.opacity)
        }
    }

    private func selectedPointPill(for target: DragTarget) -> some View {
        let label: String = {
            switch target {
            case .hull(let idx):
                return mode == .basic ? "Corner \(vertexName(idx))" : "Vertex"
            case .start:
                return "Iterate"
            case .query:
                return "Target p"
            }
        }()

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                Text(label)
                    .font(.subheadline.weight(.medium))
                    .fixedSize(horizontal: true, vertical: false)
                Button("Remove", role: .destructive) {
                    removeSelectedPoint()
                }
                .font(.subheadline.bold())
                .fixedSize(horizontal: true, vertical: false)
                Button {
                    selectedPoint = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Deselect")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassEffect()

            VStack(spacing: 6) {
                HStack(spacing: 12) {
                    Text(label)
                        .font(.subheadline.weight(.medium))
                    Spacer(minLength: 4)
                    Button {
                        selectedPoint = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Deselect")
                }
                Button("Remove", role: .destructive) {
                    removeSelectedPoint()
                }
                .font(.subheadline.bold())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .glassEffect(in: .rect(cornerRadius: 18))
        }
    }

    private var fieldProgressChip: some View {
        let labelText = "\(mode == .partition ? "Partition" : "Intensity") \(Int(fieldProgress * 100))%"
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                ProgressView(value: fieldProgress)
                    .frame(width: 84)
                Text(labelText)
                    .monospacedDigit()
                    .fixedSize(horizontal: true, vertical: false)
                Button("Stop") {
                    cancelFieldBuild()
                }
                .font(.caption.bold())
                .fixedSize(horizontal: true, vertical: false)
            }
            .font(.caption)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassEffect()

            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    Text(labelText)
                        .monospacedDigit()
                    Spacer(minLength: 4)
                    Button("Stop") {
                        cancelFieldBuild()
                    }
                    .font(.caption.bold())
                }
                ProgressView(value: fieldProgress)
            }
            .font(.caption)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: 280)
            .glassEffect(in: .rect(cornerRadius: 18))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Computing \(mode == .partition ? "partition" : "intensity plot")")
    }

    /// Clear membership verdict pill: shows Inside / Outside / Cap along with
    /// the step count. Tapping in Learn mode re-opens the step breakdown card.
    private var verdictPill: some View {
        let inside = membershipResult
        let iterations = resultIterations ?? 0
        let icon: String = inside == true ? "checkmark.circle.fill"
            : inside == false ? "xmark.circle.fill"
            : "exclamationmark.circle.fill"
        let tint: Color = inside == true ? .green : inside == false ? .red : .orange
        let verdictText: String = inside == true ? "Inside"
            : inside == false ? "Outside"
            : "Step cap"
        let stepLabel = "\(iterations) step\(iterations == 1 ? "" : "s")"

        return Button {
            if mode == .basic, hasRun, !showPivotExplanation {
                withAnimation(.spring(duration: 0.3)) { showPivotExplanation = true }
            }
        } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 7) {
                    Image(systemName: icon)
                        .foregroundStyle(tint)
                    Text(verdictText)
                        .fontWeight(.semibold)
                        .fixedSize(horizontal: true, vertical: false)
                    Text("·")
                        .foregroundStyle(.secondary)
                    Text(stepLabel)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .font(.subheadline)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .glassEffect()

                VStack(spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: icon)
                            .foregroundStyle(tint)
                        Text(verdictText)
                            .fontWeight(.semibold)
                    }
                    Text(stepLabel)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .glassEffect(in: .rect(cornerRadius: 18))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            (inside == true ? "Inside the convex hull"
             : inside == false ? (mode == .partition ? "Outside the convex hull" : "Outside — witness found")
             : "Inconclusive — iteration limit reached")
            + ", \(stepLabel)"
        )
    }

    /// Why Run is disabled when the hull is the reason: too few points, or
    /// points all on one line. Nil once a real hull exists.
    private var hullHint: String? {
        guard !hullPoints.isEmpty else { return nil }
        let n = hullPoints.count
        if mode == .basic {
            if n < 3 { return "\(n) of 3 triangle points" }
            if convexHull(of: hullPoints).count < 3 {
                return "Corners are on one line — drag one to open the triangle"
            }
            return nil
        }
        if n < 3 { return "\(n) point\(n == 1 ? "" : "s") — add at least 3" }
        if convexHull(of: hullPoints).count < 3 { return "\(n) points on one line — add one off it" }
        return nil
    }

    /// The step the pivot demo and step card are focused on: the one being
    /// traced while animating, else the one the user paged to.
    private func focusedStepIndex(at date: Date, stepCount: Int) -> Int {
        guard stepCount > 0 else { return 0 }
        if isAnimating, let start = runStart {
            let progress = runTimeline.progress(at: date.timeIntervalSince(start))
            return min(max(Int(progress), 0), stepCount - 1)
        }
        return min(max(reviewedStep, 0), stepCount - 1)
    }

    /// Reveals a manual run up to `count` steps, with a tick for each step
    /// newly taken (and the run's cadence when the last one lands).
    private func revealManualSteps(_ count: Int) {
        let target = min(max(count, 0), totalSteps)
        let previous = revealedSteps
        revealedSteps = target
        guard target > previous, soundOn, let trajectory = trajectories.first,
              let first = trajectory.points.first, let p = queryPoint else { return }
        let initialGap = max(distance(first, p), 1)
        // Skipping ahead plays the remaining ticks in quick succession.
        let gaps = trajectory.points[(previous + 1)...target].map { min(1, Double(distance($0, p) / initialGap)) }
        soundEngine.play(voices: [SoundEngine.Voice(gaps: gaps, converged: trajectory.converged,
                                                     playsCadence: target == totalSteps)],
                         stepsPerSecond: 12)
    }

    /// Basic mode's run summary: step count under the current strategy and
    /// a breakdown by step kind when more than one kind occurred.
    private var stepSummary: String? {
        guard let trajectory = trajectories.first, !trajectory.steps.isEmpty else { return nil }
        let steps = trajectory.steps
        let counts = StepKind.allCases.compactMap { kind -> String? in
            let n = steps.filter { $0.kind == kind }.count
            return n > 0 ? "\(n) \(kind.label)" : nil
        }
        let head = "\(steps.count) step\(steps.count == 1 ? "" : "s") · \(stepStrategy.name)"
        return counts.count > 1 ? "\(head): \(counts.joined(separator: ", "))" : head
    }

    // MARK: Tutorial

    /// Switches to the chosen mode on a blank canvas and begins that
    /// mode's walkthrough.
    private func startTutorial(for flowMode: AppMode = .basic) {
        showGuide = false
        showCustomize = false
        isAmbient = false
        hasUserEditedCanvas = true
        mode = flowMode
        if flowMode == .paths { coloringMode = .paths }
        clearAll(recordUndo: false)
        withAnimation(.spring(duration: 0.35)) { tutorialStep = .first(for: flowMode) }
    }

    /// One step of the walkthrough, pinned above the dock so the canvas stays
    /// fully visible and interactive.
    private func tutorialCard(_ step: TutorialStep) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    Label("\(step.flow.title) tutorial", systemImage: "graduationcap.fill")
                        .font(.caption.bold())
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer()
                    Text("\(step.indexInFlow + 1) of \(step.flowLength)")
                        .font(.caption)
                        .monospacedDigit()
                        .fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Label("\(step.flow.title) tutorial", systemImage: "graduationcap.fill")
                        .font(.caption.bold())
                    Text("\(step.indexInFlow + 1) of \(step.flowLength)")
                        .font(.caption)
                        .monospacedDigit()
                }
            }
            .foregroundStyle(.secondary)

            FittingScrollBox(maxHeight: isAccessibilityText ? 150 : 200) {
                Text(step.instruction(inside: tutorialVerdict))
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            ViewThatFits(in: .horizontal) {
                HStack {
                    Button("End tutorial") {
                        withAnimation(.spring(duration: 0.35)) { tutorialStep = nil }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    Spacer()
                    Button(step.next == nil ? "Done" : "Next") {
                        withAnimation(.spring(duration: 0.35)) { tutorialStep = step.next }
                    }
                    .font(.subheadline.bold())
                    .fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Button(step.next == nil ? "Done" : "Next") {
                        withAnimation(.spring(duration: 0.35)) { tutorialStep = step.next }
                    }
                    .font(.subheadline.bold())
                    Button("End tutorial") {
                        withAnimation(.spring(duration: 0.35)) { tutorialStep = nil }
                    }
                }
            }
            .font(.subheadline)
        }
        .padding(16)
        .frame(maxWidth: 460)
        .glassEffect(in: .rect(cornerRadius: 20))
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    // MARK: Bottom dock

    private var runDisabled: Bool {
        guard !isAnimating, queryPoint != nil else { return true }
        switch mode {
        case .basic:
            return hullPoints.count < 3 || startPoints.isEmpty
        case .paths:
            return hullPoints.isEmpty || startPoints.isEmpty
        case .partition:
            return convexHull(of: hullPoints).count < 3
        }
    }

    /// The Run button's action, shared with keyboard shortcuts: stop whatever
    /// is in flight, otherwise start a run.
    private func runOrStop() {
        selectedPoint = nil
        if isAnimating {
            stopTrace()
        } else if isBuildingField {
            cancelFieldBuild()
        } else {
            recompute(animated: true)
        }
    }

    /// A single cohesive bottom dock that morphs cleanly between contextual
    /// tools (Paint wedges, Edit iterates), Learn's unified step card, and
    /// the standard labeled controls — never stacking multiple bars.
    @ViewBuilder
    private var bottomDock: some View {
        if isPaintingWedges && !isAnimating {
            paintDock
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if isEditingIterates && !isAnimating {
            iterateEditDock
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if mode == .basic, tutorialStep == nil,
                  hasRun, (isManualRun || showPivotExplanation || isAnimating),
                  let trajectory = trajectories.first, !trajectory.steps.isEmpty {
            learnStepCard(for: trajectory)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else {
            standardDock
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private var paintDock: some View {
        GlassEffectContainer(spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    paintPromptBadge(fixedSingleLine: true)
                        .glassEffect()
                        .glassEffectID("dockPrimary", in: dockNamespace)
                    paintActionButtons(fixedSingleLine: true)
                }

                VStack(spacing: 8) {
                    paintPromptBadge(fixedSingleLine: false)
                        .glassEffect(in: .rect(cornerRadius: 18))
                        .glassEffectID("dockPrimary", in: dockNamespace)
                    HStack(spacing: 10) {
                        paintActionButtons(fixedSingleLine: false)
                    }
                }
            }
            .font(.subheadline.weight(.medium))
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
    }

    private func paintPromptBadge(fixedSingleLine: Bool) -> some View {
        HStack(spacing: 10) {
            ColorPicker("Wedge color", selection: $paintColor, supportsOpacity: false)
                .labelsHidden()
                .frame(width: 28)
            Text("Tap wedge to paint")
                .font(.subheadline)
                .fixedSize(horizontal: fixedSingleLine, vertical: !fixedSingleLine)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func paintActionButtons(fixedSingleLine: Bool) -> some View {
        Button("Clear", role: .destructive) {
            recordUndoSnapshot()
            wedgeOverrides = [:]
        }
        .fixedSize(horizontal: fixedSingleLine, vertical: false)
        .buttonStyle(.glass)
        .disabled(wedgeOverrides.isEmpty)

        Button("Done") {
            isPaintingWedges = false
        }
        .fixedSize(horizontal: fixedSingleLine, vertical: false)
        .buttonStyle(.glassProminent)
    }

    private var iterateEditDock: some View {
        GlassEffectContainer(spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    iterateEditPromptBadge(fixedSingleLine: true)
                        .glassEffect(showOutsideHullWarning
                                     ? .regular.tint(Color.orange.opacity(0.45))
                                     : .regular)
                        .glassEffectID("dockPrimary", in: dockNamespace)
                    iterateEditActionButtons(fixedSingleLine: true)
                }

                VStack(spacing: 8) {
                    iterateEditPromptBadge(fixedSingleLine: false)
                        .glassEffect(showOutsideHullWarning
                                     ? .regular.tint(Color.orange.opacity(0.45))
                                     : .regular,
                                     in: .rect(cornerRadius: 18))
                        .glassEffectID("dockPrimary", in: dockNamespace)
                    HStack(spacing: 10) {
                        iterateEditActionButtons(fixedSingleLine: false)
                    }
                }
            }
            .font(.subheadline.weight(.medium))
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
    }

    private func iterateEditPromptBadge(fixedSingleLine: Bool) -> some View {
        Group {
            if showOutsideHullWarning {
                Label("Place inside hull", systemImage: "exclamationmark.triangle.fill")
            } else {
                Label("Tap inside hull", systemImage: "square.and.pencil")
            }
        }
        .font(.subheadline)
        .fixedSize(horizontal: fixedSingleLine, vertical: !fixedSingleLine)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    @ViewBuilder
    private func iterateEditActionButtons(fixedSingleLine: Bool) -> some View {
        Button("Clear", role: .destructive) {
            clearIterates()
        }
        .fixedSize(horizontal: fixedSingleLine, vertical: false)
        .buttonStyle(.glass)
        .disabled(startPoints.isEmpty)

        Button("Done") {
            selectedPoint = nil
            isEditingIterates = false
        }
        .fixedSize(horizontal: fixedSingleLine, vertical: false)
        .buttonStyle(.glassProminent)
    }

    /// Unified Learn-mode step walkthrough bar replacing the separate control
    /// bar and floating pivot card during and after a trace.
    private func learnStepCard(for trajectory: Trajectory) -> some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: !isAnimating)) { timeline in
            let steps = trajectory.steps
            let manual = isManualRun
            let taken = min(revealedSteps, steps.count)
            let index = manual ? min(taken, steps.count - 1)
                               : focusedStepIndex(at: timeline.date, stepCount: steps.count)
            let step = steps[index]
            let pending = manual && taken < steps.count

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Text(pending ? "Next: step \(index + 1)/\(steps.count) · \(step.kind.label)"
                                 : "Step \(index + 1)/\(steps.count) · \(step.kind.label)")
                        .font(.subheadline.bold())
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 4)

                    if isAnimating {
                        Button("Stop", action: stopTrace)
                            .font(.caption.bold())
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                            .controlSize(.small)
                    } else {
                        HStack(spacing: 8) {
                            Button {
                                customizeTab = .algorithm
                                showCustomize.toggle()
                            } label: {
                                Image(systemName: "slider.horizontal.3")
                                    .frame(minWidth: 28, minHeight: 28)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Algorithm rules")

                            if !manual || !pending {
                                Button {
                                    withAnimation(.spring(duration: 0.25)) {
                                        showPivotExplanation = false
                                        if manual { revealedSteps = totalSteps }
                                    }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                        .frame(minWidth: 28, minHeight: 28)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Collapse step card")
                            }
                        }
                    }
                }

                FittingScrollBox(maxHeight: isAccessibilityText ? 150 : 200) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(step.reason)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        if manual, !pending {
                            Text(trajectory.outcome == .converged
                                 ? "The iterate reached p — p is inside the triangle."
                                 : trajectory.outcome == .witness
                                    ? "No valid pivot remains — the iterate is a witness proving p is outside."
                                    : "The iteration cap was reached without a verdict.")
                                .font(.caption.bold())
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if !isAnimating {
                    learnStepFooter(manual: manual, pending: pending, taken: taken, index: index, stepCount: steps.count)
                        .font(.subheadline.weight(.medium))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: 460)
            .glassEffect(in: .rect(cornerRadius: 22))
        }
    }

    @ViewBuilder
    private func learnStepFooter(manual: Bool, pending: Bool, taken: Int, index: Int, stepCount: Int) -> some View {
        if manual {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    manualBackButton(taken: taken)
                    manualPrimaryButton(pending: pending, taken: taken, fixedLabel: true)
                    Spacer(minLength: 4)
                    if pending {
                        manualSkipButton(stepCount: stepCount, fixedLabel: true)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        manualBackButton(taken: taken)
                        manualPrimaryButton(pending: pending, taken: taken, fixedLabel: false)
                    }
                    if pending {
                        manualSkipButton(stepCount: stepCount, fixedLabel: false)
                    }
                }
            }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    autoStepNavButtons(index: index, stepCount: stepCount)
                    Spacer(minLength: 4)
                    Button(action: runOrStop) {
                        Label("Replay", systemImage: "arrow.clockwise")
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.glassProminent)
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        autoStepNavButtons(index: index, stepCount: stepCount)
                    }
                    Button(action: runOrStop) {
                        Label("Replay", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.glassProminent)
                }
            }
        }
    }

    private func manualBackButton(taken: Int) -> some View {
        Button {
            revealManualSteps(taken - 1)
        } label: {
            Image(systemName: "chevron.left")
                .frame(minWidth: 24)
        }
        .buttonStyle(.glass)
        .disabled(taken == 0)
        .accessibilityLabel("Back one step")
    }

    @ViewBuilder
    private func manualPrimaryButton(pending: Bool, taken: Int, fixedLabel: Bool) -> some View {
        if pending {
            Button {
                revealManualSteps(taken + 1)
            } label: {
                Label("Next step", systemImage: "chevron.right")
                    .fixedSize(horizontal: fixedLabel, vertical: false)
            }
            .buttonStyle(.glassProminent)
        } else {
            Button(action: runOrStop) {
                Label("Replay", systemImage: "arrow.clockwise")
                    .fixedSize(horizontal: fixedLabel, vertical: false)
            }
            .buttonStyle(.glassProminent)
        }
    }

    private func manualSkipButton(stepCount: Int, fixedLabel: Bool) -> some View {
        Button("Skip") {
            revealManualSteps(stepCount)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: fixedLabel, vertical: false)
    }

    @ViewBuilder
    private func autoStepNavButtons(index: Int, stepCount: Int) -> some View {
        Button {
            reviewedStep = index - 1
        } label: {
            Image(systemName: "chevron.left")
                .frame(minWidth: 24)
        }
        .buttonStyle(.glass)
        .disabled(index == 0)
        .accessibilityLabel("Previous step")

        Button {
            reviewedStep = index + 1
        } label: {
            Image(systemName: "chevron.right")
                .frame(minWidth: 24)
        }
        .buttonStyle(.glass)
        .disabled(index == stepCount - 1)
        .accessibilityLabel("Next step")
    }

    private var standardDock: some View {
        GlassEffectContainer(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                // Single-row dock whenever all full button labels fit without clipping.
                HStack(spacing: 8) {
                    dockRunButton(fixedSingleLine: true)
                    if mode == .basic {
                        steppingMenu(fixedSingleLine: true)
                        dockRulesButton(fixedSingleLine: true)
                        if hasRun && !showPivotExplanation {
                            dockStepListButton
                        }
                    } else {
                        shapeMenu(fixedSingleLine: true)
                        dockStyleButton(fixedSingleLine: true)
                    }
                    moreMenu
                }

                // Clean two-row fallback at larger text sizes so every button
                // keeps its full readable title with zero truncation.
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        dockRunButton(fixedSingleLine: false)
                        if mode == .basic {
                            steppingMenu(fixedSingleLine: false)
                        } else {
                            shapeMenu(fixedSingleLine: false)
                        }
                    }
                    HStack(spacing: 8) {
                        if mode == .basic {
                            dockRulesButton(fixedSingleLine: false)
                            if hasRun && !showPivotExplanation {
                                dockStepListButton
                            }
                        } else {
                            dockStyleButton(fixedSingleLine: false)
                        }
                        moreMenu
                    }
                }
            }
            .font(.subheadline.weight(.medium))
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
    }

    private func dockRunButton(fixedSingleLine: Bool) -> some View {
        let busy = isAnimating || isBuildingField
        return Button(action: runOrStop) {
            Label(busy ? "Stop" : hasResult ? "Replay" : "Run",
                  systemImage: busy ? "stop.fill" : hasResult ? "arrow.clockwise" : "play.fill")
                .lineLimit(1)
                .fixedSize(horizontal: fixedSingleLine, vertical: false)
        }
        .buttonStyle(.glassProminent)
        .disabled(!busy && runDisabled)
        .glassEffectID("dockPrimary", in: dockNamespace)
    }

    private func dockRulesButton(fixedSingleLine: Bool) -> some View {
        Button {
            customizeTab = .algorithm
            showCustomize.toggle()
        } label: {
            Label("Rules", systemImage: "slider.horizontal.3")
                .lineLimit(1)
                .fixedSize(horizontal: fixedSingleLine, vertical: false)
        }
        .buttonStyle(.glass)
    }

    private var dockStepListButton: some View {
        Button {
            withAnimation(.spring(duration: 0.3)) { showPivotExplanation = true }
        } label: {
            Image(systemName: "list.number")
        }
        .buttonStyle(.glass)
        .accessibilityLabel("Show step walkthrough")
    }

    private func dockStyleButton(fixedSingleLine: Bool) -> some View {
        Button {
            customizeTab = .style
            showCustomize.toggle()
        } label: {
            Label("Style", systemImage: "slider.horizontal.3")
                .lineLimit(1)
                .fixedSize(horizontal: fixedSingleLine, vertical: false)
        }
        .buttonStyle(.glass)
        .tint(showCustomize ? Color.accentColor : nil)
    }

    private func steppingMenu(fixedSingleLine: Bool) -> some View {
        Menu {
            Picker("Stepping", selection: $manualStepping) {
                Label("Auto play", systemImage: "play").tag(false)
                Label("Step by step", systemImage: "forward.frame").tag(true)
            }
        } label: {
            Label(manualStepping ? "Step" : "Auto",
                  systemImage: manualStepping ? "forward.frame" : "play")
                .lineLimit(1)
                .fixedSize(horizontal: fixedSingleLine, vertical: false)
        }
        .glassMenuButton()
        .accessibilityLabel("Stepping style: \(manualStepping ? "Step by step" : "Auto play")")
    }

    /// Replaces the vertex set S with points on a preset shape or a random example.
    private func shapeMenu(fixedSingleLine: Bool) -> some View {
        Menu {
            ForEach(ShapePreset.allCases) { shape in
                Button {
                    applyShapePreset(shape)
                } label: {
                    Label(shape.rawValue, systemImage: shape.symbol)
                }
            }
            Divider()
            Button {
                randomExample()
            } label: {
                Label("Random", systemImage: "die.face.5")
            }
        } label: {
            Label("Shapes", systemImage: "square.on.circle")
                .lineLimit(1)
                .fixedSize(horizontal: fixedSingleLine, vertical: false)
        }
        .glassMenuButton()
        .accessibilityLabel("Shape presets")
    }

    /// Secondary actions tucked cleanly out of the main canvas flow.
    private var moreMenu: some View {
        Menu {
            if mode == .basic {
                Button {
                    randomExample()
                } label: {
                    Label("Random triangle", systemImage: "die.face.5")
                }
            } else {
                Button {
                    tutorialStep = nil
                    showCustomize = false
                    isAmbient = true
                } label: {
                    Label("Ambient mode", systemImage: "sparkles")
                }
            }
            Divider()
            Menu {
                ForEach(AppMode.visible) { flowMode in
                    Button(flowMode.title) {
                        startTutorial(for: flowMode)
                    }
                }
            } label: {
                Label("Tutorials", systemImage: "graduationcap")
            }
            Button {
                customizeTab = .canvas
                showCustomize = true
            } label: {
                Label("Canvas settings", systemImage: "gearshape")
            }
            Divider()
            Button(role: .destructive) {
                clearAll()
            } label: {
                Label("Clear canvas", systemImage: "trash")
            }
            .disabled(hullPoints.isEmpty && !hasRun)
            Button(role: .destructive) {
                showRestartConfirmation = true
            } label: {
                Label("Reset all settings…", systemImage: "arrow.counterclockwise")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.subheadline.weight(.semibold))
                .frame(minWidth: 24, minHeight: 20)
        }
        .glassMenuButton()
        .accessibilityLabel("More options")
    }

    // MARK: Canvas & gestures

    private var canvas: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !isAnimating)) { timeline in
            Canvas { context, size in
                draw(in: &context, size: size, at: timeline.date)
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
        .background(palette.background)
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { newSize in
            canvasSize = newSize
            guard newSize.width >= 200, newSize.height >= 200 else { return }
            if !hasUserEditedCanvas && tutorialStep == nil && !hasResult {
                seedStarterCanvas(for: mode, in: newSize)
            } else {
                if queryPoint == nil {
                    queryPoint = CGPoint(x: newSize.width / 2, y: newSize.height / 2)
                }
                if startPoints.isEmpty {
                    syncIteratesToHull()
                }
            }
        }
        .onTapGesture { location in
            if isAmbient {
                isAmbient = false
                return
            }
            if isPaintingWedges {
                if let index = wedgeIndex(at: location) {
                    recordUndoSnapshot()
                    wedgeOverrides[index] = paintColor
                }
                return
            }
            if let hit = target(near: location) {
                switch hit {
                case .hull:
                    selectedPoint = (selectedPoint == hit) ? nil : hit
                case .start where isEditingIterates:
                    selectedPoint = (selectedPoint == hit) ? nil : hit
                default:
                    selectedPoint = nil
                }
                return
            }
            if selectedPoint != nil {
                selectedPoint = nil
            }
            if isEditingIterates {
                let hull = convexHull(of: hullPoints)
                guard hull.count >= 3 else { return }
                guard isInsideConvexHull(location, hull: hull) else {
                    withAnimation(.spring(duration: 0.3)) { showOutsideHullWarning = true }
                    outsideHullWarningNonce += 1
                    return
                }
                recordUndoSnapshot()
                startPoints.append(location)
                iterateScheme = .custom
            } else {
                guard mode != .basic || hullPoints.count < 3 else { return }
                recordUndoSnapshot()
                hullPoints.append(location)
                syncIteratesToHull()
                if tutorialStep == .placeTriangle && convexHull(of: hullPoints).count >= 3 {
                    withAnimation(.spring(duration: 0.35)) { tutorialStep = .dragTarget }
                }
            }
            if hasResult { recompute(animated: false) }
        }
        .gesture(pointDragGesture)
        .ignoresSafeArea(edges: .bottom)
    }

    private var pointDragGesture: some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { value in
                guard !isAmbient else { return }
                if !dragResolved {
                    activeDrag = target(near: value.startLocation)
                    dragResolved = true
                    didRecordDragUndo = false
                }
                guard let activeDrag else { return }
                if !didRecordDragUndo {
                    recordUndoSnapshot()
                    didRecordDragUndo = true
                    selectedPoint = nil
                }
                switch activeDrag {
                case .query:
                    queryPoint = value.location
                case .hull(let index) where hullPoints.indices.contains(index):
                    hullPoints[index] = value.location
                    syncIteratesToHull()
                case .start(let index) where startPoints.indices.contains(index):
                    startPoints[index] = clampToConvexHull(value.location, hull: convexHull(of: hullPoints))
                    if mode != .basic { iterateScheme = .custom }
                default:
                    break
                }
                if tutorialStep == .tryOtherSide {
                    trajectories = []
                    runStart = nil
                } else if hasResult {
                    recompute(animated: false)
                }
            }
            .onEnded { _ in
                let wasDragging = activeDrag != nil
                if tutorialStep == .dragTarget && activeDrag == .query {
                    withAnimation(.spring(duration: 0.35)) { tutorialStep = .runIt }
                }
                activeDrag = nil
                dragResolved = false
                didRecordDragUndo = false
                guard wasDragging else { return }
                if mode == .partition, partitionField != nil {
                    rebuildPartition()
                } else if hasRun && mode == .paths && coloringMode == .intensity {
                    rebuildIterationField()
                }
            }
    }

    /// The draggable point nearest to `location` within the grab radius, if any.
    private func target(near location: CGPoint) -> DragTarget? {
        var best: (target: DragTarget, gap: CGFloat)? = nil
        if let q = queryPoint {
            let gap = distance(q, location)
            if gap <= grabRadius { best = (.query, gap) }
        }
        for (index, point) in hullPoints.enumerated() {
            let gap = distance(point, location)
            if gap <= grabRadius && gap < (best?.gap ?? .greatestFiniteMagnitude) {
                best = (.hull(index), gap)
            }
        }
        // Start points only participate while the user is editing iterates —
        // so the border squares never hijack hull or target drags — except
        // in basic mode, where the single start square is always live.
        if isEditingIterates || mode == .basic {
            for (index, point) in startPoints.enumerated() {
                let gap = distance(point, location)
                if gap <= grabRadius && gap < (best?.gap ?? .greatestFiniteMagnitude) {
                    best = (.start(index), gap)
                }
            }
        }
        return best?.target
    }

    // MARK: Actions

    /// Keeps the iterate set consistent with the current hull: scheme-based
    /// sets regenerate from the hull's geometry, while custom and random
    /// layouts keep their shape and just get strays clamped back inside.
    /// With fewer than three hull points there is no interior, so the set
    /// empties until a hull exists.
    private func syncIteratesToHull() {
        let hull = convexHull(of: hullPoints)
        guard hull.count >= 3 else {
            startPoints = []
            return
        }
        if mode == .basic {
            // A single start iterate, defaulting to the triangle's centroid;
            // the user drags it anywhere inside.
            if let existing = startPoints.first {
                startPoints = [clampToConvexHull(existing, hull: hull)]
            } else {
                let centroid = CGPoint(x: hull.map(\.x).reduce(0, +) / CGFloat(hull.count),
                                       y: hull.map(\.y).reduce(0, +) / CGFloat(hull.count))
                startPoints = [centroid]
            }
            return
        }
        if iterateScheme == .custom || iterateScheme.isRandom {
            if startPoints.isEmpty, let generated = iterateScheme.points(inHull: hull, vertices: hullPoints, count: iterateCount) {
                startPoints = generated
            } else {
                startPoints = startPoints.map { clampToConvexHull($0, hull: hull) }
            }
        } else if let generated = iterateScheme.points(inHull: hull, vertices: hullPoints, count: iterateCount) {
            startPoints = generated
        }
    }

    /// Samples the hull's interior on a fine grid and records how many steps
    /// the algorithm needs from each cell, so the intensity mode paints a
    /// smooth gradient independent of the visible iterate set. Cells outside
    /// the hull are marked unsampled and stay unpainted — like the iterates
    /// themselves, the field only starts from inside the hull.
    ///
    /// The sampling runs in a cancellable background task, publishing a
    /// partial field after each batch of rows so the gradient sweeps in
    /// progressively and the user can stop a long build partway.
    ///
    /// While the user is dragging, `coarse` builds a quick low-resolution
    /// field for live feedback (no progress chip); the fine grid is rebuilt
    /// when the drag ends.
    private func rebuildIterationField(coarse: Bool = false) {
        fieldTask?.cancel()
        let hull = convexHull(of: hullPoints)
        guard mode == .paths, coloringMode == .intensity, hasRun,
              let p = queryPoint, hull.count >= 3, canvasSize != .zero else {
            iterationField = nil
            fieldImage = nil
            isBuildingField = false
            return
        }
        let cellSize: CGFloat = coarse ? 12 : 3
        let columns = Int(ceil(canvasSize.width / cellSize))
        let rows = Int(ceil(canvasSize.height / cellSize))
        guard columns > 0, rows > 0 else {
            iterationField = nil
            fieldImage = nil
            isBuildingField = false
            return
        }
        let vertices = hullPoints
        let strategy = stepStrategy
        let blockSize = blockSize
        isBuildingField = !coarse
        fieldProgress = 0
        fieldTask = Task.detached(priority: .userInitiated) {
            var counts = [Int](repeating: -1, count: columns * rows)
            var maxCount = 1
            let batchRows = 6
            var lastPublish = ContinuousClock.now
            let publishInterval: Duration = .milliseconds(16)
            for batchStart in stride(from: 0, to: rows, by: batchRows) {
                let batchEnd = min(batchStart + batchRows, rows)
                for row in batchStart..<batchEnd {
                    if Task.isCancelled { return }
                    for column in 0..<columns {
                        let start = CGPoint(x: (CGFloat(column) + 0.5) * cellSize,
                                            y: (CGFloat(row) + 0.5) * cellSize)
                        guard isInsideConvexHull(start, hull: hull) else { continue }
                        let steps = TriangleAlgorithm.stepCount(from: start, vertices: vertices, target: p,
                                                                strategy: strategy, blockSize: blockSize)
                        counts[row * columns + column] = steps
                        maxCount = max(maxCount, steps)
                    }
                }
                if Task.isCancelled { return }
                // Small or coarse grids finish several batches within one
                // frame; publishing each would update the glass progress
                // chip multiple times per frame, which Liquid Glass flags
                // as a fault. Publish at most once per frame, plus the
                // final batch so the result always lands.
                let isLastBatch = batchEnd == rows
                let now = ContinuousClock.now
                guard isLastBatch || now - lastPublish >= publishInterval else { continue }
                lastPublish = now
                let partial = IterationField(cellSize: cellSize, columns: columns,
                                             rows: rows, counts: counts, maxCount: maxCount)
                let progress = Double(batchEnd) / Double(rows)
                await MainActor.run {
                    // Re-check inside the main-actor hop: MainActor.run is not
                    // a cancellation point, so a build cancelled during the
                    // suspension must not resurrect a field the cancel cleared.
                    guard !Task.isCancelled else { return }
                    iterationField = partial
                    fieldImage = partial.makeImage(baseColor: PlatformColor(palette.intensityBase))
                    if !coarse {
                        fieldProgress = progress
                        if batchEnd == rows { isBuildingField = false }
                    }
                }
            }
        }
    }

    /// Stops an in-flight intensity-field build, keeping whatever batches
    /// have already been painted.
    private func cancelFieldBuild() {
        fieldTask?.cancel()
        fieldTask = nil
        isBuildingField = false
    }

    /// Samples the hull's interior and counts how many iterations the
    /// algorithm needs from each cell to reach the target, shading the hull
    /// in a single color whose intensity grows with the count.
    ///
    /// Runs in the same cancellable background pipeline as the intensity
    /// field; `coarse` gives quick low-resolution feedback during drags.
    private func rebuildPartition(coarse: Bool = false) {
        fieldTask?.cancel()
        let hull = convexHull(of: hullPoints)
        guard mode == .partition, let p = queryPoint,
              hull.count >= 3, canvasSize != .zero else {
            partitionField = nil
            partitionImage = nil
            isBuildingField = false
            return
        }
        let vertices = hullPoints
        let strategy = stepStrategy
        let blockSize = blockSize
        // Every cell runs a full trace, so the grid is a little denser than
        // the intensity field's but nowhere near per-pixel.
        let cellSize: CGFloat = coarse ? 10 : 2
        let columns = Int(ceil(canvasSize.width / cellSize))
        let rows = Int(ceil(canvasSize.height / cellSize))
        guard columns > 0, rows > 0 else {
            partitionField = nil
            partitionImage = nil
            isBuildingField = false
            return
        }
        let baseColor = PlatformColor(palette.intensityBase)
        isBuildingField = !coarse
        fieldProgress = 0
        fieldTask = Task.detached(priority: .userInitiated) {
            var counts = [Int](repeating: -1, count: columns * rows)
            var maxCount = 1
            let batchRows = max(6, rows / 12 + 1)
            var lastPublish = ContinuousClock.now
            let publishInterval: Duration = .milliseconds(16)
            for batchStart in stride(from: 0, to: rows, by: batchRows) {
                let batchEnd = min(batchStart + batchRows, rows)
                for row in batchStart..<batchEnd {
                    if Task.isCancelled { return }
                    for column in 0..<columns {
                        let start = CGPoint(x: (CGFloat(column) + 0.5) * cellSize,
                                            y: (CGFloat(row) + 0.5) * cellSize)
                        guard isInsideConvexHull(start, hull: hull) else { continue }
                        let steps = TriangleAlgorithm.stepCount(from: start, vertices: vertices, target: p,
                                                                strategy: strategy, blockSize: blockSize)
                        counts[row * columns + column] = steps
                        maxCount = max(maxCount, steps)
                    }
                }
                if Task.isCancelled { return }
                // Same once-per-frame throttle as the intensity field.
                let isLastBatch = batchEnd == rows
                let now = ContinuousClock.now
                guard isLastBatch || now - lastPublish >= publishInterval else { continue }
                lastPublish = now
                let partial = IterationField(cellSize: cellSize, columns: columns,
                                             rows: rows, counts: counts, maxCount: maxCount)
                let progress = Double(batchEnd) / Double(rows)
                await MainActor.run {
                    // Same re-check as the intensity field: don't let a
                    // cancelled build land one last write after the fact.
                    guard !Task.isCancelled else { return }
                    partitionField = partial
                    partitionImage = partial.makeImage(baseColor: baseColor)
                    if !coarse {
                        fieldProgress = progress
                        if batchEnd == rows { isBuildingField = false }
                    }
                }
            }
        }
    }



    // MARK: Undo, snapshots & starter presets

    private func currentSnapshot() -> CanvasSnapshot {
        CanvasSnapshot(
            hullPoints: hullPoints,
            queryPoint: queryPoint,
            startPoints: startPoints,
            wedgeOverrides: wedgeOverrides,
            iterateScheme: iterateScheme
        )
    }

    private func applySnapshot(_ snapshot: CanvasSnapshot) {
        hullPoints = snapshot.hullPoints
        queryPoint = snapshot.queryPoint
        startPoints = snapshot.startPoints
        wedgeOverrides = snapshot.wedgeOverrides
        iterateScheme = snapshot.iterateScheme
    }

    private func recordUndoSnapshot() {
        hasUserEditedCanvas = true
        let snapshot = currentSnapshot()
        if undoStack.last == snapshot { return }
        undoStack.append(snapshot)
        if undoStack.count > 30 {
            undoStack.removeFirst(undoStack.count - 30)
        }
    }

    private func undo() {
        guard let previous = undoStack.popLast() else { return }
        selectedPoint = nil
        applySnapshot(previous)
        if convexHull(of: hullPoints).count < 3 {
            trajectories = []
            runStart = nil
            isAnimating = false
            cancelFieldBuild()
            iterationField = nil
            fieldImage = nil
            partitionField = nil
            partitionImage = nil
            soundEngine.stop()
        } else if hasResult {
            recompute(animated: false)
        }
    }

    private func removeSelectedPoint() {
        guard let selected = selectedPoint else { return }
        selectedPoint = nil
        switch selected {
        case .hull(let index) where hullPoints.indices.contains(index):
            recordUndoSnapshot()
            hullPoints.remove(at: index)
            syncIteratesToHull()
            if convexHull(of: hullPoints).count < 3 {
                trajectories = []
                runStart = nil
                isAnimating = false
                cancelFieldBuild()
                iterationField = nil
                fieldImage = nil
                partitionField = nil
                partitionImage = nil
                soundEngine.stop()
            } else if hasResult {
                recompute(animated: false)
            }
        case .start(let index) where startPoints.indices.contains(index):
            recordUndoSnapshot()
            startPoints.remove(at: index)
            iterateScheme = .custom
            if startPoints.isEmpty {
                trajectories = []
                runStart = nil
                isAnimating = false
                soundEngine.stop()
            } else if hasResult {
                recompute(animated: false)
            }
        default:
            break
        }
    }

    /// Seeds a ready-to-run starter configuration centered in the canvas so
    /// first launch and mode switches feel immediately interactive.
    private func seedStarterCanvas(for targetMode: AppMode, in size: CGSize) {
        let cx = size.width / 2
        let cy = size.height * 0.48
        let radius = min(size.width * 0.36, size.height * 0.24)
        wedgeOverrides = [:]
        if targetMode == .basic {
            hullPoints = [
                CGPoint(x: cx, y: cy - radius),
                CGPoint(x: cx + radius * 0.92, y: cy + radius * 0.72),
                CGPoint(x: cx - radius * 0.92, y: cy + radius * 0.72)
            ]
            queryPoint = CGPoint(x: cx + radius * 0.16, y: cy + radius * 0.12)
            startPoints = [CGPoint(x: cx - radius * 0.44, y: cy + radius * 0.44)]
        } else {
            // Regular pentagon with a slightly off-center target so the very
            // first Studio run produces a clean, balanced composition.
            hullPoints = (0..<5).map { i in
                let angle = -CGFloat.pi / 2 + CGFloat(i) * 2 * .pi / 5
                return CGPoint(x: cx + radius * cos(angle),
                               y: cy + radius * sin(angle))
            }
            queryPoint = CGPoint(x: cx + radius * 0.12, y: cy + radius * 0.08)
            syncIteratesToHull()
        }
    }

    private func recompute(animated: Bool) {
        guard let p = queryPoint, !hullPoints.isEmpty, canvasSize != .zero else { return }
        if mode == .partition {
            rebuildPartition(coarse: activeDrag != nil)
            runStart = nil
            isAnimating = false
            soundEngine.stop()
            return
        }
        if animated, mode != .basic, iterateScheme.isRandom,
           let fresh = iterateScheme.points(inHull: convexHull(of: hullPoints), vertices: hullPoints, count: iterateCount),
           !fresh.isEmpty {
            startPoints = fresh
        }
        guard !startPoints.isEmpty else { return }
        trajectories = startPoints.map { start in
            let result = TriangleAlgorithm.trace(from: start, vertices: hullPoints, target: p,
                                                 strategy: stepStrategy, blockSize: blockSize)
            return Trajectory(points: result.points, steps: result.steps, outcome: result.outcome)
        }
        if mode == .paths, traceInteriorPoints {
            let hull = convexHull(of: hullPoints)
            let interior = hullPoints.filter { point in
                !hull.contains(point) && !startPoints.contains { distance($0, point) < 0.5 }
            }
            trajectories += interior.map { start in
                let result = TriangleAlgorithm.trace(from: start, vertices: hullPoints, target: p,
                                                     strategy: stepStrategy, blockSize: blockSize)
                return Trajectory(points: result.points, steps: result.steps, outcome: result.outcome,
                                  fromInteriorPoint: true)
            }
        }
        rebuildIterationField(coarse: activeDrag != nil)
        if animated, mode == .basic, manualStepping {
            showPivotExplanation = true
            revealedSteps = 0
            reviewedStep = 0
            runStart = nil
            isAnimating = false
            soundEngine.stop()
            if tutorialStep == .dragTarget || tutorialStep == .runIt {
                withAnimation(.spring(duration: 0.35)) { tutorialStep = .watchTrace }
            }
        } else if animated {
            showPivotExplanation = true
            reviewedStep = max((trajectories.first?.steps.count ?? 1) - 1, 0)
            runStart = Date()
            isAnimating = true
            playRunScore(target: p)
        } else {
            runStart = nil
            isAnimating = false
            soundEngine.stop()
        }
    }

    /// Turns the freshly computed trajectories into voices for the sound
    /// engine: one tick per step, pitched by how close the iterate is.
    private func playRunScore(target p: CGPoint) {
        guard soundOn else { return }
        let voices = trajectories.compactMap { trajectory -> SoundEngine.Voice? in
            guard let first = trajectory.points.first else { return nil }
            let initialGap = max(distance(first, p), 1)
            let gaps = trajectory.points.map { min(1, Double(distance($0, p) / initialGap)) }
            return SoundEngine.Voice(gaps: gaps, converged: trajectory.converged)
        }
        soundEngine.play(voices: voices, timeline: runTimeline)
    }

    /// Ends the trace playback early: the fully traced composition and the
    /// membership verdict appear immediately instead of step by step.
    private func stopTrace() {
        withAnimation(.spring(duration: 0.4)) { isAnimating = false }
        soundEngine.stop()
    }

    /// Empties the iterate set so the user can place a fresh one by hand.
    /// The trajectories go with it — they were traced from the old starts.
    private func clearIterates() {
        recordUndoSnapshot()
        selectedPoint = nil
        startPoints = []
        iterateScheme = .custom
        trajectories = []
        runStart = nil
        isAnimating = false
        soundEngine.stop()
    }

    private func clearAll(recordUndo: Bool = true) {
        if recordUndo && (!hullPoints.isEmpty || !wedgeOverrides.isEmpty) {
            recordUndoSnapshot()
        }
        selectedPoint = nil
        hullPoints = []
        trajectories = []
        runStart = nil
        isAnimating = false
        isEditingIterates = false
        isPaintingWedges = false
        wedgeOverrides = [:]
        syncIteratesToHull()
        cancelFieldBuild()
        iterationField = nil
        fieldImage = nil
        partitionField = nil
        partitionImage = nil
        soundEngine.stop()
        if canvasSize != .zero {
            queryPoint = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
        }
    }

    /// Returns the app to its clean default state: starter triangle in Learn
    /// mode with every strategy, coloring, and appearance setting restored.
    private func restart() {
        tutorialStep = nil
        isAmbient = false
        showCustomize = false
        showPaletteEditor = false
        showGuide = false
        isSavingToPhotos = false
        didSaveToPhotos = false
        savedCanvasByMode = [:]
        undoStack = []
        selectedPoint = nil
        hasUserEditedCanvas = false
        // Mode and algorithm choices.
        mode = .basic
        coloringMode = .paths
        stepStrategy = .toward
        blockSize = 4
        iterateScheme = .border
        iterateCount = 8
        manualStepping = false
        revealedSteps = 0
        reviewedStep = 0
        showPivotExplanation = true
        // Appearance and trace options.
        palette = .mondrian
        paintColor = .orange
        trajectoryLineWidth = 4.0
        hullLineWidth = 3.0
        pointMarkerSize = 6.0
        showBisector = false
        soundOn = true
        showVerdict = true
        useStoryIcons = false
        traceInteriorPoints = true
        exportResolution = .high
        clearAll(recordUndo: false)
        if canvasSize != .zero {
            seedStarterCanvas(for: .basic, in: canvasSize)
        }
    }

    private func randomExample(recordUndo: Bool = true) {
        guard canvasSize != .zero else { return }
        if recordUndo { recordUndoSnapshot() }
        selectedPoint = nil
        let w = canvasSize.width
        let h = canvasSize.height
        hullPoints = (0..<(mode == .basic ? 3 : Int.random(in: 5...8))).map { _ in
            CGPoint(
                x: CGFloat.random(in: 0.15 * w...0.85 * w),
                y: CGFloat.random(in: 0.2 * h...0.72 * h)
            )
        }
        queryPoint = CGPoint(
            x: CGFloat.random(in: 0.1 * w...0.9 * w),
            y: CGFloat.random(in: 0.15 * h...0.78 * h)
        )
        syncIteratesToHull()
        recompute(animated: true)
    }

    /// Replaces the hull's vertex set with random points on the boundary of
    /// the chosen shape, centered in the same canvas region the random
    /// example uses so the overlays don't cover it.
    ///
    /// Sampling is stratified: the boundary is split into as many equal
    /// segments as there are points and each point lands at a random spot
    /// within its own segment. That keeps the placement random while
    /// guaranteeing the whole outline is covered, so the hull actually
    /// reads as the chosen shape instead of an irregular polygon.
    private func applyShapePreset(_ shape: ShapePreset) {
        guard canvasSize != .zero else { return }
        let center = CGPoint(x: canvasSize.width / 2, y: 0.46 * canvasSize.height)
        let maxRadiusX = 0.35 * canvasSize.width
        let maxRadiusY = 0.26 * canvasSize.height

        // A deliberately small vertex set — 10 to 20 points — so each dot of
        // S stays individually readable instead of dissolving into an outline.
        func sampleCount(forPerimeter perimeter: CGFloat) -> Int {
            max(10, min(20, Int(perimeter / 60)))
        }

        /// The shape's own corners pinned exactly, with whatever remains of
        /// the point budget scattered stratified along the outline's edges.
        /// Everything comes back in perimeter order — downstream features
        /// like the Points of S iterates and the wedge fills between
        /// consecutive trajectories rely on neighbors in the array being
        /// neighbors on the outline.
        func sampledOutline(_ corners: [CGPoint]) -> [CGPoint] {
            let edges = corners.indices.map { (start: corners[$0], end: corners[($0 + 1) % corners.count]) }
            let lengths = edges.map { distance($0.start, $0.end) }
            let perimeter = lengths.reduce(0, +)
            let extra = max(0, sampleCount(forPerimeter: perimeter) - corners.count)
            guard extra > 0, perimeter > 0 else { return corners }
            // Arc-length position of every point, corner and extra alike.
            var positioned: [(position: CGFloat, point: CGPoint)] = []
            var walked: CGFloat = 0
            for (index, corner) in corners.enumerated() {
                positioned.append((walked, corner))
                walked += lengths[index]
            }
            for i in 0..<extra {
                let position = perimeter * (CGFloat(i) + .random(in: 0..<1)) / CGFloat(extra)
                var remaining = position
                for (index, edge) in edges.enumerated() where lengths[index] > 0 {
                    if remaining <= lengths[index] {
                        let t = remaining / lengths[index]
                        positioned.append((position, CGPoint(x: edge.start.x + (edge.end.x - edge.start.x) * t,
                                                             y: edge.start.y + (edge.end.y - edge.start.y) * t)))
                        break
                    }
                    remaining -= lengths[index]
                }
            }
            return positioned.sorted { $0.position < $1.position }.map(\.point)
        }

        func regularPolygon(sides: Int) -> [CGPoint] {
            let radius = min(maxRadiusX, maxRadiusY)
            return (0..<sides).map { i in
                let angle = -CGFloat.pi / 2 + CGFloat(i) * 2 * .pi / CGFloat(sides)
                return CGPoint(x: center.x + radius * cos(angle),
                               y: center.y + radius * sin(angle))
            }
        }

        let points: [CGPoint]
        switch shape {
        case .circle:
            let radius = min(maxRadiusX, maxRadiusY)
            let count = sampleCount(forPerimeter: 2 * .pi * radius)
            points = (0..<count).map { i in
                let angle = (Double(i) + .random(in: 0..<1)) * 2 * .pi / Double(count)
                return CGPoint(x: center.x + radius * cos(angle),
                               y: center.y + radius * sin(angle))
            }
        case .ellipse:
            // Ramanujan's perimeter approximation.
            let a = maxRadiusX, b = maxRadiusY
            let perimeter = CGFloat.pi * (3 * (a + b) - sqrt((3 * a + b) * (a + 3 * b)))
            let count = sampleCount(forPerimeter: perimeter)
            points = (0..<count).map { i in
                let angle = (Double(i) + .random(in: 0..<1)) * 2 * .pi / Double(count)
                return CGPoint(x: center.x + a * cos(angle),
                               y: center.y + b * sin(angle))
            }
        case .square:
            let half = min(maxRadiusX, maxRadiusY)
            points = sampledOutline([CGPoint(x: center.x - half, y: center.y - half),
                                     CGPoint(x: center.x + half, y: center.y - half),
                                     CGPoint(x: center.x + half, y: center.y + half),
                                     CGPoint(x: center.x - half, y: center.y + half)])
        case .diamond:
            points = sampledOutline([CGPoint(x: center.x, y: center.y - maxRadiusY),
                                     CGPoint(x: center.x + maxRadiusX, y: center.y),
                                     CGPoint(x: center.x, y: center.y + maxRadiusY),
                                     CGPoint(x: center.x - maxRadiusX, y: center.y)])
        case .pentagon:
            points = sampledOutline(regularPolygon(sides: 5))
        case .hexagon:
            points = sampledOutline(regularPolygon(sides: 6))
        case .star:
            // A five-pointed star, alternating outer and inner corners.
            // The five inner corners are points of S that lie strictly
            // inside the convex hull — S itself is not convex.
            let outer = min(maxRadiusX, maxRadiusY)
            let inner = outer * 0.45
            points = sampledOutline((0..<10).map { i in
                let radius = i.isMultiple(of: 2) ? outer : inner
                let angle = -CGFloat.pi / 2 + CGFloat(i) * .pi / 5
                return CGPoint(x: center.x + radius * cos(angle),
                               y: center.y + radius * sin(angle))
            })
        }

        recordUndoSnapshot()
        selectedPoint = nil
        hullPoints = points
        syncIteratesToHull()
        recompute(animated: true)
    }

    // MARK: Poster export

    /// ImageRenderer silently returns nil once the bitmap runs to hundreds
    /// of megapixels (8× on an iPad canvas). Cap the poster's pixel count so
    /// a big canvas renders at the largest workable scale instead of failing.
    private func posterScale(for resolution: ExportResolution) -> CGFloat {
        // Approximates posterContent's size: canvas plus matte and caption.
        let contentSize = CGSize(width: canvasSize.width + 56, height: canvasSize.height + 100)
        let maxPixels: CGFloat = 64_000_000
        let maxScale = sqrt(maxPixels / max(contentSize.width * contentSize.height, 1))
        return min(resolution.scale, maxScale)
    }

    private func sharePoster() {
        guard hasResult, !isAnimating, canvasSize != .zero, !isRenderingPoster else { return }
        isRenderingPoster = true
        Task { @MainActor in
            // ImageRenderer is main-actor bound, so the rasterization itself
            // briefly blocks the run loop; sleep one frame first so the
            // progress indicator is on screen before that happens.
            try? await Task.sleep(for: .milliseconds(50))
            defer { isRenderingPoster = false }
            let renderer = ImageRenderer(content: posterContent)
            renderer.scale = posterScale(for: exportResolution)
#if canImport(UIKit)
            guard let platformImage = renderer.uiImage else {
                showPosterRenderFailedAlert = true
                return
            }
            let image = Image(uiImage: platformImage)
            let pixelSize = CGSize(width: platformImage.size.width * platformImage.scale,
                                   height: platformImage.size.height * platformImage.scale)
#else
            guard let platformImage = renderer.nsImage else {
                showPosterRenderFailedAlert = true
                return
            }
            let image = Image(nsImage: platformImage)
            // NSImage reports points; the renderer's scale gives the pixel count.
            let pixelSize = CGSize(width: platformImage.size.width * renderer.scale,
                                   height: platformImage.size.height * renderer.scale)
#endif
            didSaveToPhotos = false
            poster = PosterImage(
                image: image,
                platformImage: platformImage,
                pixelSize: pixelSize
            )
        }
    }

    private var posterCaption: String {
        if mode == .partition { return "\(stepStrategy.captionName(blockSize: blockSize)) · iteration partition" }
        let steps = stepStrategy.captionName(blockSize: blockSize)
        guard let inside = membershipResult else { return "\(steps) · iteration limit reached" }
        return "\(steps) · \(inside ? "inside the hull" : "witness found")"
    }

    /// The finished composition matted and captioned like a gallery print.
    private var posterContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            Canvas { context, size in
                draw(in: &context, size: size, at: .now)
            }
            .frame(width: canvasSize.width, height: canvasSize.height)
            .background(palette.background)

            HStack(alignment: .firstTextBaseline) {
                Text("Triangle Algorithm")
                    .font(.system(.headline, design: .serif))
                Spacer()
                Text("\(palette.name) · \(posterCaption)")
                    .font(.system(.caption, design: .serif))
                    .opacity(0.7)
            }
            .foregroundStyle(palette.line)
        }
        .padding(28)
        .background(palette.background)
    }

    private func posterSheet(for poster: PosterImage) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                poster.image
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: isAccessibilityText ? 260 : 380)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
                    .padding(.horizontal, 24)
                    .opacity(isRenderingPoster ? 0.4 : 1)
                    .overlay {
                        if isRenderingPoster {
                            ProgressView("Rendering \(exportResolution.rawValue)…")
                                .padding(16)
                                .glassEffect(in: .rect(cornerRadius: 16))
                        }
                    }
                    .animation(.easeInOut(duration: 0.2), value: isRenderingPoster)

                VStack(spacing: 8) {
                    Picker("Resolution", selection: $exportResolution) {
                        ForEach(ExportResolution.allCases) { resolution in
                            Text(resolution.rawValue).tag(resolution)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Text("\(Int(poster.pixelSize.width)) × \(Int(poster.pixelSize.height)) px")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 24)
                .disabled(isRenderingPoster)

                ShareLink(
                    item: poster.image,
                    preview: SharePreview("Triangulography — \(palette.name)", image: poster.image)
                ) {
                    Label("Share poster", systemImage: "square.and.arrow.up")
                        .multilineTextAlignment(.center)
                        .frame(minWidth: 160)
                }
                .buttonStyle(.glassProminent)
                .disabled(isRenderingPoster)

                Button {
                    saveToPhotos(poster)
                } label: {
                    if isSavingToPhotos {
                        ProgressView()
                            .frame(minWidth: 160)
                    } else {
                        Label(didSaveToPhotos ? "Saved" : "Save to Photos",
                              systemImage: didSaveToPhotos ? "checkmark" : "square.and.arrow.down")
                            .multilineTextAlignment(.center)
                            .frame(minWidth: 160)
                    }
                }
                .buttonStyle(.glass)
                .disabled(isRenderingPoster || isSavingToPhotos || didSaveToPhotos)
            }
            .padding(.vertical, 28)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .mediumOrLargeDetents()
        .onChange(of: exportResolution) { _, _ in
            // Re-render the poster at the newly chosen scale.
            sharePoster()
        }
        .alert("Couldn't save to Photos", isPresented: $showSaveFailedAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Allow photo library access for Triangulography in Settings and try again.")
        }
    }

    /// Writes the rendered poster straight to the photo library, requesting
    /// add-only access the first time.
    private func saveToPhotos(_ poster: PosterImage) {
        guard !isSavingToPhotos else { return }
        isSavingToPhotos = true
        Task {
            defer { isSavingToPhotos = false }
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                showSaveFailedAlert = true
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAsset(from: poster.platformImage)
                }
                withAnimation(.easeInOut(duration: 0.2)) { didSaveToPhotos = true }
            } catch {
                showSaveFailedAlert = true
            }
        }
    }

    // MARK: Drawing

    private var drawsStoryTrajectories: Bool {
        useStoryIcons
            && hasRun
            && !isEditingIterates
            && (mode == .basic || (mode == .paths && coloringMode != .intensity))
    }

    private func spideyHasCaughtGoblin(at progress: Double) -> Bool {
        guard drawsStoryTrajectories, queryPoint != nil else { return false }
        return trajectories.contains { trajectory in
            trajectory.outcome == .converged && progress >= Double(max(trajectory.points.count - 1, 0))
        }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, at date: Date) {
        let progress: Double
        if isAnimating, let start = runStart {
            progress = runTimeline.progress(at: date.timeIntervalSince(start))
        } else if isManualRun {
            progress = Double(min(revealedSteps, totalSteps))
        } else {
            progress = .infinity
        }
        let spideyWon = spideyHasCaughtGoblin(at: progress)
        switch mode {
        case .paths:
            switch coloringMode {
            case .paths:
                break
            case .palette:
                drawMondrianRegions(in: &context, size: size, upTo: progress)
            case .intensity:
                drawIterationField(in: &context, size: size)
            }
        case .partition:
            drawPartitionField(in: &context)
        case .basic:
            break
        }
        drawHull(in: &context)
        switch mode {
        case .basic:
            drawTrajectories(in: &context, upTo: progress)
            drawAddedPivots(in: &context, upTo: progress)
            drawPivotDemo(in: &context, upTo: progress)
        case .paths:
            // The intensity field speaks for itself; trajectory polylines
            // would just cover it, so they stay off in that coloring.
            if coloringMode != .intensity {
                drawTrajectories(in: &context, upTo: progress)
            }
        case .partition:
            // The partition coloring stands alone — no paths on top.
            break
        }
        drawStartPoints(in: &context)
        drawHullPoints(in: &context)
        drawQueryPoint(in: &context, spideyWon: spideyWon)
        if drawsStoryTrajectories {
            drawStoryTrajectoryIcons(in: &context, upTo: progress, spideyWon: spideyWon)
        }
    }

    /// Basic mode's pivot demonstration. While the trace animates, a dashed
    /// line runs from the current iterate to the vertex chosen as pivot,
    /// with a ring calling the pivot out; once finished, every step's pivot
    /// line stays faintly visible so the whole run can be read back.
    ///
    /// Under the anti-zig-zag strategies a step can also involve vertices
    /// the iterate moves *away* from (weight donors) and a search direction
    /// that points at no vertex at all (a pairwise or block transfer), so
    /// the demo draws the search segment itself, rings the receivers, and
    /// marks donors with a struck-through ring.
    /// The pivot points the midpoint heuristic added during Basic mode's
    /// trace: a diamond at each, lettered M1, M2… like the corners, shown
    /// from the step that added it onward so the pivot set visibly grows.
    private func drawAddedPivots(in context: inout GraphicsContext, upTo progress: Double) {
        guard let trajectory = trajectories.first else { return }
        let r: CGFloat = pointMarkerSize * 0.75
        for (index, step) in trajectory.steps.enumerated() {
            guard let added = step.addedPivot, Double(index) <= progress else { continue }
            let m = added.point
            // A faint tie to both parents says what the point is the midpoint of.
            var ties = Path()
            for parent in added.parents {
                ties.move(to: m)
                ties.addLine(to: parent)
            }
            context.stroke(ties, with: .color(palette.target.opacity(0.35)),
                           style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
            var diamond = Path()
            diamond.move(to: CGPoint(x: m.x, y: m.y - r))
            diamond.addLine(to: CGPoint(x: m.x + r, y: m.y))
            diamond.addLine(to: CGPoint(x: m.x, y: m.y + r))
            diamond.addLine(to: CGPoint(x: m.x - r, y: m.y))
            diamond.closeSubpath()
            context.fill(diamond, with: .color(palette.target))
            context.stroke(diamond, with: .color(palette.background), lineWidth: 1.5)
            let label = Text(added.name)
                .font(.footnote.bold())
                .foregroundStyle(palette.line)
            context.draw(label, at: CGPoint(x: m.x + r + 9, y: m.y - r - 6))
        }
    }

    private func drawPivotDemo(in context: inout GraphicsContext, upTo progress: Double) {
        guard let trajectory = trajectories.first, !trajectory.steps.isEmpty else { return }
        let points = trajectory.points
        let steps = trajectory.steps
        let finished = progress >= Double(points.count - 1)
        if finished {
            for (index, step) in steps.enumerated() {
                drawStepGuides(step, from: points[index], in: &context, opacity: 0.3, lineWidth: 1.5)
            }
        }
        // While tracing, call out the step being drawn; once finished, the
        // step the explanation card is paged to (if the card is showing).
        if !finished || showPivotExplanation || isManualRun {
            // A manual run's focus is the step just taken (or about to be);
            // an auto run's is the one the card has been paged to.
            let reviewed = isManualRun ? revealedSteps : reviewedStep
            let index = finished
                ? min(max(reviewed, 0), steps.count - 1)
                : min(max(Int(progress), 0), steps.count - 1)
            let step = steps[index]
            drawStepGuides(step, from: points[index], in: &context, opacity: 0.8, lineWidth: 2)
            if finished {
                // Where the iterate stood when this step was taken.
                let origin = points[index]
                let haloRadius: CGFloat = useStoryIcons
                    ? StoryIcons.iconRadius(for: pointMarkerSize) + 4
                    : 7
                let halo = CGRect(x: origin.x - haloRadius, y: origin.y - haloRadius,
                                  width: haloRadius * 2, height: haloRadius * 2)
                context.stroke(Path(ellipseIn: halo), with: .color(palette.target), lineWidth: 2)
            }
            let ringRadius = useStoryIcons
                ? StoryIcons.iconRadius(for: pointMarkerSize) + 5
                : pointMarkerSize + 7
            for receiver in step.receivers {
                let ring = CGRect(x: receiver.x - ringRadius, y: receiver.y - ringRadius,
                                  width: ringRadius * 2, height: ringRadius * 2)
                context.stroke(Path(ellipseIn: ring), with: .color(palette.target), lineWidth: 3)
            }
            for donor in step.donors {
                let ring = CGRect(x: donor.x - ringRadius, y: donor.y - ringRadius,
                                  width: ringRadius * 2, height: ringRadius * 2)
                context.stroke(Path(ellipseIn: ring), with: .color(palette.line), lineWidth: 3)
                // A bar through the ring: this vertex is giving weight up.
                var bar = Path()
                bar.move(to: CGPoint(x: donor.x - ringRadius, y: donor.y))
                bar.addLine(to: CGPoint(x: donor.x + ringRadius, y: donor.y))
                context.stroke(bar, with: .color(palette.line), lineWidth: 3)
            }
            if step.kind == .midpoint {
                // The virtual pivot: the midpoint the two best pivots blend into.
                let r: CGFloat = pointMarkerSize * 0.7
                var diamond = Path()
                diamond.move(to: CGPoint(x: step.endpoint.x, y: step.endpoint.y - r))
                diamond.addLine(to: CGPoint(x: step.endpoint.x + r, y: step.endpoint.y))
                diamond.addLine(to: CGPoint(x: step.endpoint.x, y: step.endpoint.y + r))
                diamond.addLine(to: CGPoint(x: step.endpoint.x - r, y: step.endpoint.y))
                diamond.closeSubpath()
                context.fill(diamond, with: .color(palette.target))
            }
        }
    }

    /// The dashed search segment of one step plus thin guides to the
    /// vertices it involved: dashed in the target color toward receivers,
    /// dotted in the line color toward donors.
    private func drawStepGuides(_ step: TraceStep, from origin: CGPoint,
                                in context: inout GraphicsContext,
                                opacity: Double, lineWidth: CGFloat) {
        var search = Path()
        search.move(to: origin)
        search.addLine(to: step.endpoint)
        context.stroke(search, with: .color(palette.target.opacity(opacity)),
                       style: StrokeStyle(lineWidth: lineWidth, dash: [6, 4]))
        // A toward step's segment already ends at its receiver.
        let guidedReceivers = step.kind == .toward ? [] : step.receivers
        for receiver in guidedReceivers {
            var guide = Path()
            guide.move(to: origin)
            guide.addLine(to: receiver)
            context.stroke(guide, with: .color(palette.target.opacity(opacity * 0.6)),
                           style: StrokeStyle(lineWidth: max(1, lineWidth - 1), dash: [3, 4]))
        }
        for donor in step.donors {
            var guide = Path()
            guide.move(to: origin)
            guide.addLine(to: donor)
            context.stroke(guide, with: .color(palette.line.opacity(opacity * 0.6)),
                           style: StrokeStyle(lineWidth: max(1, lineWidth - 1), dash: [1, 4]))
        }
    }

    /// The iteration-count shading as a bitmap under the hull: one color,
    /// deepening with the number of steps needed from each point.
    private func drawPartitionField(in context: inout GraphicsContext) {
        guard let field = partitionField, let bitmap = partitionImage else { return }
        let rect = CGRect(x: 0, y: 0,
                          width: CGFloat(field.columns) * field.cellSize,
                          height: CGFloat(field.rows) * field.cellSize)
        // Interpolation smooths the sampled grid into a continuous gradient.
        let image = Image(decorative: bitmap, scale: 1).interpolation(.medium)
        context.draw(image, in: rect)
    }


    /// Starting iterate markers (squares), visible once a run exists or while
    /// the user is editing the iterate set.
    private func drawStartPoints(in context: inout GraphicsContext) {
        switch mode {
        case .basic:
            // The single start square is always live and draggable.
            break
        case .partition:
            // Partition mode has no starting iterates at all.
            return
        case .paths:
            // In the intensity coloring the squares belong to the hidden
            // trajectories, so they only appear while editing the iterate set.
            guard isEditingIterates || (hasRun && coloringMode != .intensity) else { return }
        }
        for (index, point) in startPoints.enumerated() {
            let isDragging = activeDrag == .start(index)
            let isSelected = selectedPoint == .start(index)
            if useStoryIcons {
                let r = StoryIcons.iconRadius(for: pointMarkerSize, isDragging: isDragging)
                if isDragging {
                    let halo = CGRect(x: point.x - (r + 12), y: point.y - (r + 12),
                                      width: (r + 12) * 2, height: (r + 12) * 2)
                    context.fill(Path(ellipseIn: halo), with: .color(Color.red.opacity(0.14)))
                    context.stroke(Path(ellipseIn: halo), with: .color(Color.red.opacity(0.45)), lineWidth: 1.5)
                }
                if isSelected {
                    let ringRadius = r + 5
                    let ring = CGRect(x: point.x - ringRadius, y: point.y - ringRadius,
                                      width: ringRadius * 2, height: ringRadius * 2)
                    context.stroke(Path(ellipseIn: ring), with: .color(palette.target), lineWidth: 2.5)
                } else if isEditingIterates {
                    let ringRadius = r + 4
                    let ring = CGRect(x: point.x - ringRadius, y: point.y - ringRadius,
                                      width: ringRadius * 2, height: ringRadius * 2)
                    context.stroke(Path(ellipseIn: ring), with: .color(palette.line.opacity(0.35)), lineWidth: 2)
                }
                // Once a run is active, `drawStoryTrajectoryIcons` fades the
                // starting iterate naturally as Spider-Man swings away from it.
                if !drawsStoryTrajectories || isDragging {
                    StoryIcons.drawSpiderMan(at: point, radius: r, outlineColor: palette.background, in: &context)
                }
                if mode == .basic {
                    let label = Text("I")
                        .font(.footnote.bold())
                        .foregroundStyle(palette.line)
                    context.draw(label, at: CGPoint(x: point.x + r + 8, y: point.y - r - 4))
                }
                continue
            }
            let base = pointMarkerSize * 0.8
            let half: CGFloat = isDragging ? base + 3 : base
            if isDragging {
                let halo = CGRect(x: point.x - 26, y: point.y - 26, width: 52, height: 52)
                context.fill(Path(ellipseIn: halo), with: .color(palette.line.opacity(0.14)))
                context.stroke(Path(ellipseIn: halo), with: .color(palette.line.opacity(0.45)), lineWidth: 1.5)
            }
            let square = CGRect(x: point.x - half, y: point.y - half,
                                width: half * 2, height: half * 2)
            context.fill(Path(roundedRect: square, cornerRadius: 1.5), with: .color(palette.line))
            if mode == .basic {
                let label = Text("I")
                    .font(.footnote.bold())
                    .foregroundStyle(palette.line)
                context.draw(label, at: CGPoint(x: point.x + half + 9, y: point.y - half - 6))
            }
            if isSelected {
                context.stroke(
                    Path(roundedRect: square.insetBy(dx: -5, dy: -5), cornerRadius: 3),
                    with: .color(palette.target),
                    lineWidth: 2.5
                )
            } else if isEditingIterates {
                context.stroke(
                    Path(roundedRect: square.insetBy(dx: -4, dy: -4), cornerRadius: 2),
                    with: .color(palette.line.opacity(0.35)),
                    lineWidth: 2
                )
            }
        }
    }

    private func drawHull(in context: inout GraphicsContext) {
        let hull = convexHull(of: hullPoints)
        guard hull.count >= 2 else { return }
        var path = Path()
        path.move(to: hull[0])
        for point in hull.dropFirst() { path.addLine(to: point) }
        path.closeSubpath()
        guard hullLineWidth > 0 else { return }
        context.stroke(path, with: .color(palette.line), lineWidth: hullLineWidth)
    }

    private func drawHullPoints(in context: inout GraphicsContext) {
        for (index, point) in hullPoints.enumerated() {
            let isDragging = activeDrag == .hull(index)
            let isSelected = selectedPoint == .hull(index)
            if useStoryIcons {
                let r = StoryIcons.iconRadius(for: pointMarkerSize, isDragging: isDragging)
                if isDragging {
                    let halo = CGRect(x: point.x - (r + 12), y: point.y - (r + 12),
                                      width: (r + 12) * 2, height: (r + 12) * 2)
                    context.fill(Path(ellipseIn: halo), with: .color(palette.vertex.opacity(0.16)))
                    context.stroke(Path(ellipseIn: halo), with: .color(palette.vertex.opacity(0.45)), lineWidth: 1.5)
                }
                if isSelected {
                    let ringRadius = r + 5
                    let ring = CGRect(x: point.x - ringRadius, y: point.y - ringRadius,
                                      width: ringRadius * 2, height: ringRadius * 2)
                    context.stroke(Path(ellipseIn: ring), with: .color(palette.target), lineWidth: 2.5)
                }
                StoryIcons.drawBuilding(at: point, radius: r, outlineColor: palette.background, in: &context)
                if mode == .basic {
                    let label = Text(vertexName(index))
                        .font(.footnote.bold())
                        .foregroundStyle(palette.line)
                    context.draw(label, at: CGPoint(x: point.x + r + 8, y: point.y - r - 4))
                }
                continue
            }
            let radius: CGFloat = isDragging ? pointMarkerSize + 3 : pointMarkerSize
            if isDragging {
                let halo = CGRect(x: point.x - 26, y: point.y - 26, width: 52, height: 52)
                context.fill(Path(ellipseIn: halo), with: .color(palette.vertex.opacity(0.16)))
                context.stroke(Path(ellipseIn: halo), with: .color(palette.vertex.opacity(0.45)), lineWidth: 1.5)
            }
            if isSelected {
                let ringRadius = radius + 6
                let ring = CGRect(x: point.x - ringRadius, y: point.y - ringRadius,
                                  width: ringRadius * 2, height: ringRadius * 2)
                context.stroke(Path(ellipseIn: ring), with: .color(palette.target), lineWidth: 2.5)
            }
            let rect = CGRect(x: point.x - radius, y: point.y - radius,
                              width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: rect), with: .color(palette.vertex))
            context.stroke(Path(ellipseIn: rect), with: .color(palette.background), lineWidth: 2)
            if mode == .basic {
                let label = Text(vertexName(index))
                    .font(.footnote.bold())
                    .foregroundStyle(palette.line)
                context.draw(label, at: CGPoint(x: point.x + radius + 9, y: point.y - radius - 6))
            }
        }
    }

    private func drawQueryPoint(in context: inout GraphicsContext, spideyWon: Bool = false) {
        guard let p = queryPoint else { return }
        let isDragging = activeDrag == .query
        if useStoryIcons {
            let r = StoryIcons.iconRadius(for: pointMarkerSize, isDragging: isDragging)
            if isDragging {
                let haloRadius = spideyWon ? r * 2.15 : (r + 13)
                let halo = CGRect(x: p.x - haloRadius, y: p.y - haloRadius,
                                  width: haloRadius * 2, height: haloRadius * 2)
                context.fill(Path(ellipseIn: halo), with: .color((spideyWon ? Color.orange : Color.green).opacity(0.16)))
                context.stroke(Path(ellipseIn: halo), with: .color((spideyWon ? Color.orange : Color.green).opacity(0.5)), lineWidth: 1.5)
            }
            // When Spider-Man has landed on Green Goblin, `drawStoryTrajectoryIcons`
            // draws the comic BANG starburst with Spider-Man triumphantly on top.
            if !spideyWon {
                StoryIcons.drawGreenGoblin(at: p, radius: r, outlineColor: palette.background, in: &context)
            }
            if mode == .basic {
                let label = Text("p")
                    .font(.footnote.bold())
                    .foregroundStyle(palette.line)
                let offset = spideyWon ? r * 1.95 : r
                context.draw(label, at: CGPoint(x: p.x + offset + 8, y: p.y - offset - 4))
            }
            return
        }
        let base = pointMarkerSize * 0.8
        let radius: CGFloat = isDragging ? base + 3 : base
        if isDragging {
            let halo = CGRect(x: p.x - 28, y: p.y - 28, width: 56, height: 56)
            context.fill(Path(ellipseIn: halo), with: .color(palette.target.opacity(0.16)))
            context.stroke(Path(ellipseIn: halo), with: .color(palette.target.opacity(0.5)), lineWidth: 1.5)
        }
        // Bullseye outer ring makes target p immediately distinguishable from
        // hull vertices even in Studio mode where letters are hidden.
        let ringRadius = radius + 4.5
        let ringRect = CGRect(x: p.x - ringRadius, y: p.y - ringRadius,
                              width: ringRadius * 2, height: ringRadius * 2)
        context.stroke(Path(ellipseIn: ringRect), with: .color(palette.background), lineWidth: 3.5)
        context.stroke(Path(ellipseIn: ringRect), with: .color(palette.target), lineWidth: 2)

        let rect = CGRect(x: p.x - radius, y: p.y - radius,
                          width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: rect), with: .color(palette.target))
        context.stroke(Path(ellipseIn: rect), with: .color(palette.background), lineWidth: 1.75)
        if mode == .basic {
            let label = Text("p")
                .font(.footnote.bold())
                .foregroundStyle(palette.line)
            context.draw(label, at: CGPoint(x: p.x + ringRadius + 8, y: p.y - ringRadius - 4))
        }
    }

    private func drawTrajectories(in context: inout GraphicsContext, upTo progress: Double) {
        guard hasRun else { return }

        for trajectory in trajectories {
            let points = trajectory.points
            guard !points.isEmpty else { continue }

            // Angular bars, in the manner of the painter's grid lines.
            // Width 0 hides the polylines and leaves just the markers.
            let (path, tip) = partialPolyline(points, upTo: progress)
            if trajectoryLineWidth > 0 {
                context.stroke(
                    path,
                    with: .color(palette.line),
                    style: StrokeStyle(lineWidth: trajectoryLineWidth, lineCap: .butt, lineJoin: .miter)
                )
            }

            let fullyRevealed = progress >= Double(points.count - 1)

            // Glowing tip while the trace is still moving (Spider-Man theme icons
            // render their fading trail and active/final icons on top in
            // `drawStoryTrajectoryIcons`).
            if !useStoryIcons, !fullyRevealed, let tip {
                let halo = CGRect(x: tip.x - 6, y: tip.y - 6, width: 12, height: 12)
                context.fill(Path(ellipseIn: halo), with: .color(palette.line.opacity(0.3)))
                let head = CGRect(x: tip.x - 3.5, y: tip.y - 3.5, width: 7, height: 7)
                context.fill(Path(ellipseIn: head), with: .color(palette.line))
            }

            // Witness marker: an ✕ at the final iterate proving p is outside.
            // A trace that merely ran out of iterations proves nothing, so it
            // ends in an open ring instead — and never claims a bisector.
            if fullyRevealed, let last = points.last {
                switch trajectory.outcome {
                case .witness:
                    if showBisector, let p = queryPoint {
                        drawBisector(between: last, and: p, in: &context)
                    }
                    if !useStoryIcons {
                        var cross = Path()
                        cross.move(to: CGPoint(x: last.x - 6, y: last.y - 6))
                        cross.addLine(to: CGPoint(x: last.x + 6, y: last.y + 6))
                        cross.move(to: CGPoint(x: last.x + 6, y: last.y - 6))
                        cross.addLine(to: CGPoint(x: last.x - 6, y: last.y + 6))
                        context.stroke(cross, with: .color(palette.line), lineWidth: 3)
                    }
                case .exhausted:
                    if !useStoryIcons {
                        let ring = CGRect(x: last.x - 5, y: last.y - 5, width: 10, height: 10)
                        context.stroke(Path(ellipseIn: ring), with: .color(palette.line), lineWidth: 2.5)
                    }
                case .converged:
                    break
                }
            }
        }
    }

    /// Topmost Spider-Man pass for active and completed runs:
    /// 1. Gradually fading Spidey afterimages across the most recent past iterations.
    /// 2. Spider-Man always drawn at full opacity in his current or final position.
    /// 3. A comic "BANG!" starburst with Spider-Man triumphantly on top whenever
    ///    he lands on Green Goblin.
    private func drawStoryTrajectoryIcons(
        in context: inout GraphicsContext,
        upTo progress: Double,
        spideyWon: Bool
    ) {
        let baseRadius = StoryIcons.iconRadius(for: pointMarkerSize)
        let trailWindow: Double = 6.5

        // Pass 1: Gradually fading Spidey icons from the last iterations.
        for trajectory in trajectories {
            let points = trajectory.points
            guard points.count > 1 else { continue }
            let lastIdx = points.count - 1
            let activeStep = min(progress, Double(lastIdx))
            let currentPos = partialPolyline(points, upTo: progress).1 ?? points[lastIdx]
            let latestCompleted = min(Int(floor(activeStep)), lastIdx)

            var lastDrawnPoint = currentPos
            var ghostsToDraw: [(point: CGPoint, radius: CGFloat, opacity: Double)] = []
            let maxGhosts = 5

            for i in stride(from: latestCompleted, through: 0, by: -1) {
                if ghostsToDraw.count >= maxGhosts { break }
                let stepsBack = activeStep - Double(i)
                if stepsBack <= 0.05 { continue }

                let pt = points[i]
                // Avoid stacking muddy duplicates when converging steps bunch together.
                let minGapFromTip = baseRadius * (spideyWon && trajectory.outcome == .converged ? 1.15 : 0.65)
                if distance(pt, currentPos) < minGapFromTip { continue }
                if distance(pt, lastDrawnPoint) < baseRadius * 0.60 { continue }

                // Discount any skipped micro-steps near convergence so the last
                // visible iterations still form a smooth, evenly fading trail.
                let skippedSteps = max(0, Int(floor(stepsBack)) - (ghostsToDraw.count + 1))
                let adjustedStepsBack = stepsBack - Double(skippedSteps)
                if adjustedStepsBack >= trailWindow { break }

                let t = max(0, 1.0 - adjustedStepsBack / trailWindow)
                let alpha = 0.65 * pow(t, 1.45)
                let ghostRadius = max(8, baseRadius * (0.74 + 0.20 * t))
                ghostsToDraw.append((pt, ghostRadius, alpha))
                lastDrawnPoint = pt
            }

            // Draw oldest → newest so fresher ghosts layer cleanly over older ones.
            for ghost in ghostsToDraw.reversed() {
                context.drawLayer { layer in
                    layer.opacity = ghost.opacity
                    StoryIcons.drawSpiderMan(
                        at: ghost.point,
                        radius: ghost.radius,
                        outlineColor: palette.background,
                        in: &layer
                    )
                }
            }
        }

        // Pass 2: Current / final Spider-Man icon (always visible at 100% opacity).
        for trajectory in trajectories {
            let points = trajectory.points
            guard let last = points.last else { continue }
            let fullyRevealed = progress >= Double(points.count - 1)

            if !fullyRevealed, let tip = partialPolyline(points, upTo: progress).1 {
                StoryIcons.drawSpiderMan(
                    at: tip,
                    radius: baseRadius,
                    outlineColor: palette.background,
                    in: &context
                )
            } else {
                switch trajectory.outcome {
                case .converged:
                    // Rendered once at Green Goblin's position with the Victory Bang below.
                    if queryPoint == nil {
                        StoryIcons.drawVictoryBang(
                            at: last,
                            radius: baseRadius,
                            outlineColor: palette.background,
                            in: &context
                        )
                    }
                case .witness:
                    StoryIcons.drawSpiderMan(
                        at: last,
                        radius: baseRadius,
                        outlineColor: palette.background,
                        in: &context
                    )
                    StoryIcons.drawWitnessBadge(
                        at: last,
                        iconRadius: baseRadius,
                        backgroundColor: palette.background,
                        lineColor: palette.line,
                        in: &context
                    )
                case .exhausted:
                    let ringR = baseRadius + 4
                    let ring = CGRect(x: last.x - ringR, y: last.y - ringR,
                                      width: ringR * 2, height: ringR * 2)
                    context.stroke(Path(ellipseIn: ring), with: .color(palette.line.opacity(0.6)), lineWidth: 2)
                    StoryIcons.drawSpiderMan(
                        at: last,
                        radius: baseRadius,
                        outlineColor: palette.background,
                        in: &context
                    )
                }
            }
        }

        // Pass 3: Victory Bang with Spider-Man on top when he lands on Green Goblin!
        if spideyWon, let p = queryPoint {
            let r = StoryIcons.iconRadius(for: pointMarkerSize, isDragging: activeDrag == .query)
            StoryIcons.drawVictoryBang(
                at: p,
                radius: r,
                outlineColor: palette.background,
                in: &context
            )
        }
    }

    /// The orthogonal bisector of the segment from a witness to the target:
    /// every hull vertex lies on the witness's side, so the dashed line
    /// visibly separates the target from the hull.
    private func drawBisector(between witness: CGPoint, and p: CGPoint, in context: inout GraphicsContext) {
        let dx = p.x - witness.x
        let dy = p.y - witness.y
        let gap = hypot(dx, dy)
        guard gap > 0 else { return }
        let mid = CGPoint(x: (witness.x + p.x) / 2, y: (witness.y + p.y) / 2)
        // Unit direction along the bisector, perpendicular to witness → target.
        let ux = -dy / gap
        let uy = dx / gap
        // Long enough to cross the whole canvas from any midpoint.
        let reach = canvasSize.width + canvasSize.height
        var line = Path()
        line.move(to: CGPoint(x: mid.x - ux * reach, y: mid.y - uy * reach))
        line.addLine(to: CGPoint(x: mid.x + ux * reach, y: mid.y + uy * reach))
        context.stroke(line, with: .color(palette.target),
                       style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
    }

    /// Fills the regions between consecutive trajectories with the palette's
    /// slice colors. Slice i is bounded by trajectory i traced inward, a
    /// bridge between the two tips, trajectory i+1 traced back outward, and
    /// the border segment between their start points (consecutive starts
    /// always share a screen edge, so closing the subpath runs straight
    /// along the border).
    private func drawMondrianRegions(in context: inout GraphicsContext, size: CGSize, upTo progress: Double) {
        let trajectories = wedgeTrajectories
        let n = trajectories.count
        guard hasRun, n >= 2 else { return }

        // Neutral slices first so accents paint over them where trajectories
        // cross each other. Nonzero winding keeps self-overlapping slices solid.
        let order = trajectories.indices.sorted { paletteSlice($0).isNeutral && !paletteSlice($1).isNeutral }

        for i in order {
            guard let path = wedgePath(i, upTo: progress) else { continue }
            context.fill(path, with: .color(paletteSlice(i).color))
        }

        // The user's hand-painted fills go on top of the palette's coloring,
        // leaving every unpainted wedge exactly as it was.
        for i in trajectories.indices {
            guard let color = wedgeOverrides[i],
                  let path = wedgePath(i, upTo: progress) else { continue }
            context.fill(path, with: .color(color))
        }
    }

    private func paletteSlice(_ i: Int) -> PaletteSlice {
        palette.slices[i % palette.slices.count]
    }

    /// The region between trajectory `i` and its neighbor, as drawn by
    /// `drawMondrianRegions` — shared by drawing and wedge hit-testing.
    private func wedgePath(_ i: Int, upTo progress: Double = .infinity) -> Path? {
        let trajectories = wedgeTrajectories
        let n = trajectories.count
        guard n >= 2 else { return nil }
        let a = revealedPoints(trajectories[i].points, upTo: progress)
        let b = revealedPoints(trajectories[(i + 1) % n].points, upTo: progress)
        guard let aStart = a.first, !b.isEmpty else { return nil }
        var path = Path()
        path.move(to: aStart)
        for point in a.dropFirst() { path.addLine(to: point) }
        for point in b.reversed() { path.addLine(to: point) }
        path.closeSubpath()
        return path
    }

    /// The wedge under `location`, checking the visually topmost first:
    /// painted wedges sit above accents, which sit above neutrals.
    private func wedgeIndex(at location: CGPoint) -> Int? {
        let trajectories = wedgeTrajectories
        let n = trajectories.count
        guard n >= 2 else { return nil }
        let order = trajectories.indices.sorted { paletteSlice($0).isNeutral && !paletteSlice($1).isNeutral }
        let painted = trajectories.indices.filter { wedgeOverrides[$0] != nil }.sorted(by: >)
        let unpainted = order.reversed().filter { wedgeOverrides[$0] == nil }
        for i in painted + unpainted {
            if let path = wedgePath(i), path.contains(location) { return i }
        }
        return nil
    }

    /// Paints the iteration-count field sampled across the whole canvas:
    /// each cell's color deepens with the number of steps the algorithm
    /// needs from that point, regardless of the visible iterate set.
    private func drawIterationField(in context: inout GraphicsContext, size: CGSize) {
        guard hasRun, let field = iterationField, let bitmap = fieldImage else { return }
        // One pixel per sampled cell, stretched over the canvas with
        // interpolation — much smoother and cheaper than per-cell rects.
        let rect = CGRect(x: 0, y: 0,
                          width: CGFloat(field.columns) * field.cellSize,
                          height: CGFloat(field.rows) * field.cellSize)
        let image = Image(decorative: bitmap, scale: 1).interpolation(.medium)
        context.draw(image, in: rect)
    }

    /// The iterate points revealed at `progress`, with the tip interpolated
    /// partway along the current segment for smooth animation.
    private func revealedPoints(_ points: [CGPoint], upTo progress: Double) -> [CGPoint] {
        guard points.count >= 2, progress < Double(points.count - 1) else { return points }
        let whole = max(0, Int(progress))
        var revealed = Array(points.prefix(whole + 1))
        let fraction = progress - Double(whole)
        if fraction > 0 {
            let a = points[whole]
            let b = points[whole + 1]
            revealed.append(CGPoint(x: a.x + (b.x - a.x) * fraction,
                                    y: a.y + (b.y - a.y) * fraction))
        }
        return revealed
    }

    /// Polyline through the revealed points.
    /// Returns the path and the current tip position.
    private func partialPolyline(_ points: [CGPoint], upTo progress: Double) -> (Path, CGPoint?) {
        let revealed = revealedPoints(points, upTo: progress)
        var path = Path()
        guard let first = revealed.first else { return (path, nil) }
        path.move(to: first)
        for point in revealed.dropFirst() { path.addLine(to: point) }
        return (path, revealed.last)
    }
}

#Preview {
    ContentView()
}

#Preview("With points") {
    ContentView(
        seedHullPoints: [
            CGPoint(x: 110, y: 190), CGPoint(x: 250, y: 150), CGPoint(x: 330, y: 260),
            CGPoint(x: 280, y: 380), CGPoint(x: 120, y: 340), CGPoint(x: 210, y: 250)
        ],
        seedQueryPoint: CGPoint(x: 220, y: 280)
    )
}

#Preview("Large Text") {
    ContentView()
        .environment(\.dynamicTypeSize, .accessibility3)
}

/// Sizes tightly to `content`'s natural height, and only introduces vertical
/// scrolling when the content actually exceeds `maxHeight`.
private struct FittingScrollBox<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder let content: () -> Content
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        let measured = content()
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { newHeight in
                if abs(newHeight - contentHeight) > 0.5 {
                    contentHeight = newHeight
                }
            }

        if contentHeight > maxHeight {
            ScrollView {
                measured
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: maxHeight)
        } else {
            measured
        }
    }
}
