import SwiftUI

/// The bar at the bottom of the game window: the recent messages, and a field
/// to send a message to all players, to your allies, or to players nearby.
///
/// In compact mode the bar shows one line until the player starts a message.
/// After the player sends a message or presses Escape, the map gets the
/// keyboard again.
struct MessageBar: View {
    let controller: GSXBoloController
    @ObservedObject var model: BoloMainViewModel
    let gameState: BoloGameState
    /// True when the bar offers the Players list, because the status column
    /// does not show it.
    let showsPlayersButton: Bool

    @State private var draft = ""
    @FocusState private var fieldIsFocused: Bool

    private var showsField: Bool {
        !model.compactMessageBar || model.isComposingMessage
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                MessageTicker(gameState: gameState)
                if !showsField {
                    Button {
                        model.isComposingMessage = true
                    } label: {
                        Label("Message", systemImage: "bubble.left")
                    }
                    .help("Write a message (Return)")
                    playersButton
                }
            }
            .frame(height: 18)

            if showsField {
                HStack(spacing: 8) {
                    Picker("Send to", selection: targetBinding) {
                        ForEach(MessageTarget.allCases) { target in
                            Text(target.title).tag(target)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()

                    TextField(model.messageTarget.placeholder, text: $draft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: 7).fill(GraphiteTheme.field))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(GraphiteTheme.ring, lineWidth: 1))
                        .focused($fieldIsFocused)
                        .onSubmit(send)
                        .onExitCommand(perform: endMessage)

                    playersButton
                }
                .frame(height: 28)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GraphiteTheme.bar)
        .overlay(alignment: .top) {
            Rectangle().fill(GraphiteTheme.barEdge).frame(height: 1)
        }
        .onChange(of: model.isComposingMessage) { isComposing in
            if isComposing {
                // The field appears in the next update, so focus it after that.
                DispatchQueue.main.async { fieldIsFocused = true }
            }
        }
        .onChange(of: fieldIsFocused) { isFocused in
            // A click in the field starts a message, and a click in the map
            // ends it.
            model.isComposingMessage = isFocused
        }
    }

    @ViewBuilder
    private var playersButton: some View {
        if showsPlayersButton {
            PlayersButton(gameState: gameState, controller: controller)
        }
    }

    private var targetBinding: Binding<MessageTarget> {
        Binding(
            get: { model.messageTarget },
            set: { controller.messageTarget = $0.rawValue }
        )
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            controller.sendChatMessage(text)
        }
        draft = ""
        endMessage()
    }

    private func endMessage() {
        model.isComposingMessage = false
        fieldIsFocused = false
        controller.focusMap()
    }
}

/// A button that shows the number of players and opens the Players list in a
/// popover.
private struct PlayersButton: View {
    @ObservedObject var gameState: BoloGameState
    let controller: GSXBoloController

    @State private var showsPopover = false

    var body: some View {
        Button {
            showsPopover.toggle()
        } label: {
            Label("Players \(gameState.players.count)", systemImage: "person.2")
        }
        .popover(isPresented: $showsPopover, arrowEdge: .top) {
            PlayersCard(gameState: gameState, controller: controller)
                .frame(width: 280, height: 240)
                .padding(8)
        }
    }
}

/// One line of the recent messages, newest on the right. Older messages are
/// dimmer.
private struct MessageTicker: View {
    @ObservedObject var gameState: BoloGameState

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 18) {
                    ForEach(gameState.messages) { message in
                        HStack(spacing: 6) {
                            Circle()
                                .fill(message.color)
                                .frame(width: 6, height: 6)
                            Text(message.text)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(message.color)
                        }
                        .opacity(message.id == gameState.messages.last?.id ? 1 : 0.7)
                        .id(message.id)
                    }
                }
            }
            .onChange(of: gameState.messages.count) { _ in
                if let last = gameState.messages.last {
                    withAnimation(.easeOut(duration: 0.3)) {
                        proxy.scrollTo(last.id, anchor: .trailing)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
