import SwiftUI

@MainActor
final class IslandUIState: ObservableObject {
    @Published var isExpanded: Bool = false
    @Published var isPinned: Bool = false
    @Published var isEditingName: Bool = false
    @Published var hardwareNotchWidth: CGFloat = 180
    @Published var hardwareNotchHeight: CGFloat = 34
    @Published var hasHardwareNotch: Bool = true

    var collapsedWidth: CGFloat {
        hasHardwareNotch ? max(hardwareNotchWidth + 88, 256) : 236
    }

    var collapsedHeight: CGFloat {
        hasHardwareNotch ? max(hardwareNotchHeight, 34) : 34
    }

    var topClearance: CGFloat {
        hasHardwareNotch ? max(hardwareNotchHeight - 6, 22) : 10
    }

    let expandedWidth: CGFloat = 416
    var expandedHeight: CGFloat {
        topClearance + 162
    }

    var currentWidth: CGFloat { isExpanded ? expandedWidth : collapsedWidth }
    var currentHeight: CGFloat { isExpanded ? expandedHeight : collapsedHeight }
}

struct NotchIslandView: View {
    @ObservedObject var engine: PetEngine
    @ObservedObject var uiState: IslandUIState
    let onHoverChanged: (Bool) -> Void
    let onRequestKeyboardFocus: () -> Void

    @State private var draftName: String = ""
    @State private var showPetSelector: Bool = false
    @State private var didDragPetInHabitat: Bool = false
    @State private var setupName: String = "Mochi"
    @State private var setupSpecies: PetSpecies = .shibaInu
    @State private var setupBirthDate: Date = Date()
    @FocusState private var nameFieldFocused: Bool

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear

            ZStack(alignment: .top) {
                NotchShape(
                    topCornerRadius: uiState.isExpanded ? 16 : 10,
                    bottomCornerRadius: uiState.isExpanded ? 24 : 14
                )
                .fill(Color.black)
                .overlay(
                    NotchShape(
                        topCornerRadius: uiState.isExpanded ? 16 : 10,
                        bottomCornerRadius: uiState.isExpanded ? 24 : 14
                    )
                    .stroke(
                        Color.white.opacity(uiState.isExpanded ? 0.14 : 0.08),
                        lineWidth: 1
                    )
                )
                .shadow(
                    color: Color.black.opacity(uiState.isExpanded ? 0.55 : 0.25),
                    radius: uiState.isExpanded ? 18 : 6,
                    y: uiState.isExpanded ? 8 : 2
                )

                if uiState.isExpanded {
                    if !engine.data.hasCompletedSetup {
                        firstLaunchSetupView
                            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                    } else {
                        expandedContent
                            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                    }
                } else {
                    collapsedContent
                        .transition(.opacity)
                }
            }
            .frame(width: uiState.currentWidth, height: uiState.currentHeight, alignment: .top)
            .contentShape(
                NotchShape(
                    topCornerRadius: uiState.isExpanded ? 16 : 10,
                    bottomCornerRadius: uiState.isExpanded ? 24 : 14
                )
            )
            .onHover { hovering in
                onHoverChanged(hovering)
            }
            .onTapGesture {
                if !uiState.isExpanded {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                        uiState.isExpanded = true
                        uiState.isPinned = true
                    }
                } else if uiState.isEditingName {
                    commitNameEdit()
                }
            }
            .onChange(of: uiState.isExpanded) { _, expanded in
                if !expanded && uiState.isEditingName {
                    commitNameEdit()
                }
                if !expanded {
                    showPetSelector = false
                }
            }
            .onChange(of: nameFieldFocused) { _, focused in
                if !focused && uiState.isEditingName {
                    commitNameEdit()
                }
            }
            .animation(.spring(response: 0.34, dampingFraction: 0.78), value: uiState.isExpanded)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: - Inline Name Editing

    private func beginNameEdit() {
        draftName = engine.data.name
        uiState.isEditingName = true
        uiState.isPinned = true
        onRequestKeyboardFocus()
        DispatchQueue.main.async {
            nameFieldFocused = true
        }
    }

    private func commitNameEdit() {
        guard uiState.isEditingName else { return }
        engine.rename(to: draftName)
        uiState.isEditingName = false
        nameFieldFocused = false
    }

    // MARK: - Collapsed Notch Bar

    private var collapsedContent: some View {
        let sprite = engine.currentSpriteKeyAndRows
        return HStack(spacing: 0) {
            // Left ear wing: mini pixel pet peeking (or sparkle if roaming free on desktop)
            HStack(spacing: 4) {
                if engine.isFreeOnDesktop {
                    PixelSpriteView(key: "icon_sparkle", rows: PixelSprites.sparkleIcon, pixelSize: 1.5)
                } else {
                    PixelSpriteView(
                        key: sprite.0,
                        rows: sprite.1,
                        pixelSize: 1.15,
                        flipped: !engine.facingRight,
                        agingLevel: engine.agingLevel
                    )
                    .offset(y: (engine.isMoving && engine.animFrame % 2 == 1) ? -1 : 0)
                }
            }
            .frame(width: 36, height: uiState.collapsedHeight)
            .padding(.leading, 12)

            Spacer(minLength: 0)

            if !uiState.hasHardwareNotch {
                Text("\(engine.data.name.uppercased()) • \(engine.ageBadgeText)")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }

            // Right ear wing: status / alert pixel icon
            HStack(spacing: 4) {
                collapsedStatusIcon
            }
            .frame(width: 34, height: uiState.collapsedHeight)
            .padding(.trailing, 14)
        }
        .frame(width: uiState.collapsedWidth, height: uiState.collapsedHeight)
    }

    @ViewBuilder
    private var collapsedStatusIcon: some View {
        if engine.isVibingToMusic {
            PixelSpriteView(
                key: engine.activeMusicMood == .chill ? "icon_double_note" : "icon_music_note",
                rows: engine.activeMusicMood == .chill ? PixelSprites.doubleNoteIcon : PixelSprites.musicNoteIcon,
                pixelSize: 1.6
            )
            .offset(y: engine.petHopY * 0.25)
        } else {
            switch engine.mood {
            case .messy:
                PixelSpriteView(key: "icon_poop", rows: PixelSprites.poopIcon, pixelSize: 1.6)
            case .dirty:
                PixelSpriteView(key: "icon_bath", rows: PixelSprites.bathIcon, pixelSize: 1.6)
            case .hungry:
                PixelSpriteView(key: "icon_onigiri", rows: PixelSprites.onigiriIcon, pixelSize: 1.6)
            case .sleepy:
                PixelSpriteView(key: "icon_zzz", rows: PixelSprites.zzzIcon, pixelSize: 1.6)
            case .happy:
                PixelSpriteView(key: "icon_heart", rows: PixelSprites.heartIcon, pixelSize: 1.6)
            case .content:
                PixelSpriteView(key: "icon_sparkle", rows: PixelSprites.sparkleIcon, pixelSize: 1.6)
            }
        }
    }

    // MARK: - First-Launch Setup View (Birth Date or Born Today)

    private var firstLaunchSetupView: some View {
        let topClearance = uiState.topClearance

        return VStack(spacing: 7) {
            HStack {
                Text("ADOPT YOUR PETISLAND PET")
                    .font(.system(size: 11, weight: .heavy, design: .monospaced))
                    .foregroundStyle(.yellow)
                Spacer()
                TextField("Name", text: $setupName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.14)))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.white.opacity(0.25), lineWidth: 1))
                    .frame(width: 112)
                    .onTapGesture {
                        onRequestKeyboardFocus()
                    }
            }

            // 4-Breed Selector Row
            HStack(spacing: 6) {
                ForEach(PetSpecies.allCases) { species in
                    let isSelected = setupSpecies == species
                    let preview = PixelSprites.petSprite(species: species, state: "idle1")
                    Button {
                        setupSpecies = species
                    } label: {
                        VStack(spacing: 3) {
                            PixelSpriteView(key: preview.0, rows: preview.1, pixelSize: 1.65)
                                .frame(width: 38, height: 28)
                            Text(species.shortName)
                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(isSelected ? .yellow : .white.opacity(0.8))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(isSelected ? Color.yellow.opacity(0.18) : Color.white.opacity(0.07))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .stroke(isSelected ? Color.yellow.opacity(0.85) : Color.white.opacity(0.14), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            // Birth Date Picker OR Born Today Quick Start
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Text("Born:")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.75))
                    DatePicker("", selection: $setupBirthDate, in: ...Date(), displayedComponents: .date)
                        .labelsHidden()
                        .datePickerStyle(.compact)
                        .colorScheme(.dark)
                        .scaleEffect(0.86)
                        .frame(width: 96)
                }

                Spacer(minLength: 2)

                Button {
                    engine.completeSetup(name: setupName, species: setupSpecies, birthDate: Date())
                    uiState.isPinned = false
                } label: {
                    Text("Born Today")
                        .font(.system(size: 9.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.yellow))
                }
                .buttonStyle(.plain)
                .help("Start as a brand-new baby born today")

                Button {
                    engine.completeSetup(name: setupName, species: setupSpecies, birthDate: setupBirthDate)
                    uiState.isPinned = false
                } label: {
                    Text("Use Date")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.16)))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.3), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("Adopt using the selected birth date")
            }
        }
        .padding(.top, topClearance)
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
        .frame(width: uiState.expandedWidth, height: uiState.expandedHeight, alignment: .top)
        .onAppear {
            setupName = engine.data.name
            setupSpecies = engine.data.species
            setupBirthDate = engine.data.birthDate
            onRequestKeyboardFocus()
        }
    }

    // MARK: - Expanded Dynamic Island

    private var expandedContent: some View {
        let topClearance = uiState.topClearance

        return VStack(spacing: 6) {
            // Header Row: Click-to-rename Name + Species/Stage + LV & EXP Bar + Pet Selector + Pin
            HStack(spacing: 6) {
                if uiState.isEditingName {
                    TextField("Pet name", text: $draftName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.white.opacity(0.16))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(Color.yellow.opacity(0.8), lineWidth: 1)
                        )
                        .frame(maxWidth: 108)
                        .focused($nameFieldFocused)
                        .onSubmit {
                            commitNameEdit()
                        }
                } else {
                    Button {
                        beginNameEdit()
                    } label: {
                        HStack(spacing: 3) {
                            Text(engine.data.name)
                                .font(.system(size: 12, weight: .heavy, design: .monospaced))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Image(systemName: "pencil")
                                .font(.system(size: 8))
                                .foregroundStyle(.white.opacity(0.45))
                        }
                    }
                    .buttonStyle(.plain)
                    .help("Click to rename (dismiss to confirm)")
                }

                Text("• \(engine.lifeStage.label)")
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(
                        engine.lifeStage == .senior
                            ? Color(red: 0.85, green: 0.88, blue: 0.96)
                            : Color(red: 0.72, green: 0.86, blue: 1.0)
                    )
                    .lineLimit(1)

                Spacer(minLength: 4)

                // Real-Life Age Badge (grows day by day from Birth Date!)
                HStack(spacing: 4) {
                    Text(engine.ageBadgeText)
                        .font(.system(size: 9.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(.yellow)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.yellow.opacity(0.14))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(Color.yellow.opacity(0.4), lineWidth: 1)
                        )
                }
                .help("Born \(engine.birthDateFormatted) • \(engine.ageInDays) days old (\(engine.lifeStage.label))")

                // Pet Selector toggle button
                Button {
                    if uiState.isEditingName { commitNameEdit() }
                    withAnimation(.easeInOut(duration: 0.16)) {
                        showPetSelector.toggle()
                    }
                } label: {
                    Image(systemName: showPetSelector ? "xmark" : "pawprint.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(showPetSelector ? .yellow : .white.opacity(0.75))
                        .frame(width: 19, height: 19)
                        .background(Circle().fill(Color.white.opacity(showPetSelector ? 0.22 : 0.10)))
                }
                .buttonStyle(.plain)
                .help("Switch Pet Breed")

                // Pin / Collapse button
                Button {
                    if uiState.isEditingName { commitNameEdit() }
                    uiState.isPinned.toggle()
                    if !uiState.isPinned {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                            uiState.isExpanded = false
                        }
                    }
                } label: {
                    Image(systemName: uiState.isPinned ? "pin.fill" : "chevron.up")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(uiState.isPinned ? .yellow : .white.opacity(0.6))
                        .frame(width: 19, height: 19)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(.plain)
                .help(uiState.isPinned ? "Unpin & Collapse" : "Collapse")
            }

            // Middle Stage: Either Pet Selector Grid or Pixel Habitat Terrarium
            if showPetSelector {
                petSelectorView
            } else {
                habitatView
            }

            // 4 Stat Bars Row — aligned 1:1 with the 4 Action Buttons directly below!
            // Hunger (Feed), Happiness (Pet), Cleanliness (Bath), Energy/Rest (Nap)
            HStack(spacing: 10) {
                PixelStatBar(
                    iconKey: "icon_onigiri",
                    iconRows: PixelSprites.onigiriIcon,
                    value: engine.data.hunger,
                    fillColor: Color(red: 1.0, green: 0.68, blue: 0.36),
                    lowThreshold: PetEngine.feedHungerThreshold
                )
                .help("Hunger • Feed unlocks at 1 box (≤ 20%)")

                PixelStatBar(
                    iconKey: "icon_heart",
                    iconRows: PixelSprites.heartIcon,
                    value: engine.data.happiness,
                    fillColor: Color(red: 1.0, green: 0.44, blue: 0.62)
                )
                .help("Happiness")

                PixelStatBar(
                    iconKey: "icon_bath",
                    iconRows: PixelSprites.bathIcon,
                    value: engine.data.cleanliness,
                    fillColor: Color(red: 0.45, green: 0.92, blue: 0.88),
                    lowThreshold: PetEngine.bathCleanlinessThreshold
                )
                .help("Cleanliness • Bath unlocks at 2 boxes (≤ 40%)")

                PixelStatBar(
                    iconKey: "icon_moon",
                    iconRows: PixelSprites.moonIcon,
                    value: engine.data.energy,
                    fillColor: Color(red: 0.52, green: 0.84, blue: 1.0)
                )
                .help("Rest / Energy • Tap Nap to rest")
            }

            // Action Buttons Row (Feed, Pet, Bath, Nap)
            HStack(spacing: 8) {
                PixelActionButton(
                    title: engine.feedButtonTitle,
                    iconKey: "icon_onigiri",
                    iconRows: PixelSprites.onigiriIcon,
                    accent: .orange,
                    dimmed: !engine.canFeedNow
                ) {
                    if uiState.isEditingName { commitNameEdit() }
                    engine.feed()
                }
                .help("Feed • unlocks at 1 box (≤ 20%) and refills to 100%")

                PixelActionButton(
                    title: "Pet",
                    iconKey: "icon_heart",
                    iconRows: PixelSprites.heartIcon,
                    accent: .pink
                ) {
                    if uiState.isEditingName { commitNameEdit() }
                    engine.pet()
                }

                PixelActionButton(
                    title: engine.bathButtonTitle,
                    iconKey: "icon_bath",
                    iconRows: PixelSprites.bathIcon,
                    accent: .cyan,
                    dimmed: !engine.canBatheNow
                ) {
                    if uiState.isEditingName { commitNameEdit() }
                    engine.bathe()
                }
                .help("Bath • unlocks at 2 boxes (≤ 40%) and refills to 100%")

                PixelActionButton(
                    title: engine.data.isSleeping ? "Wake" : "Nap",
                    iconKey: "icon_moon",
                    iconRows: PixelSprites.moonIcon,
                    accent: .indigo
                ) {
                    if uiState.isEditingName { commitNameEdit() }
                    engine.toggleSleep()
                }
            }
        }
        .padding(.top, topClearance)
        .padding(.horizontal, 22)
        .padding(.bottom, 8)
        .frame(width: uiState.expandedWidth, height: uiState.expandedHeight, alignment: .top)
    }

    // MARK: - Inline 4-Breed Pet Selector

    private var petSelectorView: some View {
        HStack(spacing: 6) {
            ForEach(PetSpecies.allCases) { species in
                let isSelected = engine.data.species == species
                let preview = PixelSprites.petSprite(species: species, state: "idle1")

                Button {
                    engine.selectSpecies(species)
                    withAnimation(.easeInOut(duration: 0.16)) {
                        showPetSelector = false
                    }
                } label: {
                    VStack(spacing: 4) {
                        PixelSpriteView(
                            key: preview.0,
                            rows: preview.1,
                            pixelSize: 1.9,
                            agingLevel: engine.agingLevel
                        )
                        .frame(width: 44, height: 34)

                        Text(species.shortName)
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(isSelected ? .yellow : .white.opacity(0.85))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isSelected ? Color.yellow.opacity(0.16) : Color.white.opacity(0.07))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(isSelected ? Color.yellow.opacity(0.85) : Color.white.opacity(0.14), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .frame(height: 84)
    }

    // MARK: - Pixel Habitat Terrarium (Real-Time Sky & Celestial Arc)

    private struct SkyAppearance {
        let topColor: Color
        let bottomColor: Color
        let grassTop: Color
        let grassBottom: Color
        let starOpacity: Double
        let cloudOpacity: Double
        let isSunVisible: Bool
        let celestialX: CGFloat   // 0.08 ... 0.92
        let celestialY: CGFloat   // 0.18 (zenith) ... 0.68 (horizon)
    }

    private func skyAppearance(for hour: Double) -> SkyAppearance {
        // Sun is up from 06:00 to 18:00; Moon is up from 18:00 to 06:00
        let isSun = (hour >= 6.0 && hour < 18.0)
        let arcProgress: Double
        if isSun {
            arcProgress = (hour - 6.0) / 12.0
        } else {
            let nightHours = hour >= 18.0 ? (hour - 18.0) : (hour + 6.0)
            arcProgress = nightHours / 12.0
        }
        let cx = CGFloat(0.08 + arcProgress * 0.84)
        let cy = CGFloat(0.68 - sin(arcProgress * .pi) * 0.49)

        switch hour {
        case 5.0..<7.5:
            // Sunrise (peach / coral horizon, soft lavender-blue sky)
            return SkyAppearance(
                topColor: Color(red: 0.28, green: 0.34, blue: 0.62),
                bottomColor: Color(red: 0.96, green: 0.60, blue: 0.46),
                grassTop: Color(red: 0.36, green: 0.66, blue: 0.38),
                grassBottom: Color(red: 0.26, green: 0.44, blue: 0.26),
                starOpacity: 0.22,
                cloudOpacity: 0.55,
                isSunVisible: isSun,
                celestialX: cx,
                celestialY: cy
            )
        case 7.5..<16.5:
            // Daytime (crisp retro sky blue + fluffy pixel clouds)
            return SkyAppearance(
                topColor: Color(red: 0.22, green: 0.56, blue: 0.88),
                bottomColor: Color(red: 0.56, green: 0.82, blue: 0.96),
                grassTop: Color(red: 0.36, green: 0.76, blue: 0.38),
                grassBottom: Color(red: 0.26, green: 0.52, blue: 0.26),
                starOpacity: 0.0,
                cloudOpacity: 0.85,
                isSunVisible: true,
                celestialX: cx,
                celestialY: cy
            )
        case 16.5..<19.0:
            // Sunset / Golden Hour (violet twilight -> warm amber/rose horizon)
            return SkyAppearance(
                topColor: Color(red: 0.24, green: 0.18, blue: 0.46),
                bottomColor: Color(red: 0.94, green: 0.46, blue: 0.36),
                grassTop: Color(red: 0.32, green: 0.54, blue: 0.32),
                grassBottom: Color(red: 0.22, green: 0.36, blue: 0.22),
                starOpacity: 0.28,
                cloudOpacity: 0.50,
                isSunVisible: isSun,
                celestialX: cx,
                celestialY: cy
            )
        default:
            // Nighttime (deep starry midnight indigo)
            return SkyAppearance(
                topColor: Color(red: 0.05, green: 0.07, blue: 0.17),
                bottomColor: Color(red: 0.11, green: 0.14, blue: 0.28),
                grassTop: Color(red: 0.18, green: 0.36, blue: 0.26),
                grassBottom: Color(red: 0.13, green: 0.22, blue: 0.18),
                starOpacity: 1.0,
                cloudOpacity: 0.0,
                isSunVisible: false,
                celestialX: cx,
                celestialY: cy
            )
        }
    }

    private var habitatView: some View {
        let sky = skyAppearance(for: engine.localHourFloat)
        let sprite = engine.currentSpriteKeyAndRows
        let pixelSize = engine.habitatPixelSize
        let spriteHeight = 16.0 * pixelSize

        return GeometryReader { geo in
            ZStack {
                // Real-time local timezone sky backdrop
                LinearGradient(
                    colors: [sky.topColor, sky.bottomColor],
                    startPoint: .top,
                    endPoint: .bottom
                )

                // Twinkling pixel stars (visible at night / fading at dawn & dusk)
                if sky.starOpacity > 0.01 {
                    Group {
                        pixelStarDot(x: 0.12, y: 0.22, size: 2, geo: geo, twinkleOffset: 0)
                        pixelStarDot(x: 0.28, y: 0.15, size: 3, geo: geo, twinkleOffset: 1)
                        pixelStarDot(x: 0.52, y: 0.20, size: 2, geo: geo, twinkleOffset: 0)
                        pixelStarDot(x: 0.74, y: 0.16, size: 3, geo: geo, twinkleOffset: 1)
                        pixelStarDot(x: 0.88, y: 0.26, size: 2, geo: geo, twinkleOffset: 0)
                    }
                    .opacity(sky.starOpacity)
                }

                // Real-time arcing Pixel Sun or Pixel Crescent Moon
                PixelSpriteView(
                    key: sky.isSunVisible ? "celestial_sun" : "celestial_moon",
                    rows: sky.isSunVisible ? PixelSprites.sunIcon : PixelSprites.crescentMoonIcon,
                    pixelSize: 1.8
                )
                .position(
                    x: geo.size.width * sky.celestialX,
                    y: geo.size.height * sky.celestialY
                )
                .allowsHitTesting(false)

                // Soft pixel clouds during daytime / sunrise / sunset
                if sky.cloudOpacity > 0.01 {
                    Group {
                        PixelSpriteView(key: "sky_cloud", rows: PixelSprites.cloudIcon, pixelSize: 1.6)
                            .position(x: geo.size.width * 0.24, y: geo.size.height * 0.26)
                        PixelSpriteView(key: "sky_cloud", rows: PixelSprites.cloudIcon, pixelSize: 1.3)
                            .position(x: geo.size.width * 0.76, y: geo.size.height * 0.34)
                    }
                    .opacity(sky.cloudOpacity)
                    .allowsHitTesting(false)
                }

                // Subtle cozy dim overlay if pet is napping during daytime
                if engine.data.isSleeping && sky.isSunVisible {
                    Color.black.opacity(0.22)
                        .allowsHitTesting(false)
                }

                // Pixel grass & soil floor
                VStack(spacing: 0) {
                    Spacer()
                    Rectangle()
                        .fill(sky.grassTop)
                        .frame(height: 5)
                    Rectangle()
                        .fill(sky.grassBottom)
                        .frame(height: 9)
                }

                // Individual habitat poops sitting on the ground (click one by one to clean!)
                ForEach(engine.habitatPoops) { poop in
                    PixelSpriteView(key: "icon_poop", rows: PixelSprites.poopIcon, pixelSize: 2.0)
                        .position(
                            x: geo.size.width * poop.x,
                            y: geo.size.height - 18
                        )
                        .onTapGesture {
                            engine.cleanPoop(id: poop.id)
                        }
                        .help("Click to clean!")
                }

                // Falling stars during inline minigame
                ForEach(engine.miniGameStars) { star in
                    PixelSpriteView(
                        key: star.isGolden ? "icon_star" : "icon_sparkle",
                        rows: star.isGolden ? PixelSprites.starIcon : PixelSprites.sparkleIcon,
                        pixelSize: star.isGolden ? 2.2 : 1.8
                    )
                    .position(x: geo.size.width * star.x, y: geo.size.height * star.y)
                    .onTapGesture {
                        engine.catchStarDirectly(star.id)
                    }
                }

                // The Pixel Pet! (Or empty habitat message if roaming free on desktop)
                if engine.isFreeOnDesktop {
                    Text("\(engine.data.name) is roaming on your screen!\nDrag back here to return")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.65))
                        .multilineTextAlignment(.center)
                        .padding(.bottom, 10)
                } else {
                    ZStack(alignment: .top) {
                        PixelSpriteView(
                            key: sprite.0,
                            rows: sprite.1,
                            pixelSize: pixelSize,
                            flipped: !engine.facingRight,
                            agingLevel: engine.agingLevel
                        )

                        // Authentic pixel-art heart speech bubble above pet!
                        if engine.actionAnim == .loved {
                            PixelSpriteView(
                                key: "icon_love_bubble",
                                rows: PixelSprites.loveBubbleIcon,
                                pixelSize: 2.0
                            )
                            .offset(y: -24)
                            .allowsHitTesting(false)
                            .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .position(
                        x: geo.size.width * engine.petX,
                        y: geo.size.height - 11 - (spriteHeight / 2.0) + engine.petHopY + engine.petDragY
                    )
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named("habitat"))
                            .onChanged { value in
                                if uiState.isEditingName {
                                    commitNameEdit()
                                    return
                                }
                                guard !engine.isPlayingMiniGame else { return }
                                if hypot(value.translation.width, value.translation.height) > 3 {
                                    didDragPetInHabitat = true
                                }
                                let normX = value.location.x / max(1, geo.size.width)
                                let groundCenterY = geo.size.height - 11 - (spriteHeight / 2.0)
                                let airOffsetY = value.location.y - groundCenterY
                                let mouse = NSEvent.mouseLocation
                                let screenH = engine.desktopBounds.height
                                let topLeftPt = CGPoint(x: mouse.x, y: max(80, screenH - mouse.y))
                                engine.updateHabitatDrag(
                                    normalizedX: normX,
                                    airOffsetY: airOffsetY,
                                    screenPoint: topLeftPt
                                )
                            }
                            .onEnded { _ in
                                if !didDragPetInHabitat && !engine.isPlayingMiniGame {
                                    engine.pet()
                                }
                                engine.endHabitatDrag()
                                didDragPetInHabitat = false
                            }
                    )
                }

                // Floating pixel particles
                ForEach(engine.particles) { p in
                    particleView(p)
                        .position(x: geo.size.width * p.x, y: geo.size.height * p.y)
                        .opacity(p.opacity)
                        .allowsHitTesting(false)
                }

                // Minigame HUD overlay
                if engine.isPlayingMiniGame {
                    VStack {
                        HStack {
                            Text("★ \(engine.miniGameScore)")
                                .font(.system(size: 10, weight: .heavy, design: .monospaced))
                                .foregroundStyle(.yellow)
                            Spacer()
                            Text(String(format: "%.1fs", engine.miniGameTimeLeft))
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 8)
                        .padding(.top, 4)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                }

                // Status toast banner
                if let banner = engine.statusBanner, !engine.isPlayingMiniGame {
                    VStack {
                        Text(banner)
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                Capsule().fill(Color.black.opacity(0.72))
                            )
                            .padding(.top, 4)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .coordinateSpace(name: "habitat")
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.white.opacity(0.16), lineWidth: 1)
            )
            .onContinuousHover { phase in
                if case .active(let location) = phase {
                    if engine.isPlayingMiniGame {
                        engine.movePetInMiniGame(normalizedX: location.x / max(1, geo.size.width))
                    } else if !engine.isFreeOnDesktop && !engine.isDraggingInHabitat {
                        let petCenterX = geo.size.width * engine.petX
                        let petCenterY = geo.size.height - 11 - (spriteHeight / 2.0) + engine.petHopY
                        let petWidth = 22.0 * pixelSize
                        if abs(location.x - petCenterX) <= (petWidth * 0.55) &&
                           abs(location.y - petCenterY) <= (spriteHeight * 0.65) {
                            engine.hoverPet()
                        }
                    }
                }
            }
        }
        .frame(height: 84)
    }

    private func pixelStarDot(x: CGFloat, y: CGFloat, size: CGFloat, geo: GeometryProxy, twinkleOffset: Int) -> some View {
        let bright = (engine.animFrame + twinkleOffset) % 2 == 0
        return Rectangle()
            .fill(Color.white.opacity(bright ? 0.65 : 0.22))
            .frame(width: size, height: size)
            .position(x: geo.size.width * x, y: geo.size.height * y)
    }

    @ViewBuilder
    private func particleView(_ p: FloatingParticle) -> some View {
        switch p.kind {
        case .heart:
            PixelSpriteView(key: "icon_heart", rows: PixelSprites.heartIcon, pixelSize: 1.5)
        case .sparkle:
            PixelSpriteView(key: "icon_sparkle", rows: PixelSprites.sparkleIcon, pixelSize: 1.5)
        case .food:
            PixelSpriteView(key: "icon_onigiri", rows: PixelSprites.onigiriIcon, pixelSize: 1.6)
        case .bubble:
            PixelSpriteView(key: "icon_bubble", rows: PixelSprites.bubbleIcon, pixelSize: 1.6)
        case .zzz:
            PixelSpriteView(key: "icon_zzz", rows: PixelSprites.zzzIcon, pixelSize: 1.6)
        case .star:
            PixelSpriteView(key: "icon_star", rows: PixelSprites.starIcon, pixelSize: 1.6)
        case .musicNote:
            PixelSpriteView(key: "icon_music_note", rows: PixelSprites.musicNoteIcon, pixelSize: 1.6)
        case .doubleNote:
            PixelSpriteView(key: "icon_double_note", rows: PixelSprites.doubleNoteIcon, pixelSize: 1.6)
        }
    }
}
