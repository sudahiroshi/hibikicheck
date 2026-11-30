import SwiftUI

/// 2台の接続（spec 4.9、6.5）。
///
/// 測定条件の画面から出す。近くの再生側を一覧に出し、選んで接続する。
struct PeerConnectView: View {
  /// 測定の進行。
  @Bindable var model: MeasurementFlowModel
  /// 閉じるときに呼ぶ。
  let onClose: () -> Void

  var body: some View {
    NavigationStack {
      Form {
        Section {
          if let peer = model.peerSession?.connectedPeer, model.isPeerConnected {
            Label("\(peer.displayName) につながりました", systemImage: "checkmark.circle")
              .foregroundStyle(.green)
            if let model = peer.model {
              LabeledContent("機種", value: model)
            }
          } else {
            HStack {
              ProgressView()
              Text("近くの2台目を探しています").padding(.leading, 8)
            }
          }
        } header: {
          Text("接続")
        } footer: {
          Text("2台目でアプリを開き、「2台目（再生側）として参加する」を選んでください。")
        }

        if !model.isPeerConnected {
          Section("見つかった端末") {
            let peers = model.peerSession?.peers ?? []
            if peers.isEmpty {
              Text("まだ見つかっていません").foregroundStyle(.secondary)
            }
            ForEach(peers) { peer in
              Button {
                Task { await model.connectPeer(to: peer) }
              } label: {
                VStack(alignment: .leading, spacing: 2) {
                  Text(peer.displayName)
                  if let deviceModel = peer.model {
                    Text(deviceModel).font(.footnote).foregroundStyle(.secondary)
                  }
                }
              }
            }
          }
        }

        if let message = model.peerErrorMessage {
          Section {
            Text(message).foregroundStyle(.red).font(.footnote)
          }
        }
      }
      .navigationTitle("2台の接続")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("閉じる") { onClose() }
        }
      }
    }
    .task { await model.preparePeerSession() }
  }
}
