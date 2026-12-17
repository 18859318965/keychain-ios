import SwiftUI

struct ContentView: View {
    @StateObject private var ble = BLEManager()

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text("掉落提醒钥匙扣")
                    .font(.largeTitle.bold())
                Text("BLE 实时掉落提醒 · 双向确认")
                    .font(.subheadline)
                    .foregroundColor(.secondary)

                VStack(alignment: .leading, spacing: 8) {
                    Text("当前状态")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(ble.status)
                        .font(.title3.bold())
                    Text(ble.hint)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.systemBackground))
                .cornerRadius(16)
                .shadow(radius: 2)

                Button("连接钥匙扣并开始监听") {
                    ble.startListening()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                HStack {
                    Button("发送 ACK") {
                        ble.sendAck()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)

                    Button("断开连接") {
                        ble.disconnectUser()
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                }

                Button("打开通知权限设置") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .font(.footnote)
            }
            .padding()
        }
    }
}

@main
struct KeychainAlertApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
