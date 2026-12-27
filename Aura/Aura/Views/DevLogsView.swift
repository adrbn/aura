import SwiftUI

struct DevLogsView: View {
    @State private var logger = AppLogger.shared
    @State private var filterLevel: AppLogger.LogLevel?
    /// Away from the top the list holds still: new lines would push the one being read away.
    @State private var frozen: [AppLogger.LogEntry]?
    @State private var scrolledAway = false
    @State private var paused = false

    private var shownEntries: [AppLogger.LogEntry] { frozen ?? filteredEntries }

    private var filteredEntries: [AppLogger.LogEntry] {
        let entries = logger.entries.reversed()
        guard let level = filterLevel else { return Array(entries) }
        return entries.filter { $0.level == level }
    }

    var body: some View {
        List { EnterRows {
            if filteredEntries.isEmpty {
                Text("No logs yet")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(shownEntries) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(entry.level.rawValue)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(levelColor(entry.level))
                            Text(entry.timestamp, format: .dateTime.hour().minute().second().secondFraction(.fractional(2)))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Text(entry.message)
                            .font(.caption)
                            .textSelection(.enabled)
                    }
                    .padding(.vertical, 2)
                }
            }
        } }
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 40 } action: { _, away in
            scrolledAway = away
            freeze()
        }
        .onChange(of: filterLevel) { if frozen != nil { frozen = filteredEntries } }
        .onChange(of: paused) { freeze() }
        // Not `endsAboveBottomChrome`: this page keeps its own place while lines come in.
        .safeAreaInset(edge: .bottom, spacing: 0) { ListEndSpacer() }
        .scrollIndicators(.hidden)
        .auraSettingsRowHeight()
        .scrollContentBackground(.hidden)
        .tabRootCanvas(.themeGroupedPageBg)
        // Each row's card goes with its words under the bar, as on the Settings pages.
        .environment(\.scrollEnterCards, true)
        .navigationTitle("dev logs (\(filteredEntries.count))")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    paused.toggle()
                } label: {
                    Image(systemName: paused ? "play.fill" : "pause.fill")
                }
                .accessibilityLabel(paused ? "Resume" : "Pause")
                .tint(.primary)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    // Filter section
                    Section("Filter") {
                        Button {
                            filterLevel = nil
                        } label: {
                            Label("All Levels", systemImage: filterLevel == nil ? "checkmark" : "")
                        }
                        ForEach([AppLogger.LogLevel.debug, .info, .warning, .error], id: \.rawValue) { level in
                            Button {
                                filterLevel = filterLevel == level ? nil : level
                            } label: {
                                Label(level.rawValue, systemImage: filterLevel == level ? "checkmark" : "")
                            }
                        }
                    }
                    Section {
                        Button {
                            let text = logger.exportText()
                            UIPasteboard.general.string = text
                            ToastManager.shared.show(String(localized: "Logs copied"), icon: "doc.on.doc")
                        } label: {
                            Label("Copy All", systemImage: "doc.on.doc")
                        }
                        Button {
                            // Presented by UIKit: wrapped in a SwiftUI sheet it came up grey and empty.
                            if let url = logger.exportToFile() { StoryShare.present([url]) }
                        } label: {
                            Label("Export as File", systemImage: "square.and.arrow.up")
                        }
                        Button(role: .destructive) {
                            logger.clear()
                        } label: {
                            Label("Clear Logs", systemImage: "trash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .tint(.primary)
            }
        }
    }

    /// Paused or scrolled away from the newest line: the list holds still.
    private func freeze() {
        let hold = paused || scrolledAway
        if hold, frozen == nil { frozen = filteredEntries }
        if !hold { frozen = nil }
    }

    private func levelColor(_ level: AppLogger.LogLevel) -> Color {
        switch level {
        case .debug: return .gray
        case .info: return .blue
        case .warning: return .orange
        case .error: return .red
        }
    }
}

