import Foundation

/// 画面に出す文面（spec 6.1、6.2）。
///
/// 既定値はここに置き、設定 JSON の `texts` で差し替えられる（spec 6.1）。
/// 文面は未決なので（todo.md 段階 3）、確定したら設定を変えるだけで反映できる。
/// アプリは日本語のみ（spec 12）なので、ローカライズの仕組みは使わない。
struct TextCatalog: Equatable, Sendable {
  /// 6.1 測定の目的。
  var overviewPurpose: String
  /// 6.1 測定の流れ。
  var overviewFlow: String
  /// 6.1 所要時間の目安。
  var overviewDuration: String
  /// 6.1 用意するもの。
  var overviewThingsToBring: String
  /// 6.1 データの取り扱い。
  var overviewDataHandling: String
  /// 6.1 起動時の注意書き。
  var overviewNotice: String
  /// 6.2 施設の同意の確認。
  var consentFacility: String
  /// 6.2 データの取り扱いの確認。
  var consentDataHandling: String
  /// 6.2 参加コードの案内。
  var participationCodeGuidance: String
  /// 5.6 結果に添える注記。
  var resultDisclaimer: String

  /// 既定の文面（仮。todo.md 段階 3 で確定する）。
  static let `default` = TextCatalog(
    overviewPurpose: """
      保育室の響き（残響時間）を測り、施設どうしで比べられるデータを集めます。\
      響きが強い部屋では子どもの声が聞き取りにくくなることが知られています。
      """,
    overviewFlow: """
      1. 施設と部屋の情報を入力します。
      2. 部屋を片付け、測定する位置を確認します。
      3. iPhone から音を鳴らし、その響きを録音します。
      4. 結果を表示し、研究者へ送信します。
      """,
    overviewDuration: "準備を除き、1 部屋あたり 10〜20 分程度です。",
    overviewThingsToBring: """
      ・iPhone 1 台（広い部屋では 2 台）
      ・メジャー（部屋の寸法を測ります）
      ・三脚、またはスマートフォンを置ける台（あれば）
      ・温湿度計（あれば）
      """,
    overviewDataHandling: """
      録音するのは測定用の音と、部屋が静かなときの音だけです。写真は撮りません。\
      データは研究者の管理するクラウドへ送られ、研究のためだけに使います。\
      後から削除を依頼できます。
      """,
    overviewNotice: "測定の前に、部屋をできるだけ片付けてください。",
    consentFacility: "施設として測定に同意している（施設長の了承を得ている）",
    consentDataHandling: "データの取り扱いを確認した",
    participationCodeGuidance: "研究者から伝えられた参加コードを入力してください。",
    resultDisclaimer: "この値は端末で計算した参考値です。正式な値は研究者が解析します。")

}

extension TextCatalog: Codable {
  private enum CodingKeys: String, CodingKey {
    case overviewPurpose = "overview_purpose"
    case overviewFlow = "overview_flow"
    case overviewDuration = "overview_duration"
    case overviewThingsToBring = "overview_things_to_bring"
    case overviewDataHandling = "overview_data_handling"
    case overviewNotice = "overview_notice"
    case consentFacility = "consent_facility"
    case consentDataHandling = "consent_data_handling"
    case participationCodeGuidance = "participation_code_guidance"
    case resultDisclaimer = "result_disclaimer"
  }

  /// 指定された文面だけを差し替え、ほかは既定のまま読み込む。
  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let fallback = TextCatalog.default
    func text(_ key: CodingKeys, _ fallback: String) throws -> String {
      try container.decodeIfPresent(String.self, forKey: key) ?? fallback
    }
    self.init(
      overviewPurpose: try text(.overviewPurpose, fallback.overviewPurpose),
      overviewFlow: try text(.overviewFlow, fallback.overviewFlow),
      overviewDuration: try text(.overviewDuration, fallback.overviewDuration),
      overviewThingsToBring: try text(.overviewThingsToBring, fallback.overviewThingsToBring),
      overviewDataHandling: try text(.overviewDataHandling, fallback.overviewDataHandling),
      overviewNotice: try text(.overviewNotice, fallback.overviewNotice),
      consentFacility: try text(.consentFacility, fallback.consentFacility),
      consentDataHandling: try text(.consentDataHandling, fallback.consentDataHandling),
      participationCodeGuidance: try text(
        .participationCodeGuidance, fallback.participationCodeGuidance),
      resultDisclaimer: try text(.resultDisclaimer, fallback.resultDisclaimer))
  }
}
