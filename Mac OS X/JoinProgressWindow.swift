import SwiftUI

// MARK: - Join Progress Window

struct JoinProgressView: View {
    @ObservedObject var model: JoinProgressModel

    var body: some View {
        VStack(spacing: 16) {
            Text(model.statusText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(1)

            if model.isIndeterminate {
                ProgressView()
                    .progressViewStyle(.linear)
            } else {
                ProgressView(value: model.progress, total: 1.0)
                    .progressViewStyle(.linear)
            }

            HStack {
                Spacer()
                Button("Cancel") {
                    model.cancelAction?()
                }
            }
        }
        .padding(20)
        .frame(width: 300)
    }
}

// MARK: - JoinProgressModel

class JoinProgressModel: ObservableObject {
    @Published var statusText: String = ""
    @Published var isIndeterminate: Bool = true
    @Published var progress: Double = 0.0

    var cancelAction: (() -> Void)?
}
