import SwiftUI

/// 削除依頼（spec 11、6.14）。
///
/// 依頼を出すと研究者が確認して対応する。**アプリから直接は消えない**（spec 10.3）。
struct DeletionRequestScreen: View {
  /// 画面の状態と操作。
  @Bindable var model: DeletionRequestModel
  /// 出した依頼の一覧を持つ。
  let center: DeletionCenter

  @State private var isConfirming = false

  var body: some View {
    Form {
      Section {
        Picker("対象", selection: $model.target) {
          ForEach(DeletionRequestModel.Target.allCases) { target in
            Text(target.title).tag(target)
          }
        }
        .pickerStyle(.segmented)
      } footer: {
        Text("削除の依頼を研究者へ送ります。データはその場では消えず、研究者が確認して対応します。")
      }

      switch model.target {
      case .sessions: sessionSelection
      case .facility: facilityConfirmation
      }

      Section("理由（任意）") {
        TextField("差し支えなければお書きください", text: $model.reason, axis: .vertical)
          .lineLimit(2...5)
      }

      Section {
        Button("削除を依頼する") { isConfirming = true }
          .disabled(!model.canSubmit)
      }

      if !center.records.isEmpty { historySection }
      if !model.unsentSessions.isEmpty { unsentSection }
    }
    .navigationTitle("削除依頼")
    .task { await model.load() }
    .confirmationDialog(
      "削除を依頼しますか", isPresented: $isConfirming, titleVisibility: .visible
    ) {
      Button("依頼する", role: .destructive) {
        Task { await model.submit() }
      }
      Button("やめる", role: .cancel) {}
    } message: {
      Text(model.confirmationText)
    }
  }

  // MARK: - 対象の選択

  @ViewBuilder
  private var sessionSelection: some View {
    Section {
      if model.sentSessions.isEmpty {
        Text("送信したデータはまだありません。").foregroundStyle(.secondary)
      }
      ForEach(model.sentSessions) { summary in
        Button {
          model.toggle(summary.sessionID)
        } label: {
          HStack {
            Image(
              systemName: model.selected.contains(summary.sessionID)
                ? "checkmark.circle.fill" : "circle"
            )
            .foregroundStyle(
              model.selected.contains(summary.sessionID) ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 2) {
              Text(summary.roomName.isEmpty ? "部屋名なし" : summary.roomName)
              Text(
                "\(summary.facilityName.isEmpty ? "施設名なし" : summary.facilityName) / "
                  + summary.measuredAt.formatted(date: .numeric, time: .shortened)
              )
              .font(.caption)
              .foregroundStyle(.secondary)
              if let record = model.deletionRecord(for: summary) {
                Text("削除依頼：\(record.statusText)")
                  .font(.caption)
                  .foregroundStyle(.orange)
              }
            }
          }
        }
        .buttonStyle(.plain)
      }
    } header: {
      Text("削除を依頼する測定")
    }
  }

  @ViewBuilder
  private var facilityConfirmation: some View {
    Section {
      if model.availableCodes.count > 1 {
        Picker("参加コード", selection: $model.facilityCode) {
          ForEach(model.availableCodes, id: \.self) { Text($0).tag($0) }
        }
      } else {
        LabeledContent("参加コード", value: model.facilityCode.isEmpty ? "—" : model.facilityCode)
      }
      TextField("参加コードをもう一度入力", text: $model.confirmationCode)
        .textInputAutocapitalization(.characters)
        .autocorrectionDisabled()
    } header: {
      Text("この施設のすべてのデータ")
    } footer: {
      Text(
        "この参加コードで送ったすべてのデータが対象です。"
          + "**ほかの端末で測ったものも含まれます。**"
          + "\n誤って依頼しないよう、参加コードをもう一度入力してください。")
    }
  }

  // MARK: - 出した依頼

  private var historySection: some View {
    Section {
      ForEach(center.records) { record in
        VStack(alignment: .leading, spacing: 2) {
          HStack {
            Text(scopeText(record))
            Spacer()
            Text(record.statusText)
              .font(.caption)
              .foregroundStyle(record.state == .handled ? .green : .secondary)
          }
          Text(record.createdAt.formatted(date: .numeric, time: .shortened))
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
    } header: {
      Text("出した依頼")
    } footer: {
      Text("「対応済み」になると、研究者側のデータが削除されています。")
    }
  }

  private func scopeText(_ record: DeletionRecord) -> String {
    switch record.scope {
    case .facility: "\(record.code) のすべて"
    case .session: "測定 \(record.sessionIDs.count) 件"
    }
  }

  // MARK: - 未送信のデータ

  private var unsentSection: some View {
    Section {
      ForEach(model.unsentSessions) { summary in
        HStack {
          VStack(alignment: .leading, spacing: 2) {
            Text(summary.roomName.isEmpty ? "部屋名なし" : summary.roomName)
            Text(summary.measuredAt.formatted(date: .numeric, time: .shortened))
              .font(.caption)
              .foregroundStyle(.secondary)
          }
          Spacer()
          Button("端末から削除", role: .destructive) {
            Task { await model.discardLocally(summary.sessionID) }
          }
          .font(.footnote)
        }
      }
    } header: {
      Text("まだ送っていないデータ")
    } footer: {
      Text("研究者へ届いていないので、端末から消すだけで済みます。依頼は要りません。")
    }
  }
}
