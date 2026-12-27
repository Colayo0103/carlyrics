import SwiftUI

@main
struct CarLyricsApp: App {
    @StateObject private var session = LyricsSession()

    init() { UserDefaults.standard.register(defaults: SettingKey.defaults) }

    var body: some Scene {
        WindowGroup { MainView().environmentObject(session) }
    }
}

struct MainView: View {
    @EnvironmentObject private var session: LyricsSession
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if let text = session.lyrics?.unsyncedText {
                    Text(session.display.song).foregroundStyle(.secondary)
                    Text("這首歌沒有同步歌詞，請自行滑動").font(.caption).foregroundStyle(.secondary)
                    ScrollView {
                        Text(text).font(.title3).lineSpacing(8).frame(maxWidth: .infinity)
                    }
                    .id(text) // start a new song at the top
                } else {
                    Spacer()
                    Text(session.display.song).foregroundStyle(.secondary)
                    Text(session.display.current).font(.largeTitle.bold())
                    Text(session.display.next).font(.title3).foregroundStyle(.secondary)
                    Spacer()
                }
                if let error = session.lastError {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }
                Stepper("歌詞提早 \(session.nudge, specifier: "%.1f") 秒",
                        value: $session.nudge, in: -20...20, step: 0.5)
                HStack {
                    Button(session.isRunning ? "停止" : "開始") {
                        Task {
                            if session.isRunning { await session.stop() } else { await session.start() }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    Button("重新辨識") { session.resync() }
                        .buttonStyle(.bordered)
                        .disabled(!session.isRunning)
                }
                .controlSize(.large)
                Text("今天已辨識 \(session.requestsToday) 次").font(.caption).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding()
            .navigationTitle("車上歌詞")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("設定", systemImage: "gear") { showSettings = true } }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SettingKey.provider) private var provider = Provider.acrCloud
    @AppStorage(SettingKey.acrHost) private var acrHost = ""
    @AppStorage(SettingKey.acrKey) private var acrKey = ""
    @AppStorage(SettingKey.recheckSeconds) private var recheckSeconds = 120.0
    @AppStorage(SettingKey.dailyLimit) private var dailyLimit = 90
    @AppStorage(SettingKey.builtInMic) private var builtInMic = true
    @State private var acrSecret = Secret.acrSecret.load()
    @State private var audDToken = Secret.audDToken.load()

    var body: some View {
        NavigationStack {
            Form {
                Section("辨識服務") {
                    Picker("服務", selection: $provider) {
                        ForEach(Provider.allCases) { Text($0.rawValue).tag($0) }
                    }
                    if provider == .acrCloud {
                        TextField("Host", text: $acrHost)
                        TextField("Access Key", text: $acrKey)
                        SecureField("Access Secret", text: $acrSecret)
                    } else {
                        SecureField("API Token", text: $audDToken)
                    }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                Section {
                    Picker("定時重新辨識", selection: $recheckSeconds) {
                        Text("關閉").tag(0.0)
                        Text("每 1 分鐘").tag(60.0)
                        Text("每 2 分鐘").tag(120.0)
                    }
                    Stepper("每天最多 \(dailyLimit) 次", value: $dailyLimit, in: 10...500, step: 10)
                    Toggle("使用 iPhone 的麥克風", isOn: $builtInMic)
                } footer: {
                    Text("更改後，請停止再重新開始。辨識時會把約 10 秒的錄音傳給上面選的服務。")
                }
            }
            .navigationTitle("設定")
            .toolbar {
                Button("完成") {
                    Secret.acrSecret.save(acrSecret.trimmingCharacters(in: .whitespacesAndNewlines))
                    Secret.audDToken.save(audDToken.trimmingCharacters(in: .whitespacesAndNewlines))
                    dismiss()
                }
            }
            .interactiveDismissDisabled()
        }
    }
}
