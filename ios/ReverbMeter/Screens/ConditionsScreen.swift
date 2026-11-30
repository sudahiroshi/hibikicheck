import AcousticsCore
import SwiftUI

/// 6.5 測定条件（spec 6.5）。
struct ConditionsScreen: View {
  /// 測定の進行。
  @Bindable var model: MeasurementFlowModel

  @State private var temperatureText = ""
  @State private var humidityText = ""
  @State private var isConnectingPeer = false

  var body: some View {
    Form {
      Section {
        LabeledContent("温度") {
          HStack {
            TextField("不明", text: $temperatureText)
              .keyboardType(.numbersAndPunctuation)
              .multilineTextAlignment(.trailing)
            Text("℃")
          }
        }
        LabeledContent("湿度") {
          HStack {
            TextField("不明", text: $humidityText)
              .keyboardType(.numberPad)
              .multilineTextAlignment(.trailing)
            Text("%")
          }
        }
      } header: {
        Text("温度と湿度")
      } footer: {
        Text("わからない場合は空欄のままにしてください。")
      }

      Section {
        Picker("iPhone の台数", selection: $model.session.conditions.mode) {
          Text("1台").tag(MeasurementMode.single)
          Text("2台").tag(MeasurementMode.dual)
        }
        .pickerStyle(.segmented)
      } header: {
        Text("測定モード")
      } footer: {
        Text(recommendationText)
      }

      if model.session.conditions.mode == .dual {
        Section {
          if model.isPeerConnected, let peer = model.peerSession?.connectedPeer {
            Label("\(peer.displayName) につながっています", systemImage: "checkmark.circle")
              .foregroundStyle(.green)
          }
          Button(model.isPeerConnected ? "接続を確認する" : "2台目に接続する") {
            isConnectingPeer = true
          }
        } header: {
          Text("2台の接続")
        } footer: {
          Text("2台目でアプリを開き、「2台目（再生側）として参加する」を選んでから接続します。")
        }
      }

      Section {
        Picker("設置方法", selection: $model.session.conditions.defaultMounting) {
          Text("三脚").tag(MountingMethod.tripod)
          Text("椅子や机の上").tag(MountingMethod.furniture)
          Text("手持ち").tag(MountingMethod.handheld)
        }
      } header: {
        Text("設置方法の初期値")
      } footer: {
        Text("三脚があれば三脚が最も正確です。位置ごとに変更できます。")
      }
    }
    .onAppear {
      temperatureText =
        model.session.conditions.temperatureC.map { String(format: "%.1f", $0) } ?? ""
      humidityText = model.session.conditions.humidityPct.map { String(format: "%.0f", $0) } ?? ""
    }
    .onChange(of: temperatureText) { _, value in
      model.session.conditions.temperatureC = Double(value.trimmed)
    }
    .onChange(of: humidityText) { _, value in
      model.session.conditions.humidityPct = Double(value.trimmed)
    }
    .onChange(of: model.session.conditions.mode) { _, mode in
      // 1台モードに戻したら接続を終える（spec 4.9）。
      if mode == .single { Task { await model.stopPeerSession() } }
    }
    .sheet(isPresented: $isConnectingPeer) {
      PeerConnectView(model: model) { isConnectingPeer = false }
    }
  }

  /// 推奨モードの案内（spec 4.3）。選択は利用者に任せる。
  private var recommendationText: String {
    let volume = model.session.room.volumeM3
    let threshold = model.parameters.modeDualVolumeM3
    let recommended = model.session.conditions.modeRecommended
    let base = String(
      format: "この部屋の容積は約 %.0f m³ です（2台を勧める目安は %.0f m³ 以上）。", volume, threshold)
    return base + (recommended == .dual ? "\n2台での測定を勧めます。" : "\n1台で測定できます。")
  }
}
