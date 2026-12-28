import SwiftUI

/// Abide — Stillness & Focus Timer.
/// A calm, on-device quiet session where the screen dims to a single chosen verse
/// or armour piece, paired with optional procedural soundscapes and breathing haptics.
struct AbideView: View {
    @Environment(RegaliaLockAppsFocusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Phase {
        case setup
        case active
        case completed(minutesSaved: Int)
    }

    struct AnchorOption: Equatable {
        let title: String
        let verse: Verse
    }

    @State private var phase: Phase = .setup
    @State private var durationMinutes: Int = 10
    @State private var soundscape: StillnessSoundscape = .softRain
    @State private var hapticBreathing: Bool = true
    @State private var anchor: AnchorOption = AnchorOption(
        title: "Stillness",
        verse: ScriptureLibrary.stillness[0]
    )

    // Active session state
    @State private var remainingSeconds: Int = 600
    @State private var elapsedSeconds: Int = 0
    @State private var isPaused: Bool = false
    @State private var isDimmed: Bool = false
    @State private var breathingPhaseIndex: Int = 0 // 0 = inhale, 1 = hold, 2 = exhale
    @State private var breathingSecond: Int = 0
    @State private var showVersePicker = false
    @State private var showEndConfirm = false

    @State private var audio = StillnessAudioEngine()
    @State private var tickerTask: Task<Void, Never>?
    @State private var dimTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            RegaliaLockAppsFocusBackground(
                tint: RegaliaLockAppsFocusTheme.gold,
                bloomStrength: phaseIsActive ? 0.16 : 0.24,
                paused: phaseIsActive && isPaused
            )

            if phaseIsActive && isDimmed {
                Color.black.opacity(0.32)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            switch phase {
            case .setup:
                setupBody
                    .transition(.opacity)
            case .active:
                activeBody
                    .transition(.opacity)
            case .completed(let minutesSaved):
                completedBody(minutesSaved: minutesSaved)
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
        .animation(.easeInOut(duration: 0.45), value: isDimmed)
        .onAppear {
            loadInitialSettings()
        }
        .onDisappear {
            cleanupSession()
        }
        .sheet(isPresented: $showVersePicker) {
            ScripturePickerSheet(selectedVerseID: anchor.verse.id) { item in
                anchor = AnchorOption(title: item.tag, verse: item.verse)
            }
        }
        .confirmationDialog(
            "End stillness early?",
            isPresented: $showEndConfirm,
            titleVisibility: .visible
        ) {
            if elapsedSeconds >= 60 {
                let mins = max(1, elapsedSeconds / 60)
                Button("Save \(mins) min & finish") {
                    finishSession(minutes: mins)
                }
            }
            Button("Leave without saving", role: .destructive) {
                cleanupSession()
                dismiss()
            }
            Button("Keep abiding", role: .cancel) {}
        } message: {
            Text(elapsedSeconds >= 60
                 ? "You can keep the minutes you've already sat in stillness."
                 : "You've only just begun.")
        }
    }

    private var phaseIsActive: Bool {
        if case .active = phase { return true }
        return false
    }

    // MARK: - Setup

    private var setupBody: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Abide")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                    Text("Stillness & focus timer")
                        .font(.subheadline)
                        .foregroundStyle(RegaliaLockAppsFocusTheme.steelBright)
                }
                Spacer()
                closeCircleButton {
                    dismiss()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    durationSection
                    anchorSection
                    soundscapeSection
                    hapticsToggleCard
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)

            RegaliaLockAppsFocusPrimaryButton(title: "Begin stillness", systemImage: "sparkles", showsChevron: false) {
                beginSession()
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 18)
        }
    }

    private var durationSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("Duration")

            HStack(spacing: 10) {
                ForEach(StillnessDuration.allCases) { option in
                    let selected = durationMinutes == option.rawValue
                    Button {
                        Haptics.tap()
                        durationMinutes = option.rawValue
                        store.updateStillnessPreferences { $0.durationMinutes = option.rawValue }
                    } label: {
                        Text(option.shortLabel)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(selected ? RegaliaLockAppsFocusTheme.canvasBottom : RegaliaLockAppsFocusTheme.bone)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background {
                                Capsule()
                                    .fill(selected ? AnyShapeStyle(RegaliaLockAppsFocusTheme.goldSheen) : AnyShapeStyle(RegaliaLockAppsFocusTheme.surface.opacity(0.65)))
                                    .overlay(
                                        Capsule().stroke(
                                            selected ? Color.white.opacity(0.25) : RegaliaLockAppsFocusTheme.hairline,
                                            lineWidth: 1
                                        )
                                    )
                            }
                    }
                    .buttonStyle(.regaliaPressable)
                }
            }
        }
    }

    private var anchorSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                sectionLabel("Anchor")
                Spacer()
                Button {
                    Haptics.tap()
                    showVersePicker = true
                } label: {
                    Text("All verses")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(RegaliaLockAppsFocusTheme.gold)
                }
                .buttonStyle(.plain)
            }

            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    if let todayVerse = store.today.dailyVerse {
                        anchorChip(title: "Today's verse", symbol: "sun.max.fill", verse: todayVerse, tag: "Today's Verse")
                    }
                    anchorChip(title: "Psalm 46:10", symbol: "sparkles", verse: ScriptureLibrary.stillness[0], tag: "Stillness")
                    ForEach(ArmourPiece.allCases) { piece in
                        anchorChip(title: piece.shortTitle, symbol: piece.symbol, verse: piece.verse, tag: piece.title)
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)

            VStack(alignment: .leading, spacing: 8) {
                Text(anchor.title.uppercased())
                    .font(.caption2.weight(.semibold))
                    .kerning(1.2)
                    .foregroundStyle(RegaliaLockAppsFocusTheme.gold.opacity(0.85))
                Text(anchor.verse.text)
                    .font(.system(size: 18, design: .serif))
                    .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                Text(anchor.verse.creditedReference)
                    .font(.caption.italic())
                    .foregroundStyle(RegaliaLockAppsFocusTheme.steelBright)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .regaliaCard(cornerRadius: 20, highlighted: true)
        }
    }

    private func anchorChip(title: String, symbol: String, verse: Verse, tag: String) -> some View {
        RegaliaLockAppsFocusChip(
            title: title,
            systemImage: symbol,
            isSelected: anchor.verse.id == verse.id
        ) {
            withAnimation(.easeInOut(duration: 0.2)) {
                anchor = AnchorOption(title: tag, verse: verse)
            }
        }
    }

    private var soundscapeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("Soundscape")
            soundscapeBar
        }
    }

    private var hapticsToggleCard: some View {
        Toggle(isOn: Binding(
            get: { hapticBreathing },
            set: { newValue in
                hapticBreathing = newValue
                store.updateStillnessPreferences { $0.hapticBreathing = newValue }
            }
        )) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Breathing haptics")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                Text("Soft tactile cues to inhale, hold, and exhale — with a gentle start and end chime.")
                    .font(.caption)
                    .foregroundStyle(RegaliaLockAppsFocusTheme.steelBright)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(RegaliaLockAppsFocusTheme.gold)
        .padding(16)
        .regaliaCard(cornerRadius: 20)
    }

    // MARK: - Active dimmed session

    private var activeBody: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("ABIDE · \(anchor.title.uppercased())")
                    .font(.caption.weight(.semibold))
                    .kerning(1.5)
                    .foregroundStyle(RegaliaLockAppsFocusTheme.bone.opacity(0.85))
                    .lineLimit(1)

                Spacer()

                Button {
                    Haptics.tap()
                    hapticBreathing.toggle()
                    store.updateStillnessPreferences { $0.hapticBreathing = hapticBreathing }
                    wakeBriefly()
                } label: {
                    Image(systemName: hapticBreathing ? "hand.tap.fill" : "hand.tap")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(hapticBreathing ? RegaliaLockAppsFocusTheme.gold : RegaliaLockAppsFocusTheme.steel)
                        .frame(width: 36, height: 36)
                        .background(
                            Circle()
                                .fill(RegaliaLockAppsFocusTheme.surface.opacity(0.75))
                                .overlay(Circle().stroke(RegaliaLockAppsFocusTheme.hairline, lineWidth: 1))
                        )
                }
                .buttonStyle(.regaliaPressable)
                .accessibilityLabel(hapticBreathing ? "Mute breathing haptics" : "Enable breathing haptics")

                closeCircleButton {
                    if elapsedSeconds < 30 {
                        cleanupSession()
                        dismiss()
                    } else {
                        showEndConfirm = true
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)

            Spacer(minLength: 16)

            // Breathing halo + circular countdown ring
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                RegaliaLockAppsFocusTheme.gold.opacity(breathingGlowOpacity),
                                RegaliaLockAppsFocusTheme.gold.opacity(0.05),
                                .clear
                            ],
                            center: .center,
                            startRadius: 72,
                            endRadius: 158
                        )
                    )
                    .frame(width: 300, height: 300)
                    .scaleEffect(reduceMotion ? 1.0 : breathingHaloScale)
                    .animation(.easeInOut(duration: 3.6), value: breathingPhaseIndex)

                Circle()
                    .stroke(RegaliaLockAppsFocusTheme.steel.opacity(0.24), lineWidth: 5)
                    .frame(width: 232, height: 232)

                Circle()
                    .trim(from: 0, to: progressFraction)
                    .stroke(
                        RegaliaLockAppsFocusTheme.goldSheen,
                        style: StrokeStyle(lineWidth: 5, lineCap: .round)
                    )
                    .frame(width: 232, height: 232)
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.9), value: remainingSeconds)

                VStack(spacing: 8) {
                    Text(formattedRemaining)
                        .font(.system(size: 56, weight: .ultraLight, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                        .contentTransition(.numericText())

                    Text(breathingCueText)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(RegaliaLockAppsFocusTheme.steelBright)
                        .contentTransition(.opacity)
                        .animation(.easeInOut(duration: 0.5), value: breathingPhaseIndex)
                }
            }

            // Chosen verse
            VStack(spacing: 10) {
                Text(anchor.verse.text)
                    .font(.system(size: 24, design: .serif))
                    .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                    .multilineTextAlignment(.center)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)

                Text(anchor.verse.creditedReference)
                    .font(.subheadline)
                    .foregroundStyle(RegaliaLockAppsFocusTheme.steelBright)
            }
            .padding(.horizontal, 28)
            .padding(.top, 12)

            Spacer(minLength: 18)

            // Soundscape pill bar
            soundscapeBar
                .padding(.horizontal, 20)

            // Pause / Resume + End session
            VStack(spacing: 14) {
                Button {
                    Haptics.tap()
                    togglePause()
                    wakeBriefly()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: isPaused ? "play.fill" : "pause.fill")
                            .font(.system(size: 16, weight: .bold))
                        Text(isPaused ? "Resume" : "Pause")
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(RegaliaLockAppsFocusTheme.canvasBottom)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background {
                        Capsule()
                            .fill(RegaliaLockAppsFocusTheme.goldSheen)
                            .shadow(color: RegaliaLockAppsFocusTheme.gold.opacity(0.35), radius: 14, y: 5)
                    }
                }
                .buttonStyle(.regaliaPressable)

                Button {
                    Haptics.tap()
                    if elapsedSeconds < 30 {
                        cleanupSession()
                        dismiss()
                    } else {
                        showEndConfirm = true
                    }
                } label: {
                    Text("End session")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(RegaliaLockAppsFocusTheme.steelBright)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 18)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            wakeBriefly()
        }
    }

    // MARK: - Completed

    private func completedBody(minutesSaved: Int) -> some View {
        VStack(spacing: 22) {
            Spacer()

            ZStack {
                Circle()
                    .fill(RegaliaLockAppsFocusTheme.gold.opacity(0.14))
                    .frame(width: 112, height: 112)
                Circle()
                    .stroke(RegaliaLockAppsFocusTheme.gold.opacity(0.45), lineWidth: 1.5)
                    .frame(width: 112, height: 112)
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(RegaliaLockAppsFocusTheme.gold)
            }

            VStack(spacing: 8) {
                Text("Stillness kept")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                Text("\(minutesSaved) minute\(minutesSaved == 1 ? "" : "s") held in quiet")
                    .font(.subheadline)
                    .foregroundStyle(RegaliaLockAppsFocusTheme.gold.opacity(0.9))
            }

            VStack(spacing: 8) {
                Text(anchor.verse.text)
                    .font(.system(size: 20, design: .serif))
                    .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                Text(anchor.verse.creditedReference)
                    .font(.caption.italic())
                    .foregroundStyle(RegaliaLockAppsFocusTheme.steelBright)
            }
            .padding(20)
            .regaliaCard(cornerRadius: 22, highlighted: true)
            .padding(.horizontal, 24)

            Spacer()

            RegaliaLockAppsFocusPrimaryButton(title: "Return to Today", systemImage: "sun.max.fill", showsChevron: false) {
                dismiss()
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 18)
        }
    }

    // MARK: - Shared subviews

    private var soundscapeBar: some View {
        HStack(spacing: 4) {
            ForEach(StillnessSoundscape.allCases) { option in
                let selected = soundscape == option
                Button {
                    Haptics.tap()
                    soundscape = option
                    store.updateStillnessPreferences { $0.soundscape = option }
                    if phaseIsActive {
                        audio.setSoundscape(option)
                        wakeBriefly()
                    }
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: option.symbol)
                            .font(.system(size: 16, weight: .semibold))
                        Text(option.title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(selected ? RegaliaLockAppsFocusTheme.gold : RegaliaLockAppsFocusTheme.bone.opacity(0.85))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(RegaliaLockAppsFocusTheme.gold.opacity(0.18))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .stroke(RegaliaLockAppsFocusTheme.gold.opacity(0.45), lineWidth: 1)
                                )
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(5)
        .regaliaCard(cornerRadius: 21)
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption2.weight(.semibold))
            .kerning(1.3)
            .foregroundStyle(RegaliaLockAppsFocusTheme.gold.opacity(0.85))
    }

    private func closeCircleButton(action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                .frame(width: 36, height: 36)
                .background(
                    Circle()
                        .fill(RegaliaLockAppsFocusTheme.surface.opacity(0.75))
                        .overlay(Circle().stroke(RegaliaLockAppsFocusTheme.hairline, lineWidth: 1))
                )
        }
        .buttonStyle(.regaliaPressable)
        .accessibilityLabel("Close")
    }

    // MARK: - Computed helpers

    private var totalSeconds: Int {
        max(60, durationMinutes * 60)
    }

    private var progressFraction: Double {
        guard totalSeconds > 0 else { return 0 }
        return max(0, min(1, Double(remainingSeconds) / Double(totalSeconds)))
    }

    private var formattedRemaining: String {
        let mins = remainingSeconds / 60
        let secs = remainingSeconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    private var breathingCueText: String {
        if isPaused { return "Paused" }
        guard hapticBreathing else { return "Be still" }
        switch breathingPhaseIndex {
        case 0: return "Breathe in slowly"
        case 1: return "Hold softly"
        default: return "Breathe out slowly"
        }
    }

    private var breathingHaloScale: CGFloat {
        guard !isPaused else { return 0.94 }
        switch breathingPhaseIndex {
        case 0: return 1.08
        case 1: return 1.08
        default: return 0.92
        }
    }

    private var breathingGlowOpacity: Double {
        if isPaused { return 0.10 }
        return breathingPhaseIndex == 2 ? 0.14 : 0.28
    }

    // MARK: - Lifecycle & timer

    private func loadInitialSettings() {
        let prefs = store.stillnessPreferences
        durationMinutes = prefs.durationMinutes
        soundscape = prefs.soundscape
        hapticBreathing = prefs.hapticBreathing

        if let todayVerse = store.today.dailyVerse {
            anchor = AnchorOption(title: "Today's Verse", verse: todayVerse)
        } else {
            anchor = AnchorOption(title: "Stillness", verse: ScriptureLibrary.stillness[0])
        }
    }

    private func beginSession() {
        remainingSeconds = totalSeconds
        elapsedSeconds = 0
        isPaused = false
        breathingPhaseIndex = 0
        breathingSecond = 0
        UIApplication.shared.isIdleTimerDisabled = true

        audio.start(soundscape: soundscape)
        audio.playChime()

        withAnimation(.easeInOut(duration: 0.4)) {
            phase = .active
        }

        scheduleDim()
        startTicker()
    }

    private func togglePause() {
        isPaused.toggle()
        if isPaused {
            audio.pause()
            UIApplication.shared.isIdleTimerDisabled = false
            isDimmed = false
            dimTask?.cancel()
        } else {
            audio.resume()
            UIApplication.shared.isIdleTimerDisabled = true
            scheduleDim()
        }
    }

    private func startTicker() {
        tickerTask?.cancel()
        tickerTask = Task { @MainActor in
            let softHaptic = UIImpactFeedbackGenerator(style: .soft)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                guard !isPaused else { continue }

                if remainingSeconds > 0 {
                    remainingSeconds -= 1
                    elapsedSeconds += 1
                    advanceBreathing(haptic: softHaptic)
                }

                if remainingSeconds <= 0 {
                    finishSession(minutes: durationMinutes)
                    break
                }
            }
        }
    }

    /// 4s inhale, 2s soft hold, 6s exhale = 12s peaceful cadence.
    private func advanceBreathing(haptic: UIImpactFeedbackGenerator) {
        breathingSecond = (breathingSecond + 1) % 12
        let nextPhase: Int
        if breathingSecond < 4 {
            nextPhase = 0
        } else if breathingSecond < 6 {
            nextPhase = 1
        } else {
            nextPhase = 2
        }

        if nextPhase != breathingPhaseIndex {
            breathingPhaseIndex = nextPhase
            if hapticBreathing && (nextPhase == 0 || nextPhase == 2) {
                haptic.impactOccurred(intensity: nextPhase == 0 ? 0.55 : 0.35)
            }
        }
    }

    private func scheduleDim() {
        dimTask?.cancel()
        dimTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, !isPaused, phaseIsActive else { return }
            isDimmed = true
        }
    }

    private func wakeBriefly() {
        isDimmed = false
        if !isPaused && phaseIsActive {
            scheduleDim()
        }
    }

    private func finishSession(minutes: Int) {
        tickerTask?.cancel()
        dimTask?.cancel()
        isDimmed = false
        UIApplication.shared.isIdleTimerDisabled = false

        audio.pause()
        audio.playChime()
        Haptics.success()

        store.recordStillness(
            minutes: minutes,
            anchorTitle: anchor.title,
            verseReference: anchor.verse.reference,
            soundscape: soundscape
        )

        withAnimation(.spring(response: 0.55, dampingFraction: 0.82)) {
            phase = .completed(minutesSaved: minutes)
        }

        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.2))
            audio.stop()
        }
    }

    private func cleanupSession() {
        tickerTask?.cancel()
        dimTask?.cancel()
        audio.stop()
        UIApplication.shared.isIdleTimerDisabled = false
    }
}
