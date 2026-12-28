import SwiftUI

/// Searchable, grouped picker over the bundled NIV Scripture library.
/// Shared by both Hold the Word and Abide stillness anchor selection.
struct ScripturePickerSheet: View {
    @Environment(RegaliaLockAppsFocusStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let selectedVerseID: String?
    let onSelect: (ScriptureCatalogItem) -> Void

    @State private var query = ""

    private var catalog: [ScriptureCatalogItem] {
        ScriptureLibrary.dwellCatalog(today: store.today)
    }

    private var filtered: [ScriptureCatalogItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return catalog }
        return catalog.filter {
            $0.verse.text.lowercased().contains(trimmed)
                || $0.verse.reference.lowercased().contains(trimmed)
                || $0.category.lowercased().contains(trimmed)
                || $0.tag.lowercased().contains(trimmed)
        }
    }

    private var grouped: [(category: String, items: [ScriptureCatalogItem])] {
        var order: [String] = []
        var buckets: [String: [ScriptureCatalogItem]] = [:]
        for item in filtered {
            if buckets[item.category] == nil {
                order.append(item.category)
            }
            buckets[item.category, default: []].append(item)
        }
        return order.map { ($0, buckets[$0] ?? []) }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RegaliaLockAppsFocusBackground(bloomStrength: 0.14)

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        searchBar

                        if grouped.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "magnifyingglass")
                                    .font(.title2)
                                    .foregroundStyle(RegaliaLockAppsFocusTheme.gold.opacity(0.75))
                                Text("No matching verses")
                                    .font(.headline)
                                    .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                                Text("Try searching by book, word, or armour piece.")
                                    .font(.footnote)
                                    .foregroundStyle(RegaliaLockAppsFocusTheme.steelBright)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 36)
                            .regaliaCard()
                        } else {
                            ForEach(grouped, id: \.category) { section in
                                VStack(alignment: .leading, spacing: 10) {
                                    Text(section.category.uppercased())
                                        .font(.caption2.weight(.semibold))
                                        .kerning(1.3)
                                        .foregroundStyle(RegaliaLockAppsFocusTheme.gold.opacity(0.85))
                                        .padding(.leading, 4)

                                    VStack(spacing: 10) {
                                        ForEach(section.items) { item in
                                            verseRow(item)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("Choose Scripture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .tint(RegaliaLockAppsFocusTheme.gold)
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .presentationDetents([.large])
        .presentationContentInteraction(.scrolls)
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(RegaliaLockAppsFocusTheme.steelBright)
            TextField("Search verses or references", text: $query)
                .font(.subheadline)
                .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                .tint(RegaliaLockAppsFocusTheme.gold)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(RegaliaLockAppsFocusTheme.steel)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .regaliaCard(cornerRadius: 16)
    }

    private func verseRow(_ item: ScriptureCatalogItem) -> some View {
        let isSelected = item.id == selectedVerseID
        let progress = store.progress(for: item.id)

        return Button {
            Haptics.tap()
            onSelect(item)
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(item.verse.creditedReference)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(RegaliaLockAppsFocusTheme.gold)

                    Spacer()

                    if progress?.isHeldInHeart == true {
                        Label("Held", systemImage: "checkmark.seal.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(RegaliaLockAppsFocusTheme.gold)
                    } else if let count = progress?.practiceCount, count > 0 {
                        Text("\(count)×")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(RegaliaLockAppsFocusTheme.steelBright)
                    }

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(RegaliaLockAppsFocusTheme.gold)
                    }
                }

                Text(item.verse.text)
                    .font(.system(size: 16, design: .serif))
                    .foregroundStyle(RegaliaLockAppsFocusTheme.bone)
                    .lineSpacing(3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .regaliaCard(cornerRadius: 18, highlighted: isSelected)
        }
        .buttonStyle(.regaliaPressable)
    }
}
