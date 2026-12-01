import SwiftUI

/// 6.2 同意の確認と参加コード（spec 6.2）。
///
/// 参加コードはサーバーで照合する（spec 9.3 の `verifyCode`）。
/// オフラインなど照合できない場合は形式チェックだけで進み、アップロード時に照合される。
struct ConsentScreen: View {
  /// 測定の進行。
  @Bindable var model: MeasurementFlowModel

  var body: some View {
    Form {
      Section("確認") {
        Toggle(model.texts.consentFacility, isOn: $model.facilityApproved)
        Toggle(model.texts.consentDataHandling, isOn: $model.dataHandlingUnderstood)
      }
      Section {
        TextField("参加コード", text: $model.session.participationCode)
          .textInputAutocapitalization(.characters)
          .autocorrectionDisabled()
          .onSubmit { Task { await model.verifyParticipationCode() } }
        if !model.session.participationCode.trimmed.isEmpty, !isCodeValid {
          Text(formatGuidance)
            .font(.footnote)
            .foregroundStyle(.red)
        }
        verificationRow
      } header: {
        Text("参加コード")
      } footer: {
        Text(model.texts.participationCodeGuidance + "\n" + formatGuidance)
      }
    }
    // 入力が止まったところで照合する。1 文字ごとに送らないようにするため。
    .task(id: model.session.participationCode) {
      guard isCodeValid else { return }
      try? await Task.sleep(for: .milliseconds(600))
      guard !Task.isCancelled else { return }
      await model.verifyParticipationCode()
    }
  }

  @ViewBuilder
  private var verificationRow: some View {
    if model.isVerifyingCode {
      HStack(spacing: 8) {
        ProgressView()
        Text("確認しています…").font(.footnote).foregroundStyle(.secondary)
      }
    } else if model.isCodeRejected {
      Label("このコードは登録されていません。研究者にご確認ください。", systemImage: "xmark.circle")
        .font(.footnote)
        .foregroundStyle(.red)
    } else if let name = model.verifiedFacilityName, !name.isEmpty {
      Label(name, systemImage: "checkmark.circle")
        .font(.footnote)
        .foregroundStyle(.green)
    }
  }

  private var isCodeValid: Bool {
    model.parameters.participationCode.isValidFormat(model.session.participationCode)
  }

  private var formatGuidance: String {
    let rules = model.parameters.participationCode
    return "英数字 \(rules.minimumLength)〜\(rules.maximumLength) 文字です。"
  }
}
