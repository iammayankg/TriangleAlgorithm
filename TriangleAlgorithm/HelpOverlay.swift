import SwiftUI

/// Unified tabbed Guide & About sheet presented from the top-bar `?` button.
/// Replaces the old first-launch wall-of-text overlay and separate info popover.
struct GuideSheet: View {
    enum Tab: String, CaseIterable, Identifiable {
        case guide = "Quick Guide"
        case math = "The Math"

        var id: String { rawValue }
    }

    let palette: Palette
    var useStoryIcons: Bool = false
    let startLearnTutorial: () -> Void
    let startStudioTutorial: () -> Void
    let dismiss: () -> Void

    @State private var selectedTab: Tab = .guide
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .title3) private var stepIconWidth: CGFloat = 28
    @ScaledMetric(relativeTo: .subheadline) private var legendIconWidth: CGFloat = 20

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                tabSelector
                    .padding(.top, 4)
                    .padding(.bottom, 8)

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        switch selectedTab {
                        case .guide:
                            quickGuideContent
                        case .math:
                            mathContent
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Triangulography")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: dismiss)
                }
            }
        }
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
    }

    @ViewBuilder
    private var tabSelector: some View {
        if dynamicTypeSize.isAccessibilitySize {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Tab.allCases) { tab in
                        let isSelected = selectedTab == tab
                        Button {
                            selectedTab = tab
                        } label: {
                            Text(tab.rawValue)
                                .font(.footnote.weight(isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? Color.white : .primary)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(
                                    Capsule()
                                        .fill(isSelected ? Color.accentColor : Color.secondary.opacity(0.14))
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                    }
                }
                .padding(.horizontal, 16)
            }
        } else {
            Picker("Guide section", selection: $selectedTab) {
                ForEach(Tab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 16)
        }
    }

    // MARK: - Quick Guide tab

    @ViewBuilder
    private var quickGuideContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Interactive walkthroughs")
                .font(.headline)
            let tileLayout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 10))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            tileLayout {
                tutorialTile(
                    title: "Learn tour",
                    subtitle: "Step through one triangle",
                    icon: "graduationcap.fill",
                    action: startLearnTutorial
                )
                tutorialTile(
                    title: "Studio tour",
                    subtitle: "Shapes, slices & painting",
                    icon: "paintpalette.fill",
                    action: startStudioTutorial
                )
            }
        }

        Divider()

        VStack(alignment: .leading, spacing: 14) {
            Text("Core workflow")
                .font(.headline)

            stepRow(
                icon: "hand.tap",
                title: "Tap & drag on the canvas",
                detail: "Tap empty space to add hull vertices, drag any dot or the bullseye target p, or tap an existing point to remove it. Undo lives at the top left."
            )
            stepRow(
                icon: "play.fill",
                title: "Press Run",
                detail: "Watch iterates walk toward p with sound. Converging paths prove p is inside the hull; a ✕ marks a witness proving it is outside."
            )
            stepRow(
                icon: "slider.horizontal.3",
                title: "Style & Algorithm",
                detail: "In Learn, use Auto or Step to inspect each pivot decision. In Studio, open Style to switch between Paths, Slices, and Intensity, pick art themes, paint wedges, or test anti-zig-zag strategies."
            )
            stepRow(
                icon: "square.and.arrow.up",
                title: "Export posters",
                detail: "Tap Share up top to export your finished run as a gallery-matted print at up to 8× resolution."
            )
        }

        Divider()

        VStack(alignment: .leading, spacing: 10) {
            Text("Canvas legend")
                .font(.headline)
            if useStoryIcons {
                legendRow(icon: "building.2.fill", tint: Color(red: 0.23, green: 0.37, blue: 0.55), text: "High-rise buildings — hull vertices S (tap to select, drag to move)")
                legendRow(icon: "face.smiling.inverse", tint: Color(red: 0.24, green: 0.70, blue: 0.26), text: "Villain — target point p (drag anywhere)")
                legendRow(icon: "figure.run", tint: Color(red: 0.87, green: 0.12, blue: 0.16), text: "Skyline hero — starting & moving iterates inside the hull")
            } else {
                legendRow(icon: "circle.fill", tint: palette.vertex, text: "Solid dots — hull vertices S (tap to select, drag to move)")
                legendRow(icon: "target", tint: palette.target, text: "Bullseye dot — target point p (drag anywhere)")
                legendRow(icon: "square.fill", tint: palette.line, text: "Squares — starting iterates inside the hull")
            }
            legendRow(icon: "xmark", tint: palette.line, text: "✕ — witness proving p is outside the hull")
            legendRow(icon: "circle.lefthalf.filled", tint: palette.intensityBase, text: "Gradient — deeper color means more iterations (Intensity)")
        }
    }

    private func tutorialTile(title: String, subtitle: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                Text(title)
                    .font(.subheadline.bold())
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.secondary.opacity(0.1))
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func stepRow(icon: String, title: String, detail: String) -> some View {
        if dynamicTypeSize >= .accessibility3 {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: icon)
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                    Text(title)
                        .font(.subheadline.bold())
                }
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } else {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                    .frame(minWidth: stepIconWidth)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.subheadline.bold())
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func legendRow(icon: String, tint: Color, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(tint)
                .frame(minWidth: legendIconWidth)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - The Math tab

    @ViewBuilder
    private var mathContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Kalantari's Triangle Algorithm")
                .font(.headline)
            Text("Triangulography is based on Kalantari's Triangle Algorithm, which answers a fundamental geometric question: does a given point p lie in the convex hull of a set of n points v₁, v₂, …, vₙ?")
            Text("To picture the convex hull, imagine hammering a nail into a flat board at each point and stretching a rubber band around all of them. When you let go, the band wraps snugly around the outermost nails. The band and the entire region inside it form the convex hull.")
            Text("Now imagine that p is a villain's location and p′ is a skyline hero's current position inside the hull. The hero cannot move directly toward the villain. Instead, they must use one of the given points as a pivot: a point v qualifies as a pivot if its distance from p′ is at least its distance from p.")
            Text("Once they choose a pivot v, the hero anchors a line to it and pulls themselves along the segment from p′ to v, stopping at the point closest to the villain. This becomes their new position, and the process repeats.")
            Text("If the villain lies inside the convex hull, the hero gets arbitrarily close to them. If at any stage no valid pivot exists, the current position becomes a witness proving the villain lies outside the hull — and the orthogonal bisector between witness and target strictly separates them.")
            Text("Near a facet, classic toward steps can zig-zag between two corners. Under Algorithm, you can compare remedies from the literature: the midpoint heuristic, away-step Frank–Wolfe, pairwise MDM transfers, and guarded block transfers.")
        }
        .font(.callout)

        Divider()

        VStack(alignment: .leading, spacing: 12) {
            Text("Iteration intensity")
                .font(.headline)
            Text("In Studio mode, Intensity ignores individual iterates and samples a fine grid across the hull's interior, running the algorithm from every cell. The more steps a starting point needs to converge or find a witness, the deeper it is shaded in the theme's accent color.")
        }
        .font(.callout)
    }
}

#Preview {
    GuideSheet(
        palette: .mondrian,
        startLearnTutorial: {},
        startStudioTutorial: {},
        dismiss: {}
    )
}
#Preview("Large Text") {
    GuideSheet(
        palette: .mondrian,
        useStoryIcons: true,
        startLearnTutorial: {},
        startStudioTutorial: {},
        dismiss: {}
    )
    .environment(\.dynamicTypeSize, .accessibility3)
}

