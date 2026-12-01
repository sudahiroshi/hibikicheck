import SwiftUI

/// 測定履歴（spec 6.14）。
///
/// この端末で測ったセッションの一覧。送信が終わって音声が消えたあとも、
/// 概要は削除依頼のために残る（spec 8.1）。
struct HistoryScreen: View {
  /// アプリ全体の状態。
  let model: AppModel

  var body: some View {
    List {
      if model.summaries.isEmpty {
        Text("まだ測定していません。").foregroundStyle(.secondary)
      }
      ForEach(model.summaries) { summary in
        row(summary)
      }
    }
    .navigationTitle("測定履歴")
    .task { await model.refreshSummaries() }
  }

  private func row(_ summary: SessionSummary) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text(summary.roomName.isEmpty ? "部屋名なし" : summary.roomName)
          .font(.headline)
        if summary.isPractice {
          Text("練習").font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
        Text(stateText(for: summary))
          .font(.caption)
          .foregroundStyle(stateColor(for: summary))
      }
      Text(summary.facilityName.isEmpty ? "施設名なし" : summary.facilityName)
        .font(.subheadline)
        .foregroundStyle(.secondary)
      if let record = deletionRecord(for: summary) {
        // 依頼を出した測定は、対応が済んでも履歴に残る（spec 8.1）。
        Text("削除依頼：\(record.statusText)")
          .font(.caption)
          .foregroundStyle(record.state == .handled ? .green : .orange)
      }
      HStack {
        Text(summary.measuredAt.formatted(date: .numeric, time: .shortened))
        Spacer()
        Text(t20Text(for: summary))
      }
      .font(.caption)
      .foregroundStyle(.secondary)
    }
    .padding(.vertical, 2)
  }

  /// 送信状態（spec 6.13 の 3 つの状態）。
  private func stateText(for summary: SessionSummary) -> String {
    guard !summary.isPractice else { return "送信しません" }
    let progress = model.uploadCenter?.progress[summary.sessionID]
    if progress?.failureMessage != nil { return "送信できません" }
    return switch progress?.state ?? summary.uploadState {
    case .uploading: "送信中"
    case .completed: "送信済み"
    case .pending: "未送信"
    }
  }

  private func stateColor(for summary: SessionSummary) -> Color {
    switch stateText(for: summary) {
    case "送信済み": .green
    case "送信できません": .red
    default: .secondary
    }
  }

  /// このセッションにかかっている削除依頼（spec 11）。
  private func deletionRecord(for summary: SessionSummary) -> DeletionRecord? {
    model.deletionCenter?.record(
      forSession: summary.sessionID, participationCode: summary.participationCode)
  }

  /// 中音域平均の T20（spec 5.6）。
  private func t20Text(for summary: SessionSummary) -> String {
    guard let value = summary.midFrequencyT20S else { return "結果なし" }
    return String(format: "T20 %.2f s", value)
  }
}
