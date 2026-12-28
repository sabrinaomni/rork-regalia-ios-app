import SwiftUI

/// The Guard tab: Screen Time status, the blocked-apps picker, the nightly
/// re-lock, unlock passes, and the in-app preview tiles.
struct GuardView: View {
    @Environment(RegaliaLockAppsFocusStore.self) private var store
    @Environment(ScreenTimeGuard.self) private var screenTime
    @Environment(ReminderScheduler.self) private var reminders

    @State private var bedtime: Date = Date()
    @State private var showApps = false
    @State private var previewApp: GuardedApp?

    var body: some View {
        ZStack {
            RegaliaLockAppsFocusBackground(bloomStrength: 0.12)

            ScrollView {
                VStack(alignment: .leading, spacing: RegaliaLockAppsFocusLayout.sectionStack) {
                    Text("The Guard")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(RegaliaLockAppsFocusTheme.bone)

                    guardCard
                    previewCard
                }
                .padding(.horizontal, 20)
                .padding(.bottom, RegaliaLockAppsFocusLayout.tabbedScrollBottom)
            }
            .scrollIndicators(.hidden)
        }
        .sheet(isPresented: $showApps) {
            GuardedAppsEditor()
        }
        .fullScreenCover(item: $previewApp) { app in
            LockGateView(target: LockTarget(app: app)) {
                previewApp = nil
            } onClose: {
                previewApp = nil
            }
        }
        .onAppear {
            bedtime = store.guardPreferences.bedtimeDate
            screenTime.refreshMode()
        }
    }

    // MARK: - Cards

    private var guardCard: some View {
        SettingsCard(title: "The guard") {
            VStack(alignment: .leading, spacing: RegaliaLockAppsFocusLayout.cardStack) {
                GuardSetupPanel()

                Divider().overlay(RegaliaLockAppsFocusTheme.hairline)

                DatePicker(
                    "Re-lock at night",
                    selection: $bedtime,
                    displayedComponents: .hourAndMinute
                )
                .datePickerStyle(.compact)
                .tint(RegaliaLockAppsFocusTheme.gold)
                .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                .onChange(of: bedtime) { _, newValue in
                    let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                    let minutes = (parts.hour ?? 22) * 60 + (parts.minute ?? 0)
                    store.updateGuardPreferences { $0.bedtimeMinutes = minutes }
                    screenTime.scheduleBedtimeRelock(bedtimeMinutes: minutes)
                }

                Text("Finishing the session releases everything for the rest of the day. The guard closes again at this hour.")
                    .font(.caption)
                    .foregroundStyle(RegaliaLockAppsFocusTheme.steelBright)
                    .fixedSize(horizontal: false, vertical: true)

                Divider().overlay(RegaliaLockAppsFocusTheme.hairline)

                HStack {
                    Text("Unlock passes left")
                        .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                    Spacer()
                    Text("\(store.unlocksLeftThisWeek) of \(RegaliaLockAppsFocusStore.weeklyUnlockAllowance)")
                        .monospacedDigit()
                        .foregroundStyle(store.unlocksLeftThisWeek > 0 ? RegaliaLockAppsFocusTheme.gold : RegaliaLockAppsFocusTheme.crimson)
                }
            }
            .font(.system(size: 16))
        }
    }

    private var previewCard: some View {
        SettingsCard(title: "In-app preview") {
            VStack(alignment: .leading, spacing: RegaliaLockAppsFocusLayout.cardStack) {
                if store.profile.guardedApps.isEmpty {
                    Text("Nothing is guarded yet.")
                        .font(.footnote)
                        .foregroundStyle(RegaliaLockAppsFocusTheme.steelBright)
                } else {
                    ScrollView(.horizontal) {
                        HStack(spacing: RegaliaLockAppsFocusLayout.rowStack) {
                            ForEach(store.profile.guardedApps) { app in
                                Label(app.name, systemImage: app.symbol)
                                    .font(.caption)
                                    .foregroundStyle(app.tint)
                                    .padding(.vertical, 7)
                                    .padding(.horizontal, 12)
                                    .background(Capsule().fill(app.tint.opacity(0.14)))
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }

                Button {
                    Haptics.tap()
                    showApps = true
                } label: {
                    guardRow("Edit guarded apps", value: "\(store.profile.guardedApps.count)")
                }
                .buttonStyle(.plain)

                if let first = store.profile.guardedApps.first {
                    Divider().overlay(RegaliaLockAppsFocusTheme.hairline)
                    Button {
                        Haptics.tap()
                        previewApp = first
                    } label: {
                        guardRow("Preview the lock gate", value: "")
                    }
                    .buttonStyle(.plain)
                }

            }
            .font(.system(size: 16))
        }
    }

    private func guardRow(_ title: String, value: String, truncate: Bool = false) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
            Spacer(minLength: 8)
            Text(value)
                .foregroundStyle(RegaliaLockAppsFocusTheme.steelBright)
                .lineLimit(truncate ? 1 : nil)
                .truncationMode(.tail)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(RegaliaLockAppsFocusTheme.steel.opacity(0.7))
        }
        .contentShape(.rect)
    }
}

/// Sheet for editing which apps RegaliaLockAppsFocus guards in the preview flow.
private struct GuardedAppsEditor: View {
    @Environment(RegaliaLockAppsFocusStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    /// True once every tile in the catalog is chosen, which turns the control
    /// into Deselect all.
    private var isEverythingSelected: Bool {
        store.profile.guardedAppIDs.count >= GuardedApp.catalog.count
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RegaliaLockAppsFocusBackground(bloomStrength: 0.1)

                ScrollView {
                    VStack(spacing: RegaliaLockAppsFocusLayout.rowStack) {
                        selectAllRow

                        ForEach(GuardedApp.catalog) { app in
                            RegaliaLockAppsFocusSelectRow(
                                title: app.name,
                                systemImage: app.symbol,
                                tint: app.tint,
                                isSelected: store.profile.guardedAppIDs.contains(app.id)
                            ) {
                                store.updateProfile { profile in
                                    if profile.guardedAppIDs.contains(app.id) {
                                        profile.guardedAppIDs.remove(app.id)
                                    } else {
                                        profile.guardedAppIDs.insert(app.id)
                                    }
                                }
                            }
                        }
                    }
                    .padding(20)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("Guarded apps")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.tint(RegaliaLockAppsFocusTheme.gold)
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
    }

    /// One tap takes every tile, or gives them all back.
    private var selectAllRow: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(isEverythingSelected ? "Deselect all" : "Select all")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                Text("\(store.profile.guardedAppIDs.count) of \(GuardedApp.catalog.count) chosen")
                    .font(.caption)
                    .foregroundStyle(RegaliaLockAppsFocusTheme.steelBright)
            }

            Spacer(minLength: 8)

            Image(systemName: isEverythingSelected ? "xmark.circle.fill" : "checkmark.circle.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(RegaliaLockAppsFocusTheme.gold)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .contentShape(.rect)
        .regaliaCard(highlighted: true)
        .onTapGesture { toggleAll() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(isEverythingSelected ? "Deselect all apps" : "Select all apps")
    }

    private func toggleAll() {
        Haptics.tap()
        let selectAll = !isEverythingSelected
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            store.updateProfile { profile in
                profile.guardedAppIDs = selectAll
                    ? Set(GuardedApp.catalog.map(\.id))
                    : []
            }
        }
    }
}
