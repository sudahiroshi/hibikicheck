"""
    ReverbMeterTools

保育施設 残響時間測定アプリの検証用プログラム（spec 15.6）。

- 合成データ生成：既知の残響時間の部屋を作り、アプリと同じ再生系列に通した録音を出す。
- 独立検証：アプリが書き出した検証データ（spec 15.3）を読み、`rec.wav` から
  **アプリとは別の実装で**逆畳み込みと残響時間を計算して比べる。

本番の Swift 実装とはコードを共有しない（spec 16.1）。
"""
module ReverbMeterTools

include("dsp.jl")
include("excitation.jl")
include("room.jl")
include("waveio.jl")
include("analysis.jl")
include("bundle.jl")
include("compare.jl")
include("report.jl")

export SignalParameters, AnalysisSettings, SyntheticRoom, ComparisonCriteria, ComparisonRow
export sweep, inverse_filter, sequence, sweep_start_indices, decay_time_constant
export impulse_response, record
export read_wave, read_mono, write_wave
export analyze, analyze_band, decay_curve, reverberation_time, is_excited, band_edges
export load_bundle, signal_parameters, analysis_settings, app_values, app_decay_curve
export compare_bundle, write_report, markdown_table, csv_table
export truth_passes, row_passes, app_vs_julia_pct, vs_truth_pct, relative_difference_pct
export linear_convolution, next_power_of_two

end
