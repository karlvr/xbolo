import SwiftUI

/// Bottom message ticker matching the original Bolo scrolling message bar.
struct MessageTickerView: View {
    @ObservedObject var gameState: BoloGameState

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(gameState.messages) { msg in
                        Text(msg.text)
                            .foregroundColor(msg.color)
                            .font(.system(size: 12, design: .monospaced))
                            .id(msg.id)

                        // Separator between messages
                        Text("  \u{2022}  ")
                            .foregroundColor(.gray)
                            .font(.system(size: 12, design: .monospaced))
                    }
                }
                .padding(.horizontal, 8)
            }
            .onChange(of: gameState.messages.count) { _ in
                // Auto-scroll to newest message
                if let last = gameState.messages.last {
                    withAnimation(.easeOut(duration: 0.3)) {
                        proxy.scrollTo(last.id, anchor: .trailing)
                    }
                }
            }
        }
        .frame(height: 22)
        .background(Color(white: 0.1))
    }
}
