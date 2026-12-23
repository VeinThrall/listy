import SwiftUI

/// Above whatever page is open while macOS asks for your Mac's password: what it's about and what to press. And if you
/// pressed Deny: what that means, and how to be asked again. Everything else on the page works meanwhile.
struct SignInsNote: View {
    @ObservedObject private var signIns = SignIns.shared
    @EnvironmentObject private var engine: SyncEngine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            switch signIns.state {
            case .asking:
                strip("key.fill", "macOS is asking for your Mac's password",
                      "It lets this version read your sign-ins. Type it there, then Always Allow.") {
                    ProgressView().controlSize(.small)
                }
            case .refused:
                strip("lock.fill", "Listy can't read your sign-ins", "New school tasks wait until it can.") {
                    IconButton(symbol: "arrow.clockwise", name: "Ask again", prominent: true, size: 28) {
                        Task {
                            await signIns.askAgain()
                            await engine.refresh()
                        }
                    }
                }
            case .closed, .open:
                EmptyView()
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.32, dampingFraction: 0.82), value: signIns.state)
    }

    private func strip<End: View>(_ symbol: String, _ title: String, _ detail: String, @ViewBuilder end: () -> End) -> some View {
        HStack(spacing: Space.m) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 34, height: 34)
                .background(Theme.accent.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.s)
            end()
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.s)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.m, style: .continuous).strokeBorder(Theme.hairline))
        .shadow(color: Color.black.opacity(0.08), radius: 8, y: 3)
        .padding(.horizontal, Space.page)
        .padding(.top, Space.s)
        .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.move(edge: .top).combined(with: .opacity))
        .accessibilityElement(children: .combine)
    }
}
