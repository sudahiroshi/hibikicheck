# アプリ・Julia・真値の比較（spec 15.6）。

using Printf

"""
    ComparisonCriteria

合否の基準。

- `app_vs_julia_pct`：同じ録音を解析するので、差は実装の違いだけ（plan 段階 1.5）。
- `vs_truth_pct`：真値との差。
- `enforce_truth`：真値との差を合否に含めるか。雑音で作った合成データは 1 回分の
  実現ごとに減衰曲線がゆらぎ、帯域幅 × 残響時間が小さいほど数 % ずれる（段階 1 の
  調査結果）。そのため `:noise` のデータでは参考値として表示するだけにする。
"""
Base.@kwdef struct ComparisonCriteria
    app_vs_julia_pct::Float64 = 2.0
    vs_truth_pct::Float64 = 3.0
    enforce_truth::Bool = true
end

"""
    compare_bundle(bundle; truth, criteria)

検証データを読み、Julia 側で独立に再計算してアプリの値・真値と比べる。
"""
function compare_bundle(
    bundle;
    truth::Union{Nothing,Dict{Float64,Float64}} = nothing,
    criteria::ComparisonCriteria = ComparisonCriteria(),
)
    signal = signal_parameters(bundle.report)
    settings = analysis_settings(bundle.report)
    conditions = mode_and_mounting(bundle.report)

    recording = read_mono(joinpath(bundle.directory, "rec.wav"))
    result = analyze(recording.samples, signal, settings;
        mode = conditions.mode, mounting = conditions.mounting,
        includes_preroll = conditions.includes_preroll)

    excitation = compare_excitation(bundle, signal;
        includes_preroll = conditions.includes_preroll)

    rows = ComparisonRow[]
    for band in result.bands
        fc = band.center_hz
        row = ComparisonRow(
            center_hz = fc,
            excited = band.excited,
            truth_s = truth === nothing ? nothing : get(truth, fc, nothing),
        )
        for metric in ("EDT", "T20", "T30")
            haskey(band.metrics, metric) && band.excited &&
                (row.julia[metric] = band.metrics[metric].seconds)
            app = app_values(bundle.report, metric)
            haskey(app, fc) && (row.app[metric] = app[fc])
        end
        push!(rows, row)
    end

    return (rows = rows, result = result, signal = signal, settings = settings,
        conditions = conditions, criteria = criteria, excitation = excitation,
        passed = all(r -> row_passes(r, criteria), rows) && excitation.matches)
end

"""
    compare_excitation(bundle, signal)

Julia が spec 4.2 から作った再生系列・逆フィルタと、アプリが書き出した
`excitation.wav`・`inverse_filter.wav` を突き合わせる。

両者が一致することは、2 つの実装が同じ励振信号を使っている（＝以降の比較が
意味を持つ）ことの確認になる。
"""
function compare_excitation(bundle, signal::SignalParameters; includes_preroll::Bool = true,
        tolerance::Float64 = 1e-4)
    function difference(name, expected)
        path = joinpath(bundle.directory, name)
        isfile(path) || return nothing
        actual = read_mono(path).samples
        n = min(length(actual), length(expected))
        n == 0 && return nothing
        return (max_abs = maximum(abs, actual[1:n] .- expected[1:n]),
            length_difference = length(actual) - length(expected))
    end

    # プリロールの有無は analysis.json に記録されている（2台モードの再生側は鳴らさない、spec 4.9）。
    sequence_difference = difference(
        "excitation.wav", sequence(signal; includes_preroll = includes_preroll))
    inverse_difference = difference("inverse_filter.wav", inverse_filter(signal))

    matches = all(
        d -> d === nothing || (d.max_abs <= tolerance && d.length_difference == 0),
        (sequence_difference, inverse_difference))
    return (sequence = sequence_difference, inverse = inverse_difference,
        includes_preroll = includes_preroll, tolerance = tolerance, matches = matches)
end

"""
    ComparisonRow

1 帯域ぶんの比較結果。
"""
Base.@kwdef mutable struct ComparisonRow
    center_hz::Float64
    excited::Bool
    truth_s::Union{Nothing,Float64} = nothing
    julia::Dict{String,Float64} = Dict{String,Float64}()
    app::Dict{String,Float64} = Dict{String,Float64}()
end

"""
    relative_difference_pct(value, reference)

`reference` に対する `value` の相対差 [%]。
"""
function relative_difference_pct(value, reference)
    (value === nothing || reference === nothing || reference == 0) && return nothing
    return (value - reference) / reference * 100
end

"""
    app_vs_julia_pct(row, metric)

同じ録音に対するアプリと Julia の差 [%]。
"""
app_vs_julia_pct(row::ComparisonRow, metric::AbstractString) =
    relative_difference_pct(get(row.julia, metric, nothing), get(row.app, metric, nothing))

"""
    vs_truth_pct(row, metric, which)

真値との差 [%]。`which` は `:app` または `:julia`。
"""
function vs_truth_pct(row::ComparisonRow, metric::AbstractString, which::Symbol)
    values = which === :app ? row.app : row.julia
    return relative_difference_pct(get(values, metric, nothing), row.truth_s)
end

"""
    row_passes(row, criteria)

励振されている帯域について、アプリと Julia の T20 の差が基準内か。
"""
function row_passes(row::ComparisonRow, criteria::ComparisonCriteria)
    row.excited || return true
    difference = app_vs_julia_pct(row, "T20")
    difference === nothing && return false
    return abs(difference) <= criteria.app_vs_julia_pct
end

"""
    truth_passes(rows, criteria, which)

励振されている帯域について、真値との差が基準内か。真値が無い場合は `nothing`。
"""
function truth_passes(rows::Vector{ComparisonRow}, criteria::ComparisonCriteria, which::Symbol)
    checked = filter(r -> r.excited && r.truth_s !== nothing, rows)
    isempty(checked) && return nothing
    return all(checked) do row
        difference = vs_truth_pct(row, "T20", which)
        difference !== nothing && abs(difference) <= criteria.vs_truth_pct
    end
end
