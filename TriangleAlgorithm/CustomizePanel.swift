import SwiftUI

/// Tabs inside the unified Customize sheet (iPhone) and inspector (iPad).
enum CustomizeTab: String, CaseIterable, Identifiable {
    case style = "Style"
    case algorithm = "Algorithm"
    case canvas = "Canvas"

    var id: String { rawValue }
}

/// Live-previewing studio and algorithm controls. Presented as an interactive
/// half-sheet on iPhone (so the user can drag the canvas while tweaking) and
/// as a docked trailing inspector column on iPad.
struct CustomizePanel: View {
    let isStudioMode: Bool
    let hasRun: Bool
    let canEditIterates: Bool

    @Binding var selectedTab: CustomizeTab
    @Binding var palette: Palette
    let customPalette: Palette
    @Binding var coloringMode: ColoringMode
    @Binding var iterateScheme: IterateScheme
    @Binding var iterateCount: Int
    @Binding var stepStrategy: StepStrategy
    @Binding var blockSize: Int
    @Binding var showBisector: Bool
    @Binding var traceInteriorPoints: Bool
    @Binding var trajectoryLineWidth: Double
    @Binding var hullLineWidth: Double
    @Binding var pointMarkerSize: Double
    @Binding var soundOn: Bool
    @Binding var showVerdict: Bool
    @Binding var useStoryIcons: Bool

    let onEditCustomPalette: () -> Void
    let onStartPainting: () -> Void
    let onStartEditingIterates: () -> Void
    let onRequestRestart: () -> Void
    let onDismiss: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var strategyIconWidth: CGFloat = 24
    @ScaledMetric(relativeTo: .caption) private var swatchWidth: CGFloat = 14
    @ScaledMetric(relativeTo: .caption) private var swatchHeight: CGFloat = 22

    private var availableTabs: [CustomizeTab] {
        isStudioMode ? CustomizeTab.allCases : [.algorithm, .canvas]
    }

    private var activeTabBinding: Binding<CustomizeTab> {
        Binding(
            get: {
                availableTabs.contains(selectedTab) ? selectedTab : (availableTabs.first ?? .algorithm)
            },
            set: { selectedTab = $0 }
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                tabSelector
                    .padding(.top, 4)
                    .padding(.bottom, 10)

                Form {
                    switch activeTabBinding.wrappedValue {
                    case .style:
                        styleSections
                    case .algorithm:
                        algorithmSections
                    case .canvas:
                        canvasSections
                    }
                }
            }
            .navigationTitle(isStudioMode ? "Customize" : "Algorithm & Canvas")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: onDismiss)
                }
            }
        }
    }

    /// Segmented control at standard sizes; switches to a horizontally scrollable
    /// full-label pill bar at Accessibility Dynamic Type sizes so tab titles
    /// like "Algorithm" never truncate.
    @ViewBuilder
    private var tabSelector: some View {
        if dynamicTypeSize.isAccessibilitySize {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(availableTabs) { tab in
                        let isSelected = activeTabBinding.wrappedValue == tab
                        Button {
                            selectedTab = tab
                        } label: {
                            Text(tab.rawValue)
                                .font(.subheadline.weight(isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? Color.white : .primary)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 16)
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
            Picker("Section", selection: activeTabBinding) {
                ForEach(availableTabs) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 16)
        }
    }

    // MARK: - Style tab

    @ViewBuilder
    private var styleSections: some View {
        Section("Look") {
            if dynamicTypeSize.isAccessibilitySize {
                ForEach(ColoringMode.allCases) { coloring in
                    Button {
                        coloringMode = coloring
                    } label: {
                        HStack(spacing: 12) {
                            Text(coloring.shortName)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                            Spacer()
                            if coloringMode == coloring {
                                Image(systemName: "checkmark")
                                    .font(.footnote.bold())
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(coloringMode == coloring ? [.isSelected] : [])
                }
            } else {
                Picker("Coloring", selection: $coloringMode) {
                    ForEach(ColoringMode.allCases) { coloring in
                        Text(coloring.shortName).tag(coloring)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }

            if coloringMode == .palette {
                Button(action: onStartPainting) {
                    Label("Paint wedges on canvas", systemImage: "paintbrush")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .disabled(!hasRun)
                if !hasRun {
                    Text("Press Run first to generate wedges you can hand-paint.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }

        Section("Theme") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Palette.all) { item in
                        themeCard(for: item, isSelected: palette.id == item.id) {
                            palette = item
                        }
                    }
                    themeCard(for: customPalette, isSelected: palette.id == "Custom") {
                        palette = customPalette
                    }
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 2)
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))

            Button(action: onEditCustomPalette) {
                Label("Customize palette colors…", systemImage: "paintpalette")
            }
        }

        if coloringMode != .intensity {
            Section {
                Picker("Layout", selection: $iterateScheme) {
                    Section("Deterministic") {
                        Text(IterateScheme.border.name).tag(IterateScheme.border)
                        Text(IterateScheme.corners.name).tag(IterateScheme.corners)
                        Text(IterateScheme.pointsOfS.name).tag(IterateScheme.pointsOfS)
                    }
                    Section("Patterned") {
                        Text(IterateScheme.ring.name).tag(IterateScheme.ring)
                        Text(IterateScheme.grid.name).tag(IterateScheme.grid)
                        Text(IterateScheme.spiral.name).tag(IterateScheme.spiral)
                    }
                    Section {
                        Text(IterateScheme.random.name).tag(IterateScheme.random)
                        Text(IterateScheme.custom.name).tag(IterateScheme.custom)
                    }
                }

                if iterateScheme != .custom && iterateScheme != .pointsOfS {
                    Stepper(value: $iterateCount, in: 4...24) {
                        LabeledContent("Count", value: "\(iterateCount)")
                            .monospacedDigit()
                    }
                }

                Button(action: onStartEditingIterates) {
                    Label("Edit iterates on canvas", systemImage: "square.and.pencil")
                }
                .disabled(!canEditIterates)
            } header: {
                Text("Starting iterates")
            } footer: {
                Text("Choose how starting points are placed inside the hull, or place and drag them by hand.")
            }
        }
    }

    private func themeCard(for item: Palette, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(item.line)
                        .frame(width: min(swatchWidth, 24), height: min(swatchHeight, 34))
                    ForEach(Array(item.accentColors.prefix(4).enumerated()), id: \.offset) { _, color in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(color)
                            .frame(width: min(swatchWidth, 24), height: min(swatchHeight, 34))
                    }
                }
                .padding(5)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(item.background)
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .strokeBorder(.secondary.opacity(0.25), lineWidth: 0.75)
                        )
                )

                Text(item.name)
                    .font(.caption.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 1.75)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.name) theme\(isSelected ? ", selected" : "")")
    }

    // MARK: - Algorithm tab

    @ViewBuilder
    private var algorithmSections: some View {
        Section {
            ForEach(StepStrategy.allCases) { strategy in
                Button {
                    stepStrategy = strategy
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: strategy.symbol)
                            .frame(minWidth: strategyIconWidth)
                            .foregroundStyle(stepStrategy == strategy ? Color.accentColor : .secondary)
                        Text(strategy.name)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        if stepStrategy == strategy {
                            Image(systemName: "checkmark")
                                .font(.footnote.bold())
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(stepStrategy == strategy ? [.isSelected] : [])
            }

            if stepStrategy == .block {
                Stepper(value: $blockSize, in: 1...16) {
                    LabeledContent("Block size k", value: "\(blockSize)")
                        .monospacedDigit()
                }
            }
        } header: {
            Text("Step strategy")
        } footer: {
            Text(stepStrategy.summary)
        }

        Section("Trace options") {
            Toggle(isOn: $showBisector) {
                Label("Witness bisector", systemImage: "line.diagonal")
            }
            if isStudioMode {
                Toggle(isOn: $traceInteriorPoints) {
                    Label("Interior points trace", systemImage: "point.3.filled.connected.trianglepath.dotted")
                }
            }
        }
    }

    // MARK: - Canvas tab

    @ViewBuilder
    private var canvasSections: some View {
        Section {
            Toggle(isOn: $useStoryIcons) {
                Label("Skyline Hero icons", systemImage: "building.2.fill")
            }
        } header: {
            Text("Icons")
        } footer: {
            Text("Shows hull vertices as high-rise buildings, the target p as the villain, and iterates as the skyline hero.")
        }

        Section {
            VStack(alignment: .leading, spacing: 4) {
                LabeledContent("Trajectories", value: trajectoryLineWidth.formatted())
                    .monospacedDigit()
                Slider(value: $trajectoryLineWidth, in: 0...10, step: 0.5)
            }
            VStack(alignment: .leading, spacing: 4) {
                LabeledContent("Convex hull", value: hullLineWidth.formatted())
                    .monospacedDigit()
                Slider(value: $hullLineWidth, in: 0...10, step: 0.5)
            }
            VStack(alignment: .leading, spacing: 4) {
                LabeledContent("Point markers", value: pointMarkerSize.formatted())
                    .monospacedDigit()
                Slider(value: $pointMarkerSize, in: 0.5...20, step: 0.5)
            }
        } header: {
            Text("Line & marker size")
        } footer: {
            Text("Set a line width to 0 to hide that line entirely.")
        }

        Section("Feedback") {
            Toggle(isOn: $soundOn) {
                Label("Sound", systemImage: soundOn ? "speaker.wave.2" : "speaker.slash")
            }
            Toggle(isOn: $showVerdict) {
                Label("Show verdict pill", systemImage: "checkmark.circle")
            }
        }

        Section {
            Button(role: .destructive, action: onRequestRestart) {
                Label("Reset all settings & canvas…", systemImage: "arrow.counterclockwise")
            }
        }
    }
}

#Preview {
    CustomizePanel(
        isStudioMode: true,
        hasRun: true,
        canEditIterates: true,
        selectedTab: .constant(.style),
        palette: .constant(.mondrian),
        customPalette: .custom(from: .initial),
        coloringMode: .constant(.palette),
        iterateScheme: .constant(.pointsOfS),
        iterateCount: .constant(8),
        stepStrategy: .constant(.toward),
        blockSize: .constant(4),
        showBisector: .constant(false),
        traceInteriorPoints: .constant(true),
        trajectoryLineWidth: .constant(4),
        hullLineWidth: .constant(3),
        pointMarkerSize: .constant(6),
        soundOn: .constant(true),
        showVerdict: .constant(true),
        useStoryIcons: .constant(true),
        onEditCustomPalette: {},
        onStartPainting: {},
        onStartEditingIterates: {},
        onRequestRestart: {},
        onDismiss: {}
    )
}

#Preview("Large Text") {
    CustomizePanel(
        isStudioMode: true,
        hasRun: true,
        canEditIterates: true,
        selectedTab: .constant(.style),
        palette: .constant(.mondrian),
        customPalette: .custom(from: .initial),
        coloringMode: .constant(.palette),
        iterateScheme: .constant(.pointsOfS),
        iterateCount: .constant(8),
        stepStrategy: .constant(.toward),
        blockSize: .constant(4),
        showBisector: .constant(false),
        traceInteriorPoints: .constant(true),
        trajectoryLineWidth: .constant(4),
        hullLineWidth: .constant(3),
        pointMarkerSize: .constant(6),
        soundOn: .constant(true),
        showVerdict: .constant(true),
        useStoryIcons: .constant(true),
        onEditCustomPalette: {},
        onStartPainting: {},
        onStartEditingIterates: {},
        onRequestRestart: {},
        onDismiss: {}
    )
    .environment(\.dynamicTypeSize, .accessibility3)
}
