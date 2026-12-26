import SwiftUI

// MARK: - 設定頁「家庭中樞」（v25.690）
//
// 入口：設定 → 進階設定 → 家庭中樞（SettingsView 的 advancedExtraSections 只加那一塊）。
// 傳送、什麼時候送都在 HomeHubSync；這裡只有填網址、金鑰、看狀態。
// 金鑰存進鑰匙圈之後不再顯示：欄位空白就是沿用已經存的。
// [v25.694 D36] 連結好之後多一個開關「允許中樞寫回」（預設關）、〔現在收一次〕、最近 5 筆結果；收信、寫入都在 HomeHubSync。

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
                // [v25.694] 中樞寫回
                Toggle(isOn: $hub.writeBackSwitch) {
                    Label("允許中樞寫回", systemImage: "tray.and.arrow.down")
                }
                if hub.writeBack {
                    receiveRow
                    Button {
                        Task { await hub.receiveNow() }
                    } label: {
                        Label("現在收一次", systemImage: "arrow.down.circle")
                    }
                    .disabled(hub.isReceiving)
                    ForEach(Array(hub.inboxRecords.prefix(5))) { r in
                        recordRow(r)
                    }
                }
                Button(role: .destructive) {
                    hub.disconnect()
                } label: {
                    Label("停止自動送", systemImage: "xmark.circle")
                }
            }
        } header: {
            Text("家庭中樞")
        } footer: {
            Text(footerText)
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

    private var footerText: String {
        var text = "把全部資料（記帳、理財、家庭、職涯、旅遊、健康）自動送到你自己架的家庭中樞，不經過別的伺服器。照片不會送；完整卡號、帳號只有密文。只在主要那支手機打開就好，手機要連著 Tailscale。"
        if hub.isEnabled {
            // [v25.694] 中樞寫回
            // [v25.695 G19] 多收部屬的班別、請假；[v25.696 H13、H14] 多收記一筆支出、收入
            text += "\n打開「允許中樞寫回」後，家裡 HUD 上加的家庭待辦、行李和打勾、部屬的班別和請假，還有記的支出、收入，會在打開 LifeGood 時寫進來；也收部屬任務、警報回報、PM、會議決議、卡費已繳、水電瓦斯帳單、家人的事、身高體重、名片和旅遊。只收這幾種，不會改已經記的帳、不會刪資料。沒打開 App 時，系統大約每小時會幫你收一次，不保證準時。"
        }
        return text
    }

    // MARK: [v25.694] 中樞寫回

    /// 收信中／等 iCloud／沒有收成的原因／上次看信箱的時間
    private var receiveRow: some View {
        HStack(alignment: .firstTextBaseline) {
            Label(receiveTitle, systemImage: receiveIcon)
                .foregroundStyle(receiveColor)
            Spacer()
            if hub.isReceiving {
                ProgressView()
            } else if let text = hub.receiveStatus {
                Text(text)
                    .font(.caption)
                    .foregroundStyle(receiveColor)
                    .multilineTextAlignment(.trailing)
            } else if let date = hub.lastChecked {
                Text("看過信箱 " + date.formatted(date: .omitted, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var receiveTitle: String {
        if hub.isReceiving { return "收信中" }
        return hub.receiveFailed ? "沒有收成" : "寫回開著"
    }

    private var receiveIcon: String {
        hub.receiveFailed ? "exclamationmark.triangle.fill" : "tray.full"
    }

    private var receiveColor: Color {
        hub.receiveFailed ? .red : .secondary
    }

    /// 最近處理過的一封：寫了什麼、結果、誰按的、什麼時候、原因
    private func recordRow(_ r: HomeHubInboxRecord) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(r.summary)
                    .font(.subheadline)
                    .lineLimit(2)
                Spacer(minLength: 8)
                Text(r.result.label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(resultColor(r.result))
            }
            Text(recordDetail(r))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func recordDetail(_ r: HomeHubInboxRecord) -> String {
        var parts: [String] = []
        if !r.who.isEmpty { parts.append(r.who) }
        parts.append(r.at.formatted(date: .numeric, time: .shortened))
        if !r.note.isEmpty { parts.append(r.note) }
        if !r.reported { parts.append("還沒回報給中樞") }
        return parts.joined(separator: "・")
    }

    private func resultColor(_ result: HomeHubWriteResult) -> Color {
        switch result {
        case .done:     return .green
        case .already:  return .secondary
        case .gone:     return .orange
        case .rejected: return .red
        }
    }
}
