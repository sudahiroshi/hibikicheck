import SwiftUI

/// 起動直後の画面（spec 6.0、8.2）。
///
/// 新しい測定を始めるか、未完了のセッションの続きから再開するかを選ぶ。
struct RootView: View {
  @State var model: AppModel

  /// 設定の取得元を指定して作る。
  init(configProvider: any ConfigProvider) {
    _model = State(initialValue: AppModel(configProvider: configProvider))
  }

  var body: some View {
    Group {
      if let player = model.player {
        PlayerView(model: player) { model.exitPlayer() }
      } else if let flow = model.flow {
        MeasurementFlowView(model: flow) {
          Task { await model.exitFlow() }
        } onMeasureAnotherRoom: {
          model.startAnotherRoom(from: flow.session)
        }
      } else {
        startScreen
      }
    }
    .task { await model.load() }
  }

  private var startScreen: some View {
    NavigationStack {
      List {
        Section {
          Text("保育施設 残響時間測定")
            .font(.title3.bold())
          Text("部屋の響きを測り、研究者へ送ります。")
            .font(.footnote)
            .foregroundStyle(.secondary)
        }

        if model.requiresUpdate {
          Section {
            Label("新しいバージョンがあります。更新してください。", systemImage: "arrow.up.circle")
              .foregroundStyle(.orange)
          } footer: {
            Text("このまま測定もできますが、研究者が求める版より古いバージョンです。")
          }
        }

        if let unfinished = model.unfinished {
          Section {
            Button("続きから再開する") { model.resume() }
            Button("破棄する", role: .destructive) {
              Task { await model.discardUnfinished() }
            }
          } header: {
            Text("途中のデータがあります")
          } footer: {
            Text(
              "\(unfinished.session.facility.name.isEmpty ? "施設名なし" : unfinished.session.facility.name)"
                + " / \(unfinished.progress.step.title)（\(unfinished.progress.step.progressText)）")
          }
        }

        Section {
          Button("測定を始める") { model.start(practice: false) }
            .disabled(model.config == nil)
          Button("練習モードで試す") { model.start(practice: true) }
            .disabled(model.config == nil)
        } footer: {
          Text("練習モードではデータを保存も送信もしません。")
        }

        Section {
          Button("2台目（再生側）として参加する") {
            Task { await model.startPlayer() }
          }
        } footer: {
          Text("2台で測るとき、音を鳴らす側の端末でこちらを選びます。")
        }

        if let config = model.config {
          Section {
            NavigationLink("測定履歴") { HistoryScreen(model: model) }
            if let deletionModel = model.deletionRequestModel,
              let center = model.deletionCenter
            {
              NavigationLink("削除依頼") {
                DeletionRequestScreen(model: deletionModel, center: center)
              }
            }
            NavigationLink("ヘルプ・問い合わせ") { HelpScreen(config: config) }
            if let url = config.privacyPolicyURL {
              Link("プライバシーポリシー", destination: url)
            }
            NavigationLink("アプリ情報") { AppInfoScreen(config: config) }
          } header: {
            Text("メニュー")
          }

          #if DEV_TOOLS
            Section {
              NavigationLink("開発者メニュー") {
                DeveloperMenuView(factory: DeveloperToolsFactory(config: config))
              }
            } footer: {
              Text("このビルドは開発者向けです（DEV_TOOLS 有効）。")
            }
          #endif
        } else {
          ProgressView()
        }

        if let errorMessage = model.errorMessage {
          Section {
            Text(errorMessage).foregroundStyle(.red).font(.footnote)
          }
        }
      }
      .navigationTitle("ReverbMeter")
    }
  }
}

#Preview {
  RootView(configProvider: RemoteConfigProvider(url: nil))
}
