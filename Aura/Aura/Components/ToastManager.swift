import SwiftUI

@Observable
final class ToastManager {
    static let shared = ToastManager()

    var currentToast: ToastMessage?
    private var dismissTask: Task<Void, Never>?

    struct ToastMessage: Equatable {
        let text: String
        let icon: String
        /// A button at the toast's end, e.g. Undo; tapping it runs the handler and hides the toast.
        var action: (title: String, handler: () -> Void)? = nil
        /// What the notice is about — a song's title — under `text`, with its cover.
        var title: String? = nil
        var coverArt: String? = nil
        let id = UUID()

        static func == (lhs: ToastMessage, rhs: ToastMessage) -> Bool {
            lhs.id == rhs.id
        }
    }

    func show(_ text: String, icon: String = "checkmark.circle.fill",
              duration: Double = 2.5, action: (title: String, handler: () -> Void)? = nil,
              title: String? = nil, coverArt: String? = nil) {
        dismissTask?.cancel()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            currentToast = ToastMessage(text: text, icon: icon, action: action, title: title, coverArt: coverArt)
        }
        dismissTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) {
                currentToast = nil
            }
        }
    }

    func dismiss() {
        dismissTask?.cancel()
        withAnimation(.easeOut(duration: 0.25)) { currentToast = nil }
    }
}

#if os(iOS)
/// The app's notices, in a glass pill just under the status bar.
struct ToastOverlay: View {
    @State private var toast = ToastManager.shared
    @State private var shown: ToastManager.ToastMessage?
    @State private var open = false

    private var safeTop: CGFloat { TabChrome.windowSafeTop }

    var body: some View {
        GeometryReader { _ in
            if let message = shown { pill(message) }
        }
        .ignoresSafeArea(edges: .top)
        .onChange(of: toast.currentToast) { _, now in
            if let now {
                shown = now
                open = false
                withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) { open = true }
            } else {
                withAnimation(.spring(response: 0.3, dampingFraction: 1)) { open = false }
                let leaving = shown?.id
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(0.32))
                    if toast.currentToast == nil, shown?.id == leaving { shown = nil }
                }
            }
        }
    }

    /// Every notice the same way: a glass pill of its own just under the status bar, the
    /// cover or symbol on its left, the words beside it, an action on its right. It drops in
    /// from above and goes back up, and a swipe up sends it off early.
    private func pill(_ message: ToastManager.ToastMessage) -> some View {
        HStack(alignment: .center, spacing: 12) {
            thumbnail(message)
            VStack(alignment: .leading, spacing: 1) {
                if let title = message.title {
                    Group {
                        Text(message.text).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.65))
                        Text(title).font(.subheadline.weight(.semibold))
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                } else {
                    // Wraps rather than shrinks: shrunk wrapped text loses its leading edge.
                    Text(message.text).font(.subheadline.weight(.semibold)).lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 0)
            if let action = message.action {
                Button {
                    action.handler()
                    toast.dismiss()
                } label: {
                    Text(action.title)
                        .font(.subheadline.bold())
                        .padding(.horizontal, 14)
                        .frame(minHeight: 34)
                        .background(.white.opacity(0.16), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(.white)
        // The cover stands off the pill's round end, as on the mini player: hugging it, its
        // tighter corner clashed with the curve beside it.
        .padding(.leading, 14)
        .padding(.trailing, 18)
        .padding(.vertical, 9)
        .auraGlass(in: Capsule())
        .environment(\.colorScheme, .dark)
        .shadow(color: .black.opacity(0.3), radius: 16, y: 8)
        .padding(.horizontal, 16)
        .padding(.top, safeTop + 4)
        .offset(y: open ? 0 : -(safeTop + 90))
        .opacity(open ? 1 : 0)
        .gesture(DragGesture(minimumDistance: 8).onEnded { if $0.translation.height < 0 { toast.dismiss() } })
        .accessibilityElement(children: .combine)
    }

    /// The song's cover, or the notice's symbol on a tile the same size.
    @ViewBuilder
    private func thumbnail(_ message: ToastManager.ToastMessage) -> some View {
        if let coverArt = message.coverArt {
            CoverArtImage(coverArt: coverArt, size: 36, cornerRadius: 8)
        } else {
            icon(message)
                .font(.body.weight(.semibold))
                .frame(width: 36, height: 36)
                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func icon(_ message: ToastManager.ToastMessage) -> some View {
        Image(systemName: message.icon)
            .font(.subheadline.weight(.semibold))
            // A problem reads as one at a glance; all else stays white.
            .foregroundStyle(message.icon.hasPrefix("exclamationmark") ? Color.orange : .white)
    }
}

#else
struct ToastOverlay: View {
    @State private var toast = ToastManager.shared

    var body: some View {
        if let message = toast.currentToast {
            VStack {
                HStack(spacing: 8) {
                    Image(systemName: message.icon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(message.text)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    if let action = message.action {
                        Button {
                            action.handler()
                            toast.dismiss()
                        } label: {
                            Text(action.title)
                                .font(.subheadline.bold())
                                .foregroundStyle(.primary)
                                .padding(.leading, 6)
                                .frame(minHeight: 32)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
                .padding(.top, 8)

                Spacer()
            }
            .transition(.move(edge: .top).combined(with: .opacity))
            .allowsHitTesting(message.action != nil)
        }
    }
}
#endif
