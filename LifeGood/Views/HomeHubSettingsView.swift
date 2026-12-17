import SwiftUI

// MARK: - 設定頁「家庭中樞」（v25.690）
//
// 入口：設定 → 進階設定 → 家庭中樞（SettingsView 的 advancedExtraSections 只加那一塊）。
// 傳送、什麼時候送都在 HomeHubSync；這裡只有填網址、金鑰、看狀態。
// 金鑰存進鑰匙圈之後不再顯示：欄位空白就是沿用已經存的。

struct HomeHubSettingsSection: View {
    @ObservedObject private var hub = HomeHubSync.shared
    @State private var address = ""
    @State private var key = ""

    var body: some View {
        Section {
            status
            TextField("macmini.xxxx.ts.net", text: $address)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            SecureField(hub.hasKey ? "金鑰（已儲存，要換才填）" : "金鑰（API_KEY）", text: $key)
            Button {
                Task {
                    await hub.connect(address: address, key: key)
                    if hub.isEnabled { key = "" }
                }
            } label: {
                Label(hub.isEnabled ? "儲存並重新測試" : "儲存並測試", systemImage: "checkmark.circle")
            }
            .disabled(hub.isSending || address.isEmpty)
            if hub.isEnabled {
                Button {
                    Task { await hub.sendNow() }
                } label: {
                    Label("現在送一次", systemImage: "arrow.up.circle")
                }
                .disabled(hub.isSending)
                Button(role: .destructive) {
                    hub.disconnect()
                } label: {
                    Label("停止自動送", systemImage: "xmark.circle")
                }
            }
        } header: {
            Text("家庭中樞")
        } footer: {
            Text("把全部資料（記帳、理財、家庭、職涯、旅遊、健康）自動送到你自己架的家庭中樞，不經過別的伺服器。照片不會送；完整卡號、帳號只有密文。只在主要那支手機打開就好，手機要連著 Tailscale。")
        }
        .onAppear {
            if address.isEmpty { address = hub.address }
        }
    }

    private var status: some View {
        HStack(alignment: .firstTextBaseline) {
            Label(statusTitle, systemImage: statusIcon)
                .foregroundStyle(statusColor)
            Spacer()
            if hub.isSending {
                ProgressView()
            } else if let error = hub.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.trailing)
            } else if let date = hub.lastSent {
                Text(date.formatted(date: .numeric, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var statusTitle: String {
        if hub.isSending { return "傳送中" }
        if hub.lastError != nil { return "沒有送成" }
        if !hub.isEnabled { return "還沒連結" }
        return hub.lastSent == nil ? "已連結" : "上次送出"
    }

    private var statusIcon: String {
        if hub.lastError != nil { return "exclamationmark.triangle.fill" }
        return hub.isEnabled ? "checkmark.circle.fill" : "circle.dashed"
    }

    private var statusColor: Color {
        if hub.lastError != nil { return .red }
        return hub.isEnabled ? .green : .secondary
    }
}
