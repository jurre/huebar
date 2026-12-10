import SwiftUI

struct BridgeConnectionErrorView: View {
    @Bindable var bridge: BridgeConnection

    private var message: String? {
        if let error = bridge.client.lastError { return error }
        if case .error(let error) = bridge.status { return error }
        return nil
    }

    var body: some View {
        if let message {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(message)
                    Text(bridge.status == .connecting ? "Reconnecting..." : "Retrying automatically.")
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button("Retry") {
                    Task { await bridge.connect() }
                }
                .buttonStyle(.borderless)
                .disabled(bridge.status == .connecting)
                .accessibilityLabel("Retry connection to \(bridge.name)")
            }
            .font(.caption)
            .padding(.horizontal)
            .padding(.vertical, 8)
            .accessibilityElement(children: .contain)
        }
    }
}
