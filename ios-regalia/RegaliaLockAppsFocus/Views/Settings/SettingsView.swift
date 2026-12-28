import SwiftUI

/// Settings tab: name, daily time, reminders, and account maintenance.
/// The blocking controls live on their own Guard tab; a link row jumps there.
struct SettingsView: View {
    @Environment(RegaliaLockAppsFocusStore.self) private var store
    @Environment(ScreenTimeGuard.self) private var screenTime
    @Environment(ReminderScheduler.self) private var reminders
    @Environment(SubscriptionStore.self) private var subscriptions
    @Environment(\.openURL) private var openURL

    /// Binding to the root tab selection, so the Guard link row can switch tabs.
    @Binding var selection: Int

    @State private var name: String = ""
    @State private var dailyTime: Date = Date()
    @State private var showReasons = false
    @State private var showReset = false
    @State private var showPaywall = false
    @State private var showManageSubscription = false
    /// The always-available rate-and-review sheet.
    @State private var showRatingSheet = false
    /// The legal document being read, if any.
    @State private var legalDocument: LegalDocument?

    var body: some View {
        ZStack {
            RegaliaLockAppsFocusBackground(bloomStrength: 0.12)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Settings")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(RegaliaLockAppsFocusTheme.bone)

                    walkCard
                    subscriptionCard
                    rhythmCard
                    guardLinkRow
                    remindersCard
                    aboutCard
                    legalCard
                    dangerCard
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 110)
            }
            .scrollIndicators(.hidden)
        }
        .sheet(isPresented: $showReasons) {
            ReasonsEditor()
        }
        .sheet(item: $legalDocument) { document in
            LegalDocumentView(document: document)
        }
        .fullScreenCover(isPresented: $showPaywall) {
            PaywallView(context: .settings, name: store.profile.name)
        }
        .sheet(isPresented: $showRatingSheet) {
            RateRegaliaLockAppsFocusSheet()
        }
        .sheet(isPresented: $showManageSubscription, onDismiss: {
            // A cancellation or plan change made in there should show here at once.
            Task { await subscriptions.refreshStatus() }
        }) {
            ManageSubscriptionView()
        }
        .alert("Start over?", isPresented: $showReset) {
            Button("Erase everything", role: .destructive) {
                screenTime.forget()
                reminders.cancelAll()
                store.eraseEverything()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This clears your profile, streak, and the whole archive from this device.")
        }
        .onAppear {
            name = store.profile.name
            dailyTime = store.profile.dailyTime
            screenTime.refreshMode()
        }
        .task {
            await reminders.refreshPermission()
        }
    }

    // MARK: - Cards

    private var walkCard: some View {
        SettingsCard(title: "Your walk") {
            VStack(spacing: 14) {
                HStack {
                    Text("Name")
                        .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                    Spacer()
                    TextField("Your name", text: $name)
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(RegaliaLockAppsFocusTheme.gold)
                        .tint(RegaliaLockAppsFocusTheme.gold)
                        .textInputAutocapitalization(.words)
                        .onSubmit { commitName() }
                        .onChange(of: name) { _, _ in commitName() }
                }

                Divider().overlay(RegaliaLockAppsFocusTheme.hairline)

                HStack {
                    Text("Day")
                        .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                    Spacer()
                    Text("\(store.dayNumber)")
                        .monospacedDigit()
                        .foregroundStyle(RegaliaLockAppsFocusTheme.gold)
                }

                Divider().overlay(RegaliaLockAppsFocusTheme.hairline)

                HStack {
                    Text("Streak")
                        .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                    Spacer()
                    Text("\(store.streak) day\(store.streak == 1 ? "" : "s")")
                        .monospacedDigit()
                        .foregroundStyle(RegaliaLockAppsFocusTheme.gold)
                }

                if let aboutYou = store.profile.aboutYouLine {
                    Divider().overlay(RegaliaLockAppsFocusTheme.hairline)

                    HStack(alignment: .firstTextBaseline) {
                        Text("About you")
                            .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                        Spacer(minLength: 10)
                        Text(aboutYou)
                            .foregroundStyle(RegaliaLockAppsFocusTheme.gold)
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Divider().overlay(RegaliaLockAppsFocusTheme.hairline)

                Button {
                    Haptics.tap()
                    showReasons = true
                } label: {
                    settingsRow("Why you're here", value: store.profile.primaryReason, truncate: true)
                }
                .buttonStyle(.plain)
            }
            .font(.system(size: 16))
        }
    }

    /// Subscription state, and a way back to the plans for anyone not subscribed.
    private var subscriptionCard: some View {
        SettingsCard(title: "Subscription") {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text(subscriptions.isSubscribed ? "Plan" : "Status")
                        .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                    Spacer(minLength: 10)
                    Text(subscriptions.statusLine)
                        .foregroundStyle(subscriptions.isSubscribed ? RegaliaLockAppsFocusTheme.gold : RegaliaLockAppsFocusTheme.steel)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if subscriptions.isSubscribed {
                    Divider().overlay(RegaliaLockAppsFocusTheme.hairline)

                    Button {
                        Haptics.tap()
                        showManageSubscription = true
                    } label: {
                        HStack(spacing: 10) {
                            Text("Manage subscription")
                                .foregroundStyle(RegaliaLockAppsFocusTheme.gold)
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(RegaliaLockAppsFocusTheme.gold.opacity(0.7))
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)

                    Text("Change your plan, cancel, request a refund, or reach us for help.")
                        .font(.footnote)
                        .foregroundStyle(RegaliaLockAppsFocusTheme.steel)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Divider().overlay(RegaliaLockAppsFocusTheme.hairline)

                    Button {
                        Haptics.tap()
                        showPaywall = true
                    } label: {
                        settingsRow("See the plans", value: "Monthly · Yearly")
                    }
                    .buttonStyle(.plain)

                    Button {
                        Haptics.tap()
                        Task { await subscriptions.restore() }
                    } label: {
                        HStack(spacing: 8) {
                            if subscriptions.isRestoring {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(RegaliaLockAppsFocusTheme.gold)
                            }
                            Text("Restore purchases")
                                .foregroundStyle(RegaliaLockAppsFocusTheme.gold)
                            Spacer(minLength: 0)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(subscriptions.isRestoring)
                }
            }
            .font(.system(size: 16))
        }
    }

    private var rhythmCard: some View {
        SettingsCard(title: "Daily rhythm") {
            VStack(spacing: 14) {
                DatePicker(
                    "RegaliaLockAppsFocus time",
                    selection: $dailyTime,
                    displayedComponents: .hourAndMinute
                )
                .datePickerStyle(.compact)
                .tint(RegaliaLockAppsFocusTheme.gold)
                .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                .onChange(of: dailyTime) { _, newValue in
                    let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                    store.updateProfile { profile in
                        profile.dailyTimeMinutes = (parts.hour ?? 7) * 60 + (parts.minute ?? 0)
                    }
                    refreshReminders()
                }

                Divider().overlay(RegaliaLockAppsFocusTheme.hairline)

                HStack {
                    Text("Session length")
                        .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                    Spacer()
                    Text("\(RegaliaLockAppsFocusStore.sessionMinutes) min · 9 steps")
                        .foregroundStyle(RegaliaLockAppsFocusTheme.steel)
                }

            }
            .font(.system(size: 16))
        }
    }

    /// One-tap jump to the Guard tab, with a live summary of what's blocked.
    private var guardLinkRow: some View {
        SettingsCard(title: "The guard") {
            Button {
                Haptics.tap()
                selection = 2
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: screenTime.isLive ? "lock.shield.fill" : "lock.shield")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(screenTime.isLive ? RegaliaLockAppsFocusTheme.gold : RegaliaLockAppsFocusTheme.steel)
                        .frame(width: 32, height: 32)
                        .background { Circle().fill((screenTime.isLive ? RegaliaLockAppsFocusTheme.gold : RegaliaLockAppsFocusTheme.steel).opacity(0.14)) }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Blocked apps & passes")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                        Text(guardSummary)
                            .font(.footnote)
                            .foregroundStyle(RegaliaLockAppsFocusTheme.steel)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    Spacer(minLength: 8)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(RegaliaLockAppsFocusTheme.steel.opacity(0.7))
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the Guard tab")
        }
    }

    private var guardSummary: String {
        let count = screenTime.selectionCount
        let relock = store.guardPreferences.bedtimeDate.formatted(date: .omitted, time: .shortened)
        if count == 0 { return "Nothing blocked yet — choose your apps" }
        let passes = "\(store.unlocksLeftThisWeek) pass\(store.unlocksLeftThisWeek == 1 ? "" : "es") left"
        return "\(count) blocked · re-locks at \(relock) · \(passes)"
    }

    private var remindersCard: some View {
        SettingsCard(title: "Reminders") {
            VStack(alignment: .leading, spacing: 14) {
                Toggle("Send me reminders", isOn: reminderBinding(\.remindersEnabled))
                    .tint(RegaliaLockAppsFocusTheme.gold)
                    .foregroundStyle(RegaliaLockAppsFocusTheme.bone)

                if store.guardPreferences.remindersEnabled {
                    Divider().overlay(RegaliaLockAppsFocusTheme.hairline)

                    HStack {
                        Text("Daily verse nudge")
                            .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                        Spacer()
                        Text(store.profile.dailyTime.formatted(date: .omitted, time: .shortened))
                            .foregroundStyle(RegaliaLockAppsFocusTheme.gold)
                    }

                    Divider().overlay(RegaliaLockAppsFocusTheme.hairline)

                    Toggle("Evening nudge if the armour isn't on", isOn: reminderBinding(\.eveningNudge))
                        .tint(RegaliaLockAppsFocusTheme.gold)
                        .foregroundStyle(RegaliaLockAppsFocusTheme.bone)

                    Toggle("Warn me when a streak is at risk", isOn: reminderBinding(\.streakWarning))
                        .tint(RegaliaLockAppsFocusTheme.gold)
                        .foregroundStyle(RegaliaLockAppsFocusTheme.bone)

                    Toggle("Tell me when an unlock pass ends", isOn: reminderBinding(\.passExpiryNote))
                        .tint(RegaliaLockAppsFocusTheme.gold)
                        .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                }

                if reminders.permission == .denied {
                    Text("Notifications are off for RegaliaLockAppsFocus in iOS Settings, so nothing can be delivered.")
                        .font(.caption)
                        .foregroundStyle(RegaliaLockAppsFocusTheme.crimson.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(.system(size: 16))
        }
    }

    /// Toggle binding that persists the preference and rebuilds the pending reminders.
    private func reminderBinding(_ keyPath: WritableKeyPath<GuardPreferences, Bool>) -> Binding<Bool> {
        Binding(
            get: { store.guardPreferences[keyPath: keyPath] },
            set: { newValue in
                store.updateGuardPreferences { $0[keyPath: keyPath] = newValue }
                Task {
                    if newValue, reminders.permission != .granted {
                        await reminders.requestPermission()
                    }
                    refreshReminders()
                }
            }
        )
    }

    private func refreshReminders() {
        reminders.refresh(
            preferences: store.guardPreferences,
            dailyMinutes: store.profile.dailyTimeMinutes,
            verseLine: store.today.dailyVerse?.text,
            verseReference: store.today.dailyVerse?.creditedReference,
            name: store.profile.name,
            isArmourOn: store.isArmourComplete,
            streak: store.streak,
            missedYesterday: store.missedYesterday
        )
    }

    private var aboutCard: some View {
        SettingsCard(title: "The armour") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Every session walks Ephesians 6:10-18 in full, renews the mind with Romans 12:2, and stands against temptation with 1 Corinthians 10:13.")
                    .font(.footnote)
                    .foregroundStyle(RegaliaLockAppsFocusTheme.steel)
                    .fixedSize(horizontal: false, vertical: true)

                ArmourTrack(equipped: ArmourPiece.allCases)
                    .padding(.top, 4)
            }
        }
    }

    /// Support and the legal small print — reachable from Settings without going
    /// through the paywall, which App Review checks for.
    private var legalCard: some View {
        SettingsCard(title: "Support & legal") {
            VStack(spacing: 14) {
                Button {
                    Haptics.tap()
                    showRatingSheet = true
                } label: {
                    HStack(spacing: 10) {
                        Text("Rate RegaliaLockAppsFocus")
                            .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                        Spacer(minLength: 8)
                        Image(systemName: "star.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(RegaliaLockAppsFocusTheme.gold.opacity(0.8))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(RegaliaLockAppsFocusTheme.steel.opacity(0.7))
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the rating card")
                Divider().overlay(RegaliaLockAppsFocusTheme.hairline)
                webRow("Contact support", urlString: SubscriptionLinks.support)
                Divider().overlay(RegaliaLockAppsFocusTheme.hairline)
                documentRow("Terms of use", document: .terms)
                Divider().overlay(RegaliaLockAppsFocusTheme.hairline)
                documentRow("Privacy policy", document: .privacy)
                Divider().overlay(RegaliaLockAppsFocusTheme.hairline)

                Text("\(LegalEntity.name) · \(LegalEntity.email)")
                    .font(.footnote)
                    .foregroundStyle(RegaliaLockAppsFocusTheme.steel)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.system(size: 16))
        }
    }

    /// Legal text lives in the app, so it opens here rather than in a browser.
    private func documentRow(_ title: String, document: LegalDocument) -> some View {
        Button {
            Haptics.tap()
            legalDocument = document
        } label: {
            HStack(spacing: 10) {
                Text(title)
                    .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(RegaliaLockAppsFocusTheme.steel.opacity(0.7))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens \(document.title) in RegaliaLockAppsFocus")
    }

    private func webRow(_ title: String, urlString: String) -> some View {
        Button {
            Haptics.tap()
            if let url = URL(string: urlString) { openURL(url) }
        } label: {
            HStack(spacing: 10) {
                Text(title)
                    .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(RegaliaLockAppsFocusTheme.steel.opacity(0.7))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the RegaliaLockAppsFocus website")
    }

    private var dangerCard: some View {
        VStack(spacing: 12) {
            Button {
                Haptics.tap()
                store.resetToday()
            } label: {
                Text("Reset today's session")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(RegaliaLockAppsFocusTheme.gold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .regaliaCard(cornerRadius: 18)
            }
            .buttonStyle(.plain)

            Button {
                Haptics.warn()
                showReset = true
            } label: {
                Text("Erase everything")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(RegaliaLockAppsFocusTheme.crimson)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .regaliaCard(cornerRadius: 18)
            }
            .buttonStyle(.plain)
        }
    }

    private func settingsRow(_ title: String, value: String, truncate: Bool = false) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
            Spacer(minLength: 8)
            Text(value)
                .foregroundStyle(RegaliaLockAppsFocusTheme.steel)
                .lineLimit(truncate ? 1 : nil)
                .truncationMode(.tail)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(RegaliaLockAppsFocusTheme.steel.opacity(0.7))
        }
        .contentShape(.rect)
    }

    private func commitName() {
        store.updateProfile { $0.name = name }
    }
}

/// The always-available rating card, opened from Settings — it ignores the
/// automatic ask's lifetime caps, so anyone can rate on their own terms.
private struct RateRegaliaLockAppsFocusSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                RegaliaLockAppsFocusBackground(bloomStrength: 0.12)

                ScrollView {
                    RatingAskCard(mode: .manual) {
                        dismiss()
                    }
                    .padding(20)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("Rate RegaliaLockAppsFocus")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.tint(RegaliaLockAppsFocusTheme.gold)
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
    }
}

/// A titled settings panel, shared by Settings and the Guard tab.
struct SettingsCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .kerning(1.4)
                .foregroundStyle(RegaliaLockAppsFocusTheme.gold.opacity(0.8))
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .regaliaCard()
    }
}

/// Sheet for editing why the user is here.
private struct ReasonsEditor: View {
    @Environment(RegaliaLockAppsFocusStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                RegaliaLockAppsFocusBackground(bloomStrength: 0.1)

                ScrollView {
                    VStack(spacing: 10) {
                        Text("The first one you choose is what the lock gate reminds you of.")
                            .font(.footnote)
                            .foregroundStyle(RegaliaLockAppsFocusTheme.steel)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.bottom, 4)

                        ForEach(SeekingReason.allCases) { reason in
                            RegaliaLockAppsFocusSelectRow(
                                title: reason.title,
                                systemImage: reason.symbol,
                                isSelected: store.profile.reasons.contains(reason)
                            ) {
                                store.updateProfile { profile in
                                    if profile.reasons.contains(reason) {
                                        profile.reasons.remove(reason)
                                    } else {
                                        profile.reasons.insert(reason)
                                    }
                                }
                            }
                        }
                    }
                    .padding(20)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("Why you're here")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.tint(RegaliaLockAppsFocusTheme.gold)
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
    }
}
