import SwiftUI

/// 2台モードの再生側の画面（spec 4.9）。
///
/// 操作は録音側が行うので、この画面に測定の操作はない。いまの状態と、
/// 本体の音量が最大かどうかだけを出す。
struct PlayerView: View {
  /// 再生側の進行。
  @State var model: PlayerModel
  /// 画面を閉じるときに呼ぶ。
  let onExit: () -> Void

  var body: some View {
    NavigationStack {
      Form {
        Section {
          statusRow
        } header: {
          Text("状態")
        } footer: {
          Text(footerText)
        }

        if model.systemVolume < 0.999 {
          Section {
            Label(
              "本体の音量を最大にしてください。音量が小さいと正しく測れません。",
              systemImage: "speaker.wave.3"
            )
            .foregroundStyle(.orange)
            .font(.footnote)
          }
        }

        Section {
          if let recorder = model.recorder {
            LabeledContent("つないだ相手", value: recorder.displayName)
          }
          LabeledContent("鳴らした回数", value: "\(model.playCount) 回")
        } header: {
          Text("記録")
        } footer: {
          Text("この端末は音を鳴らすだけです。録音も保存も送信もしません。")
        }

        Section {
          Button("やめる", role: .destructive) {
            Task {
              await model.stop()
              onExit()
            }
          }
        }
      }
      .navigationTitle("2台目（再生側）")
      .navigationBarTitleDisplayMode(.inline)
    }
    .task { await model.start() }
  }

  @ViewBuilder
  private var statusRow: some View {
    switch model.stage {
    case .waiting:
      HStack {
        ProgressView()
        Text("1台目からの接続を待っています").padding(.leading, 8)
      }
    case .connected:
      Label("つながりました。1台目の操作を待っています。", systemImage: "checkmark.circle")
        .foregroundStyle(.green)
    case .preparing:
      HStack {
        ProgressView()
        Text("測定の準備をしています").padding(.leading, 8)
      }
    case .playing:
      Label("音を鳴らしています。動かさないでください。", systemImage: "speaker.wave.3.fill")
        .foregroundStyle(.blue)
    case .disconnected:
      Label("接続が切れました。1台目でつなぎ直してください。", systemImage: "wifi.slash")
        .foregroundStyle(.orange)
    case .failed(let message):
      Label(message, systemImage: "exclamationmark.triangle")
        .foregroundStyle(.red)
    }
  }

  private var footerText: String {
    switch model.stage {
    case .waiting:
      "1台目（録音側）の「2台の接続」の画面で、この端末を選んでください。"
    case .playing:
      "測定中は話さず、端末に触れないでください。"
    default:
      "この端末は置いたままにしてください。"
    }
  }
}
