#if DEV_TOOLS

  import AcousticsCore
  import SwiftUI
  import UniformTypeIdentifiers

  /// ファイル入力モードの画面（spec 15.4）。
  ///
  /// マイクの代わりに WAV ファイルを読み込み、通常と同じ解析を行う。
  /// `/tools` で作った合成データ（既知の残響時間）を実機で確かめるのに使う。
  struct FileInputView: View {
    let factory: DeveloperToolsFactory

    @State private var isPickingFile = false
    @State private var errorMessage: String?
    @State private var viewModel: SingleMeasurementViewModel?
    @State private var mode: MeasurementMode = .dual

    var body: some View {
      Form {
        Section("入力") {
          Picker("モード", selection: $mode) {
            Text("1台モード").tag(MeasurementMode.single)
            Text("2台モード").tag(MeasurementMode.dual)
          }
          Text("切り出し方が変わります。合成データを作ったときのモードに合わせてください。")
            .font(.footnote)
            .foregroundStyle(.secondary)
          Button("WAV ファイルを選ぶ") { isPickingFile = true }
          if let errorMessage {
            Text(errorMessage).foregroundStyle(.red).font(.footnote)
          }
        }

        if let viewModel {
          Section("解析") {
            NavigationLink("解析の画面を開く") {
              SingleMeasurementView(viewModel: viewModel)
            }
          }
        }
      }
      .navigationTitle("ファイル入力モード")
      .navigationBarTitleDisplayMode(.inline)
      .fileImporter(
        isPresented: $isPickingFile,
        allowedContentTypes: [.wav, .audio],
        allowsMultipleSelection: false
      ) { result in
        load(result)
      }
    }

    private func load(_ result: Result<[URL], Error>) {
      errorMessage = nil
      viewModel = nil
      do {
        guard let url = try result.get().first else { return }
        let audioIO = try FileAudioIO(contentsOf: url)
        viewModel = factory.makeMeasurementViewModel(
          title: url.lastPathComponent, mode: mode, audioIO: audioIO)
      } catch {
        errorMessage = "読み込めませんでした。(\(error))"
      }
    }
  }

#endif
