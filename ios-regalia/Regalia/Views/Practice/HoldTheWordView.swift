import SwiftUI

/// Hold the Word — Scripture Dwell & Memory.
/// A calm, local practice for dwelling on and memorising bundled NIV verses
/// through Read, progressive Word fade (3 stages), and First letters recall.
struct HoldTheWordView: View {
    @Environment(RegaliaStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    enum Mode: String, CaseIterable, Identifiable {
        case read = "Read"
        case wordFade = "Word fade"
        case firstLetters = "First letters"

        var id: String { rawValue }
    }

    @State private var item: ScriptureCatalogItem = ScriptureCatalogItem(
        verse: ScriptureLibrary.stillness[0],
        category: "Stillness",
        tag: "Sword of the Spirit"
    )
    @State private var mode: Mode = .wordFade
    @State private var fadeStage: Int = 1 // 1...3
    @State private var focusedPhraseIndex: Int? = nil
    @State private var peekedIndices: Set<Int> = []
    @State private var peekedDuringAttempt: Bool = false
    @State private var showVersePicker = false
    @State private var confirmationBanner: String? = nil
    @State private var bannerTask: Task<Void, Never>?

    private var words: [String] {
        item.verse.text.split(separator: " ").map(String.init)
    }

    private var phrases: [String] {
        let raw = item.verse.text
        var result: [String] = []
        var current = ""
        for ch in raw {
            current.append(ch)
            if ch == "," || ch == ";" || ch == "." || ch == "!" || ch == "?" || ch == "—" {
                let trimmed = current.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty { result.append(trimmed) }
                current = ""
            }
        }
        let remainder = current.trimmingCharacters(in: .whitespaces)
        if !remainder.isEmpty { result.append(remainder) }
        return result.isEmpty ? [raw] : result
    }

    private var progress: VerseMemoryProgress? {
        store.progress(for: item.id)
    }

    var body: some View {
        ZStack {
            RegaliaBackground(tint: RegaliaTheme.gold, bloomStrength: 0.20)

            VStack(spacing: 0) {
                topBar
                modeSwitcher
                    .padding(.horizontal, 20)
                    .padding(.top, 10)

                ScrollView {
                    VStack(spacing: 18) {
                        verseCard
                        statusPill

                        if let confirmationBanner {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.seal.fill")
                                    .foregroundStyle(RegaliaTheme.gold)
                                Text(confirmationBanner)
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(RegaliaTheme.bone)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .regaliaCard(cornerRadius: 16, highlighted: true)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)

                bottomActions
                    .padding(.horizontal, 20)
                    .padding(.bottom, 18)
            }
        }
        .onAppear {
            loadInitialVerse()
        }
        .onDisappear {
            bannerTask?.cancel()
        }
        .sheet(isPresented: $showVersePicker) {
            ScripturePickerSheet(selectedVerseID: item.id) { picked in
                selectVerse(picked)
            }
        }
    }

    // MARK: - Top bar & mode switcher

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                Haptics.tap()
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(RegaliaTheme.bone)
                    .frame(width: 38, height: 38)
                    .background(
                        Circle()
                            .fill(RegaliaTheme.surface.opacity(0.75))
                            .overlay(Circle().stroke(RegaliaTheme.hairline, lineWidth: 1))
                    )
            }
            .buttonStyle(.regaliaPressable)
            .accessibilityLabel("Back")

            VStack(alignment: .leading, spacing: 1) {
                Text("Hold the Word")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(RegaliaTheme.bone)
                Text("Scripture Dwell")
                    .font(.caption)
                    .foregroundStyle(RegaliaTheme.steelBright)
            }

            Spacer()

            Menu {
                Button {
                    showVersePicker = true
                } label: {
                    Label("Choose another verse", systemImage: "book.pages")
                }

                if progress != nil {
                    Button(role: .destructive) {
                        Haptics.tap()
                        store.resetVerseProgress(for: item.id)
                        fadeStage = 1
                        peekedIndices.removeAll()
                        peekedDuringAttempt = false
                    } label: {
                        Label("Reset verse progress", systemImage: "arrow.counterclockwise")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(RegaliaTheme.bone)
                    .frame(width: 38, height: 38)
                    .background(
                        Circle()
                            .fill(RegaliaTheme.surface.opacity(0.75))
                            .overlay(Circle().stroke(RegaliaTheme.hairline, lineWidth: 1))
                    )
            }
            .accessibilityLabel("Options")
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
    }

    private var modeSwitcher: some View {
        HStack(spacing: 4) {
            ForEach(Mode.allCases) { option in
                let selected = mode == option
                Button {
                    Haptics.tap()
                    withAnimation(.easeInOut(duration: 0.22)) {
                        mode = option
                        peekedIndices.removeAll()
                        peekedDuringAttempt = false
                        focusedPhraseIndex = nil
                    }
                } label: {
                    Text(option.rawValue)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(selected ? RegaliaTheme.canvasBottom : RegaliaTheme.bone.opacity(0.9))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background {
                            if selected {
                                Capsule().fill(RegaliaTheme.goldSheen)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .regaliaCard(cornerRadius: 24)
    }

    // MARK: - Verse card

    private var verseCard: some View {
        VStack(spacing: 22) {
            Group {
                switch mode {
                case .read:
                    readContent
                case .wordFade:
                    fadeContent
                case .firstLetters:
                    firstLettersContent
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 12) {
                Text(item.verse.creditedReference)
                    .font(.subheadline)
                    .foregroundStyle(RegaliaTheme.steelBright)

                // Three mastery / stage dots
                HStack(spacing: 8) {
                    ForEach(1...3, id: \.self) { dot in
                        let filled = activeDotCount >= dot
                        Circle()
                            .fill(filled ? RegaliaTheme.gold : Color.clear)
                            .overlay(
                                Circle().stroke(
                                    filled ? RegaliaTheme.gold : RegaliaTheme.steel.opacity(0.6),
                                    lineWidth: 1.5
                                )
                            )
                            .frame(width: 11, height: 11)
                    }
                }

                Text(helperCaption)
                    .font(.caption)
                    .foregroundStyle(RegaliaTheme.steelBright)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 26)
        .regaliaCard(cornerRadius: 24, highlighted: true)
    }

    private var readContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(phrases.enumerated()), id: \.offset) { index, phrase in
                let isFocused = focusedPhraseIndex == nil || focusedPhraseIndex == index
                Button {
                    Haptics.tap()
                    withAnimation(.easeInOut(duration: 0.25)) {
                        focusedPhraseIndex = (focusedPhraseIndex == index) ? nil : index
                    }
                } label: {
                    Text(phrase)
                        .font(.system(size: 24, design: .serif))
                        .foregroundStyle(isFocused ? RegaliaTheme.bone : RegaliaTheme.steel.opacity(0.45))
                        .lineSpacing(6)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var fadeContent: some View {
        VerseWordFlowLayout(horizontalSpacing: 7, verticalSpacing: 12) {
            ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                let hidden = isWordHiddenInFade(index: index, word: word)
                let peeking = peekedIndices.contains(index)

                if hidden && !peeking {
                    Button {
                        peekWord(at: index)
                    } label: {
                        Text(blankPlaceholder(for: word))
                            .font(.system(size: 23, design: .serif))
                            .foregroundStyle(.clear)
                            .overlay(alignment: .bottom) {
                                Rectangle()
                                    .fill(RegaliaTheme.gold.opacity(0.85))
                                    .frame(height: 1.8)
                                    .offset(y: -2)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Hidden word, tap to peek")
                } else {
                    Text(word)
                        .font(.system(size: 23, design: .serif))
                        .foregroundStyle(peeking ? RegaliaTheme.gold : RegaliaTheme.bone)
                        .animation(.easeInOut(duration: 0.2), value: peeking)
                }
            }
        }
    }

    private var firstLettersContent: some View {
        VerseWordFlowLayout(horizontalSpacing: 7, verticalSpacing: 12) {
            ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                let peeking = peekedIndices.contains(index)

                Button {
                    peekWord(at: index)
                } label: {
                    if peeking {
                        Text(word)
                            .font(.system(size: 23, design: .serif))
                            .foregroundStyle(RegaliaTheme.gold)
                    } else {
                        firstLetterToken(for: word)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("First letter cue, tap to peek")
            }
        }
    }

    private func firstLetterToken(for word: String) -> some View {
        let leadingPunct = String(word.prefix { !$0.isLetter && !$0.isNumber })
        let rest = word.dropFirst(leadingPunct.count)
        let trailingPunct = String(rest.reversed().prefix { !$0.isLetter && !$0.isNumber }.reversed())
        let core = String(rest.dropLast(trailingPunct.count))
        let firstChar = core.first.map(String.init) ?? ""
        let hiddenCount = max(0, core.count - 1)

        return HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text(leadingPunct + firstChar)
                .font(.system(size: 23, design: .serif))
                .foregroundStyle(RegaliaTheme.bone)
            if hiddenCount > 0 {
                Text(String(repeating: "n", count: min(hiddenCount, 7)))
                    .font(.system(size: 20, design: .serif))
                    .foregroundStyle(.clear)
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .fill(RegaliaTheme.gold.opacity(0.65))
                            .frame(height: 1.5)
                            .offset(y: -2)
                    }
            }
            if !trailingPunct.isEmpty {
                Text(trailingPunct)
                    .font(.system(size: 23, design: .serif))
                    .foregroundStyle(RegaliaTheme.bone)
            }
        }
    }

    // MARK: - Status pill & bottom actions

    private var statusPill: some View {
        HStack(spacing: 8) {
            Image(systemName: progress?.isHeldInHeart == true ? "checkmark.seal.fill" : "book.closed.fill")
                .font(.footnote)
                .foregroundStyle(RegaliaTheme.gold)

            Text(statusText)
                .font(.footnote.weight(.medium))
                .foregroundStyle(RegaliaTheme.bone)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity)
        .regaliaCard(cornerRadius: 20)
    }

    private var bottomActions: some View {
        VStack(spacing: 12) {
            Button {
                handlePrimaryAction()
            } label: {
                Text(primaryButtonTitle)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(RegaliaTheme.canvasBottom)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background {
                        Capsule()
                            .fill(RegaliaTheme.goldSheen)
                            .shadow(color: RegaliaTheme.gold.opacity(0.35), radius: 14, y: 5)
                    }
            }
            .buttonStyle(.regaliaPressable)

            Button {
                Haptics.tap()
                showVersePicker = true
            } label: {
                Text("Choose another verse")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(RegaliaTheme.bone)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .regaliaCard(cornerRadius: 26)
            }
            .buttonStyle(.regaliaPressable)
        }
    }

    // MARK: - Helpers & actions

    private var activeDotCount: Int {
        switch mode {
        case .read:
            return min(3, progress?.highestStage ?? 0)
        case .wordFade:
            return fadeStage
        case .firstLetters:
            return 3
        }
    }

    private var helperCaption: String {
        switch mode {
        case .read:
            return focusedPhraseIndex == nil
                ? "Tap any phrase to dwell on it slowly"
                : "Tap again to see the full passage"
        case .wordFade:
            return "Tap any blank to peek · \(fadeStage) of 3 stages"
        case .firstLetters:
            return "Tap any word to peek · First-letter recall"
        }
    }

    private var statusText: String {
        let count = progress?.practiceCount ?? 0
        let prefix = progress?.isHeldInHeart == true ? "Held in heart" : item.tag
        if count == 0 {
            return "\(prefix) · Ready to practise"
        }
        return "\(prefix) · Practised \(count) time\(count == 1 ? "" : "s")"
    }

    private var primaryButtonTitle: String {
        switch mode {
        case .read:
            return "Move to Word fade"
        case .wordFade:
            return fadeStage < 3 ? "Next stage" : "Recite & hold"
        case .firstLetters:
            return "Recite & hold"
        }
    }

    private func loadInitialVerse() {
        let catalog = ScriptureLibrary.dwellCatalog(today: store.today)
        if let first = catalog.first {
            item = first
        }
    }

    private func selectVerse(_ picked: ScriptureCatalogItem) {
        withAnimation(.easeInOut(duration: 0.25)) {
            item = picked
            fadeStage = 1
            focusedPhraseIndex = nil
            peekedIndices.removeAll()
            peekedDuringAttempt = false
            confirmationBanner = nil
        }
    }

    private func isWordHiddenInFade(index: Int, word: String) -> Bool {
        let letters = word.filter(\.isLetter)
        if letters.count <= 2 && fadeStage == 1 { return false }
        // Deterministic pseudo-random bucket (0..<10) per verse + index
        let seed = abs((item.id.hashValue &* 31) ^ (index &* 97) ^ (word.count &* 13)) % 10
        switch fadeStage {
        case 1: return seed < 3   // ~30% hidden
        case 2: return seed < 6   // ~60% hidden
        default: return seed < 9  // ~85% hidden
        }
    }

    private func blankPlaceholder(for word: String) -> String {
        let len = max(3, min(word.count, 10))
        return String(repeating: "n", count: len)
    }

    private func peekWord(at index: Int) {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
        peekedDuringAttempt = true
        peekedIndices.insert(index)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1800))
            peekedIndices.remove(index)
        }
    }

    private func handlePrimaryAction() {
        switch mode {
        case .read:
            Haptics.tap()
            store.recordVersePractice(verse: item.verse, stage: 0, heldInHeart: false)
            withAnimation(.easeInOut(duration: 0.25)) {
                mode = .wordFade
                fadeStage = 1
                peekedIndices.removeAll()
                peekedDuringAttempt = false
            }

        case .wordFade:
            if fadeStage < 3 {
                Haptics.tap()
                store.recordVersePractice(verse: item.verse, stage: fadeStage, heldInHeart: false)
                withAnimation(.easeInOut(duration: 0.25)) {
                    fadeStage += 1
                    peekedIndices.removeAll()
                    peekedDuringAttempt = false
                }
            } else {
                let heldCleanly = !peekedDuringAttempt
                store.recordVersePractice(verse: item.verse, stage: 3, heldInHeart: heldCleanly)
                Haptics.success()
                showBanner(heldCleanly
                           ? "Held in heart — try First letters whenever you're ready."
                           : "Practised — recite once without peeking to hold in heart.")
                withAnimation(.easeInOut(duration: 0.25)) {
                    mode = .firstLetters
                    peekedIndices.removeAll()
                    peekedDuringAttempt = false
                }
            }

        case .firstLetters:
            let heldCleanly = !peekedDuringAttempt
            store.recordVersePractice(verse: item.verse, stage: 4, heldInHeart: heldCleanly)
            Haptics.success()
            showBanner(heldCleanly
                       ? "Held in heart — this word is yours."
                       : "Practised — try once without peeking to seal it in heart.")
            peekedIndices.removeAll()
            peekedDuringAttempt = false
        }
    }

    private func showBanner(_ text: String) {
        bannerTask?.cancel()
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
            confirmationBanner = text
        }
        bannerTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) {
                confirmationBanner = nil
            }
        }
    }
}

/// Wrapping flow layout so faded blanks and first-letter tokens flow naturally
/// like prose while staying individually tappable.
private struct VerseWordFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 7
    var verticalSpacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            x += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxWidth, x), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
