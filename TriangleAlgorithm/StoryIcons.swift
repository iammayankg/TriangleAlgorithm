import SwiftUI

/// Custom vector canvas icons for the Spider-Man / Triangle Algorithm metaphor:
/// high-rise buildings for the hull vertices S, Green Goblin for the target p,
/// and Spider-Man for the moving iterates. Drawn directly with `GraphicsContext`
/// paths so they stay razor-sharp at up to 8× poster export resolution.
enum StoryIcons {
    /// Visual radius scaled from the user's `pointMarkerSize` setting so facial
    /// details remain legible even at default marker size.
    static func iconRadius(for markerSize: CGFloat, isDragging: Bool = false) -> CGFloat {
        max(12, markerSize * 2.15) + (isDragging ? 4 : 0)
    }

    // MARK: - High-rise building (hull vertex S)

    static func drawBuilding(
        at center: CGPoint,
        radius r: CGFloat,
        outlineColor: Color,
        in context: inout GraphicsContext
    ) {
        let tower = CGRect(x: center.x - 0.50 * r, y: center.y - 0.68 * r,
                           width: 1.00 * r, height: 1.58 * r)
        let crown = CGRect(x: center.x - 0.31 * r, y: center.y - 0.90 * r,
                           width: 0.62 * r, height: 0.25 * r)
        let leftWing = CGRect(x: center.x - 0.74 * r, y: center.y - 0.22 * r,
                              width: 0.28 * r, height: 1.12 * r)
        let rightWing = CGRect(x: center.x + 0.46 * r, y: center.y - 0.36 * r,
                               width: 0.28 * r, height: 1.26 * r)

        // Silhouette path for the crisp outer halo so the building separates
        // cleanly from dark hull lines and painted wedges.
        var silhouette = Path()
        silhouette.addRoundedRect(in: leftWing, cornerSize: CGSize(width: 0.06 * r, height: 0.06 * r))
        silhouette.addRoundedRect(in: rightWing, cornerSize: CGSize(width: 0.06 * r, height: 0.06 * r))
        silhouette.addRoundedRect(in: tower, cornerSize: CGSize(width: 0.07 * r, height: 0.07 * r))
        silhouette.addRoundedRect(in: crown, cornerSize: CGSize(width: 0.05 * r, height: 0.05 * r))

        var spire = Path()
        spire.move(to: CGPoint(x: center.x, y: center.y - 0.90 * r))
        spire.addLine(to: CGPoint(x: center.x, y: center.y - 1.14 * r))

        let haloWidth = max(2.5, r * 0.22)
        context.stroke(spire, with: .color(outlineColor),
                       style: StrokeStyle(lineWidth: haloWidth + 1, lineCap: .round))
        context.stroke(silhouette, with: .color(outlineColor),
                       style: StrokeStyle(lineWidth: haloWidth, lineJoin: .round))

        // Side wings (slightly darker steel blue for depth).
        let wingColor = Color(red: 0.16, green: 0.26, blue: 0.40)
        let towerColor = Color(red: 0.23, green: 0.37, blue: 0.55)
        let shadowColor = Color(red: 0.15, green: 0.25, blue: 0.39)

        context.fill(Path(roundedRect: leftWing, cornerRadius: 0.06 * r), with: .color(wingColor))
        context.fill(Path(roundedRect: rightWing, cornerRadius: 0.06 * r), with: .color(wingColor))

        // Main tower & setback crown.
        context.fill(Path(roundedRect: crown, cornerRadius: 0.05 * r), with: .color(shadowColor))
        context.fill(Path(roundedRect: tower, cornerRadius: 0.07 * r), with: .color(towerColor))

        // Subtle right-face shading on the main tower.
        let shade = CGRect(x: center.x + 0.14 * r, y: center.y - 0.68 * r,
                           width: 0.36 * r, height: 1.58 * r)
        context.fill(Path(roundedRect: shade, cornerRadius: 0.05 * r), with: .color(shadowColor.opacity(0.65)))

        // Spire antenna.
        context.stroke(spire, with: .color(shadowColor),
                       style: StrokeStyle(lineWidth: max(1.3, r * 0.11), lineCap: .round))

        // Lit window grid on the main tower (3 columns × 4 rows).
        let coolWindow = Color(red: 0.84, green: 0.93, blue: 1.0)
        let warmWindow = Color(red: 1.0, green: 0.88, blue: 0.44)
        let winW = 0.18 * r
        let winH = 0.18 * r
        for row in 0..<4 {
            for col in 0..<3 {
                let wx = center.x - 0.36 * r + CGFloat(col) * 0.27 * r
                let wy = center.y - 0.54 * r + CGFloat(row) * 0.29 * r
                let rect = CGRect(x: wx, y: wy, width: winW, height: winH)
                let isWarm = (row == 1 && col == 2) || (row == 2 && col == 0) || (row == 0 && col == 1)
                context.fill(Path(roundedRect: rect, cornerRadius: 0.03 * r),
                             with: .color(isWarm ? warmWindow : coolWindow))
            }
        }

        // Small windows on flanking wings.
        for row in 0..<3 {
            let ly = center.y - 0.08 * r + CGFloat(row) * 0.28 * r
            let leftWin = CGRect(x: center.x - 0.66 * r, y: ly, width: 0.12 * r, height: 0.15 * r)
            context.fill(Path(roundedRect: leftWin, cornerRadius: 0.02 * r), with: .color(coolWindow.opacity(0.85)))

            let ry = center.y - 0.20 * r + CGFloat(row) * 0.28 * r
            let rightWin = CGRect(x: center.x + 0.54 * r, y: ry, width: 0.12 * r, height: 0.15 * r)
            context.fill(Path(roundedRect: rightWin, cornerRadius: 0.02 * r),
                         with: .color(row == 1 ? warmWindow : coolWindow.opacity(0.85)))
        }

        // Ground lobby entrance.
        let door = CGRect(x: center.x - 0.13 * r, y: center.y + 0.64 * r,
                          width: 0.26 * r, height: 0.26 * r)
        context.fill(Path(roundedRect: door, cornerRadius: 0.03 * r),
                     with: .color(Color(red: 0.09, green: 0.14, blue: 0.22)))

        // Crisp base plinth.
        var base = Path()
        base.move(to: CGPoint(x: center.x - 0.80 * r, y: center.y + 0.91 * r))
        base.addLine(to: CGPoint(x: center.x + 0.80 * r, y: center.y + 0.91 * r))
        context.stroke(base, with: .color(shadowColor),
                       style: StrokeStyle(lineWidth: max(1.4, r * 0.12), lineCap: .round))
    }

    // MARK: - Green Goblin face (target point p)

    static func drawGreenGoblin(
        at center: CGPoint,
        radius r: CGFloat,
        outlineColor: Color,
        in context: inout GraphicsContext
    ) {
        let goblinGreen = Color(red: 0.24, green: 0.70, blue: 0.26)
        let darkGreen = Color(red: 0.14, green: 0.45, blue: 0.17)
        let hoodPurple = Color(red: 0.49, green: 0.18, blue: 0.68)
        let darkPurple = Color(red: 0.30, green: 0.10, blue: 0.45)
        let eyeYellow = Color(red: 1.0, green: 0.86, blue: 0.10)

        // Pointed goblin ears.
        var ears = Path()
        ears.move(to: CGPoint(x: center.x - 0.62 * r, y: center.y - 0.10 * r))
        ears.addLine(to: CGPoint(x: center.x - 1.08 * r, y: center.y - 0.32 * r))
        ears.addLine(to: CGPoint(x: center.x - 0.64 * r, y: center.y + 0.22 * r))
        ears.closeSubpath()

        ears.move(to: CGPoint(x: center.x + 0.62 * r, y: center.y - 0.10 * r))
        ears.addLine(to: CGPoint(x: center.x + 1.08 * r, y: center.y - 0.32 * r))
        ears.addLine(to: CGPoint(x: center.x + 0.64 * r, y: center.y + 0.22 * r))
        ears.closeSubpath()

        // Tapered angular goblin face.
        var face = Path()
        face.move(to: CGPoint(x: center.x - 0.72 * r, y: center.y - 0.24 * r))
        face.addQuadCurve(to: CGPoint(x: center.x, y: center.y - 0.46 * r),
                          control: CGPoint(x: center.x - 0.38 * r, y: center.y - 0.48 * r))
        face.addQuadCurve(to: CGPoint(x: center.x + 0.72 * r, y: center.y - 0.24 * r),
                          control: CGPoint(x: center.x + 0.38 * r, y: center.y - 0.48 * r))
        face.addQuadCurve(to: CGPoint(x: center.x + 0.56 * r, y: center.y + 0.48 * r),
                          control: CGPoint(x: center.x + 0.74 * r, y: center.y + 0.18 * r))
        face.addQuadCurve(to: CGPoint(x: center.x, y: center.y + 0.96 * r),
                          control: CGPoint(x: center.x + 0.30 * r, y: center.y + 0.86 * r))
        face.addQuadCurve(to: CGPoint(x: center.x - 0.56 * r, y: center.y + 0.48 * r),
                          control: CGPoint(x: center.x - 0.30 * r, y: center.y + 0.86 * r))
        face.addQuadCurve(to: CGPoint(x: center.x - 0.72 * r, y: center.y - 0.24 * r),
                          control: CGPoint(x: center.x - 0.74 * r, y: center.y + 0.18 * r))
        face.closeSubpath()

        // Classic pointed purple hood / cap sweeping up to a curved tip.
        var hood = Path()
        hood.move(to: CGPoint(x: center.x - 0.78 * r, y: center.y - 0.18 * r))
        hood.addQuadCurve(to: CGPoint(x: center.x + 0.36 * r, y: center.y - 1.12 * r),
                          control: CGPoint(x: center.x - 0.56 * r, y: center.y - 0.96 * r))
        hood.addQuadCurve(to: CGPoint(x: center.x + 0.78 * r, y: center.y - 0.18 * r),
                          control: CGPoint(x: center.x + 0.68 * r, y: center.y - 0.80 * r))
        hood.addQuadCurve(to: CGPoint(x: center.x, y: center.y - 0.36 * r),
                          control: CGPoint(x: center.x + 0.40 * r, y: center.y - 0.42 * r))
        hood.addQuadCurve(to: CGPoint(x: center.x - 0.78 * r, y: center.y - 0.18 * r),
                          control: CGPoint(x: center.x - 0.40 * r, y: center.y - 0.42 * r))
        hood.closeSubpath()

        // Outer contrast halo.
        let haloWidth = max(2.6, r * 0.22)
        context.stroke(ears, with: .color(outlineColor), style: StrokeStyle(lineWidth: haloWidth, lineJoin: .round))
        context.stroke(face, with: .color(outlineColor), style: StrokeStyle(lineWidth: haloWidth, lineJoin: .round))
        context.stroke(hood, with: .color(outlineColor), style: StrokeStyle(lineWidth: haloWidth, lineJoin: .round))

        // Fill ears, face, and purple hood.
        context.fill(ears, with: .color(goblinGreen))
        context.stroke(ears, with: .color(darkGreen), style: StrokeStyle(lineWidth: max(1, r * 0.08), lineJoin: .round))

        context.fill(face, with: .color(goblinGreen))
        context.stroke(face, with: .color(darkGreen), style: StrokeStyle(lineWidth: max(1.1, r * 0.09), lineJoin: .round))

        context.fill(hood, with: .color(hoodPurple))
        context.stroke(hood, with: .color(darkPurple), style: StrokeStyle(lineWidth: max(1.1, r * 0.09), lineJoin: .round))

        // Glowing fierce angled yellow eyes.
        var leftEye = Path()
        leftEye.move(to: CGPoint(x: center.x - 0.50 * r, y: center.y - 0.14 * r))
        leftEye.addLine(to: CGPoint(x: center.x - 0.10 * r, y: center.y + 0.04 * r))
        leftEye.addQuadCurve(to: CGPoint(x: center.x - 0.50 * r, y: center.y - 0.14 * r),
                             control: CGPoint(x: center.x - 0.36 * r, y: center.y + 0.22 * r))
        leftEye.closeSubpath()

        var rightEye = Path()
        rightEye.move(to: CGPoint(x: center.x + 0.50 * r, y: center.y - 0.14 * r))
        rightEye.addLine(to: CGPoint(x: center.x + 0.10 * r, y: center.y + 0.04 * r))
        rightEye.addQuadCurve(to: CGPoint(x: center.x + 0.50 * r, y: center.y - 0.14 * r),
                              control: CGPoint(x: center.x + 0.36 * r, y: center.y + 0.22 * r))
        rightEye.closeSubpath()

        context.fill(leftEye, with: .color(eyeYellow))
        context.fill(rightEye, with: .color(eyeYellow))
        context.stroke(leftEye, with: .color(darkGreen), style: StrokeStyle(lineWidth: max(1, r * 0.08), lineJoin: .round))
        context.stroke(rightEye, with: .color(darkGreen), style: StrokeStyle(lineWidth: max(1, r * 0.08), lineJoin: .round))

        // Wicked wide toothy grin.
        var mouth = Path()
        mouth.move(to: CGPoint(x: center.x - 0.44 * r, y: center.y + 0.34 * r))
        mouth.addQuadCurve(to: CGPoint(x: center.x + 0.44 * r, y: center.y + 0.34 * r),
                           control: CGPoint(x: center.x, y: center.y + 0.52 * r))
        mouth.addQuadCurve(to: CGPoint(x: center.x - 0.44 * r, y: center.y + 0.34 * r),
                           control: CGPoint(x: center.x, y: center.y + 0.80 * r))
        mouth.closeSubpath()

        context.fill(mouth, with: .color(Color(red: 0.12, green: 0.10, blue: 0.14)))

        // Crisp white teeth row inside grin.
        var teeth = Path()
        teeth.move(to: CGPoint(x: center.x - 0.34 * r, y: center.y + 0.40 * r))
        teeth.addQuadCurve(to: CGPoint(x: center.x + 0.34 * r, y: center.y + 0.40 * r),
                           control: CGPoint(x: center.x, y: center.y + 0.58 * r))
        context.stroke(teeth, with: .color(.white),
                       style: StrokeStyle(lineWidth: max(1.6, r * 0.14), lineCap: .round, dash: [max(1.5, r * 0.16), max(1, r * 0.07)]))
    }

    // MARK: - Spider-Man face (iterate)

    static func drawSpiderMan(
        at center: CGPoint,
        radius r: CGFloat,
        outlineColor: Color,
        in context: inout GraphicsContext
    ) {
        let maskRed = Color(red: 0.87, green: 0.12, blue: 0.16)
        let maskDarkRed = Color(red: 0.45, green: 0.05, blue: 0.08)
        let webInk = Color(red: 0.10, green: 0.08, blue: 0.10)

        // Classic tapered Spider-Man mask silhouette.
        var head = Path()
        head.move(to: CGPoint(x: center.x, y: center.y - 0.96 * r))
        head.addCurve(
            to: CGPoint(x: center.x + 0.82 * r, y: center.y - 0.14 * r),
            control1: CGPoint(x: center.x + 0.56 * r, y: center.y - 0.96 * r),
            control2: CGPoint(x: center.x + 0.84 * r, y: center.y - 0.58 * r)
        )
        head.addCurve(
            to: CGPoint(x: center.x, y: center.y + 0.96 * r),
            control1: CGPoint(x: center.x + 0.80 * r, y: center.y + 0.44 * r),
            control2: CGPoint(x: center.x + 0.38 * r, y: center.y + 0.96 * r)
        )
        head.addCurve(
            to: CGPoint(x: center.x - 0.82 * r, y: center.y - 0.14 * r),
            control1: CGPoint(x: center.x - 0.38 * r, y: center.y + 0.96 * r),
            control2: CGPoint(x: center.x - 0.80 * r, y: center.y + 0.44 * r)
        )
        head.addCurve(
            to: CGPoint(x: center.x, y: center.y - 0.96 * r),
            control1: CGPoint(x: center.x - 0.84 * r, y: center.y - 0.58 * r),
            control2: CGPoint(x: center.x - 0.56 * r, y: center.y - 0.96 * r)
        )
        head.closeSubpath()

        // Outer contrast halo.
        let haloWidth = max(2.6, r * 0.22)
        context.stroke(head, with: .color(outlineColor), style: StrokeStyle(lineWidth: haloWidth, lineJoin: .round))
        context.fill(head, with: .color(maskRed))

        // Webbing clipped inside the mask.
        context.drawLayer { layer in
            layer.clip(to: head)
            let nose = CGPoint(x: center.x, y: center.y - 0.04 * r)
            let webWidth = max(0.7, r * 0.055)
            var webs = Path()
            let spokeAngles: [CGFloat] = [-90, -45, 0, 45, 90, 135, 180, -135].map { $0 * .pi / 180 }
            for angle in spokeAngles {
                webs.move(to: nose)
                webs.addLine(to: CGPoint(x: nose.x + cos(angle) * r * 1.15,
                                         y: nose.y + sin(angle) * r * 1.15))
            }
            for ringScale in [0.42, 0.76] as [CGFloat] {
                let rr = r * ringScale
                webs.addEllipse(in: CGRect(x: nose.x - rr, y: nose.y - rr, width: rr * 2, height: rr * 2))
            }
            layer.stroke(webs, with: .color(webInk.opacity(0.42)), lineWidth: webWidth)
        }

        context.stroke(head, with: .color(maskDarkRed), lineWidth: max(1.1, r * 0.09))

        // Iconic large white Spider-Man eye lenses with bold black rims.
        var leftEye = Path()
        leftEye.move(to: CGPoint(x: center.x - 0.12 * r, y: center.y + 0.12 * r))
        leftEye.addQuadCurve(to: CGPoint(x: center.x - 0.66 * r, y: center.y - 0.30 * r),
                             control: CGPoint(x: center.x - 0.24 * r, y: center.y - 0.26 * r))
        leftEye.addQuadCurve(to: CGPoint(x: center.x - 0.12 * r, y: center.y + 0.12 * r),
                             control: CGPoint(x: center.x - 0.60 * r, y: center.y + 0.22 * r))
        leftEye.closeSubpath()

        var rightEye = Path()
        rightEye.move(to: CGPoint(x: center.x + 0.12 * r, y: center.y + 0.12 * r))
        rightEye.addQuadCurve(to: CGPoint(x: center.x + 0.66 * r, y: center.y - 0.30 * r),
                              control: CGPoint(x: center.x + 0.24 * r, y: center.y - 0.26 * r))
        rightEye.addQuadCurve(to: CGPoint(x: center.x + 0.12 * r, y: center.y + 0.12 * r),
                              control: CGPoint(x: center.x + 0.60 * r, y: center.y + 0.22 * r))
        rightEye.closeSubpath()

        let rimWidth = max(2.0, r * 0.17)
        context.fill(leftEye, with: .color(.white))
        context.fill(rightEye, with: .color(.white))
        context.stroke(leftEye, with: .color(webInk), style: StrokeStyle(lineWidth: rimWidth, lineJoin: .round))
        context.stroke(rightEye, with: .color(webInk), style: StrokeStyle(lineWidth: rimWidth, lineJoin: .round))
    }

    // MARK: - Victory Bang (Spider-Man catches Green Goblin)

    /// Comic-book starburst "BANG!" with Spider-Man triumphantly on top when an
    /// iterate converges onto Green Goblin.
    static func drawVictoryBang(
        at center: CGPoint,
        radius r: CGFloat,
        outlineColor: Color,
        in context: inout GraphicsContext
    ) {
        let comicInk = Color(red: 0.10, green: 0.08, blue: 0.12)
        let burstOrange = Color(red: 1.0, green: 0.36, blue: 0.12)
        let burstYellow = Color(red: 1.0, green: 0.86, blue: 0.14)

        // Asymmetric 12-spike comic starburst for energetic impact.
        let outerSpikes: [CGFloat] = [2.05, 1.72, 1.98, 1.68, 2.08, 1.76, 1.96, 1.70, 2.04, 1.74, 1.92, 1.78]
        let outerValleys: [CGFloat] = [1.14, 1.04, 1.12, 1.06, 1.16, 1.05, 1.12, 1.08, 1.15, 1.04, 1.10, 1.06]
        let outerBurst = starburstPath(
            center: center,
            radius: r,
            spikes: outerSpikes,
            valleys: outerValleys,
            rotation: -0.22
        )

        let innerSpikes: [CGFloat] = [1.56, 1.36, 1.52, 1.38, 1.58, 1.40, 1.50, 1.36, 1.56, 1.42, 1.50, 1.38]
        let innerValleys: [CGFloat] = [0.94, 0.88, 0.96, 0.90, 0.95, 0.88, 0.94, 0.90, 0.96, 0.88, 0.92, 0.90]
        let innerBurst = starburstPath(
            center: center,
            radius: r,
            spikes: innerSpikes,
            valleys: innerValleys,
            rotation: 0.04
        )

        // Contrast halo behind the entire starburst.
        let haloWidth = max(3.0, r * 0.26)
        context.stroke(outerBurst, with: .color(outlineColor), style: StrokeStyle(lineWidth: haloWidth, lineJoin: .round))

        // Layered orange-red and golden-yellow comic burst.
        context.fill(outerBurst, with: .color(burstOrange))
        context.stroke(outerBurst, with: .color(comicInk), style: StrokeStyle(lineWidth: max(1.4, r * 0.11), lineJoin: .round))
        context.fill(innerBurst, with: .color(burstYellow))
        context.stroke(innerBurst, with: .color(burstOrange.opacity(0.65)), style: StrokeStyle(lineWidth: max(0.8, r * 0.06), lineJoin: .round))

        // Tiny comic motion sparks outside a few peaks.
        let sparkAngles: [CGFloat] = [-2.55, -0.82, 0.45, 2.02]
        for (i, angle) in sparkAngles.enumerated() {
            let startDist = r * (i.isMultiple(of: 2) ? 2.15 : 2.05)
            let endDist = startDist + r * 0.34
            var spark = Path()
            spark.move(to: CGPoint(x: center.x + cos(angle) * startDist, y: center.y + sin(angle) * startDist))
            spark.addLine(to: CGPoint(x: center.x + cos(angle) * endDist, y: center.y + sin(angle) * endDist))
            context.stroke(spark, with: .color(outlineColor), style: StrokeStyle(lineWidth: max(2.8, r * 0.22), lineCap: .round))
            context.stroke(spark, with: .color(i.isMultiple(of: 2) ? burstOrange : burstYellow),
                           style: StrokeStyle(lineWidth: max(1.5, r * 0.11), lineCap: .round))
        }

        // Spider-Man victorious right on top of the bang!
        drawSpiderMan(
            at: center,
            radius: r * 1.06,
            outlineColor: Color(red: 1.0, green: 0.97, blue: 0.78),
            in: &context
        )
    }

    /// Compact `✕` witness badge tucked onto the corner of Spider-Man's final
    /// icon when p lies outside the convex hull.
    static func drawWitnessBadge(
        at center: CGPoint,
        iconRadius r: CGFloat,
        backgroundColor: Color,
        lineColor: Color,
        in context: inout GraphicsContext
    ) {
        let badgeCenter = CGPoint(x: center.x + 0.72 * r, y: center.y + 0.70 * r)
        let badgeR = max(5.5, r * 0.44)
        let circle = CGRect(x: badgeCenter.x - badgeR, y: badgeCenter.y - badgeR,
                            width: badgeR * 2, height: badgeR * 2)
        context.fill(Path(ellipseIn: circle), with: .color(backgroundColor))
        context.stroke(Path(ellipseIn: circle), with: .color(lineColor), lineWidth: max(1.4, r * 0.11))

        let arm = badgeR * 0.48
        var cross = Path()
        cross.move(to: CGPoint(x: badgeCenter.x - arm, y: badgeCenter.y - arm))
        cross.addLine(to: CGPoint(x: badgeCenter.x + arm, y: badgeCenter.y + arm))
        cross.move(to: CGPoint(x: badgeCenter.x + arm, y: badgeCenter.y - arm))
        cross.addLine(to: CGPoint(x: badgeCenter.x - arm, y: badgeCenter.y + arm))
        context.stroke(cross, with: .color(lineColor),
                       style: StrokeStyle(lineWidth: max(1.6, r * 0.13), lineCap: .round))
    }

    private static func starburstPath(
        center: CGPoint,
        radius r: CGFloat,
        spikes: [CGFloat],
        valleys: [CGFloat],
        rotation: CGFloat
    ) -> Path {
        let count = min(spikes.count, valleys.count)
        let step = (2 * .pi) / CGFloat(count)
        var path = Path()
        for i in 0..<count {
            let spikeAngle = rotation + CGFloat(i) * step
            let valleyAngle = spikeAngle + step * 0.5
            let spikePt = CGPoint(
                x: center.x + cos(spikeAngle) * r * spikes[i],
                y: center.y + sin(spikeAngle) * r * spikes[i]
            )
            let valleyPt = CGPoint(
                x: center.x + cos(valleyAngle) * r * valleys[i],
                y: center.y + sin(valleyAngle) * r * valleys[i]
            )
            if i == 0 {
                path.move(to: spikePt)
            } else {
                path.addLine(to: spikePt)
            }
            path.addLine(to: valleyPt)
        }
        path.closeSubpath()
        return path
    }
}

#Preview("Story Icons") {
    Canvas { context, size in
        let row1Y = size.height * 0.28
        let spacing = size.width / 4
        StoryIcons.drawBuilding(at: CGPoint(x: spacing, y: row1Y), radius: 30, outlineColor: .white, in: &context)
        StoryIcons.drawSpiderMan(at: CGPoint(x: spacing * 2, y: row1Y), radius: 30, outlineColor: .white, in: &context)
        StoryIcons.drawGreenGoblin(at: CGPoint(x: spacing * 3, y: row1Y), radius: 30, outlineColor: .white, in: &context)

        // Victory Bang + Witness final icon at large & canvas sizes.
        let row2Y = size.height * 0.52
        StoryIcons.drawVictoryBang(at: CGPoint(x: size.width * 0.34, y: row2Y), radius: 26, outlineColor: .white, in: &context)
        StoryIcons.drawSpiderMan(at: CGPoint(x: size.width * 0.68, y: row2Y), radius: 26, outlineColor: .white, in: &context)
        StoryIcons.drawWitnessBadge(at: CGPoint(x: size.width * 0.68, y: row2Y), iconRadius: 26, backgroundColor: .white, lineColor: .black, in: &context)

        // Fading Spidey iteration trail leading into a canvas-size Victory Bang.
        let row3Y = size.height * 0.74
        let steps = 6
        let startX = size.width * 0.14
        let endX = size.width * 0.80
        var trail = Path()
        trail.move(to: CGPoint(x: startX, y: row3Y))
        trail.addLine(to: CGPoint(x: endX, y: row3Y))
        context.stroke(trail, with: .color(.black), lineWidth: 3)

        for i in 0..<steps {
            let frac = CGFloat(i) / CGFloat(steps)
            let pt = CGPoint(x: startX + (endX - startX) * frac, y: row3Y)
            let stepsBack = Double(steps - i)
            let t = max(0, 1.0 - stepsBack / 6.5)
            let alpha = 0.65 * pow(t, 1.4)
            let scale = 0.74 + 0.20 * t
            context.drawLayer { layer in
                layer.opacity = alpha
                StoryIcons.drawSpiderMan(at: pt, radius: 14 * scale, outlineColor: .white, in: &layer)
            }
        }
        StoryIcons.drawVictoryBang(at: CGPoint(x: endX, y: row3Y), radius: 14, outlineColor: .white, in: &context)
    }
    .background(.white)
}
