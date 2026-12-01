# 録音からの残響時間の算出（spec 5 章）。
#
# **アプリ側（Swift の AcousticsCore）とはコードを共有せず、spec から独立に実装する**
# （spec 16.1）。帯域フィルタの設計には DSP.jl を使い、実装の独立性を高めている。

using DSP
using Statistics

"""
    AnalysisSettings

解析のパラメータ（spec 5 章）。検証データの `analysis.json` から読み込む。
"""
Base.@kwdef struct AnalysisSettings
    pre_peak_s::Float64 = 0.1
    post_peak_s::Float64 = 3.0
    single_placed_ms::Float64 = 2.0
    single_handheld_ms::Float64 = 4.0
    center_frequencies_hz::Vector{Float64} = [125.0, 250, 500, 1000, 2000, 4000]
    filter_order::Int = 6
    edt_range_db::Tuple{Float64,Float64} = (-10.0, 0.0)
    t20_range_db::Tuple{Float64,Float64} = (-25.0, -5.0)
    t30_range_db::Tuple{Float64,Float64} = (-35.0, -5.0)
    integration_start_below_peak_db::Float64 = 20.0
    block_duration_s::Float64 = 0.02
    regression_upper_db::Float64 = 0.0
    margin_above_noise_db::Float64 = 10.0
    crosspoint_margin_db::Float64 = 5.0
    max_iterations::Int = 5
end

"""
    band_edges(fc)

オクターブバンドの下端と上端（spec 5.3）。
"""
band_edges(fc::Real) = (fc / sqrt(2), fc * sqrt(2))

"""
    is_excited(fc, signal)

励振信号がその帯域を鳴らしているか（spec 5.3）。
帯域の下端が f1 以上、上端が f2 以下のときだけ有効。
"""
function is_excited(fc::Real, signal::SignalParameters)
    lo, hi = band_edges(fc)
    return lo >= signal.f1_hz && hi <= signal.f2_hz
end

"""
    deconvolve(recording, signal)

録音に逆フィルタを畳み込む（方法 1、spec 5.1.1）。
"""
deconvolve(recording::AbstractVector{<:Real}, signal::SignalParameters) =
    linear_convolution(recording, inverse_filter(signal))

"""
    extract_impulse_responses(deconvolved, signal, settings; mode, includes_preroll)

各スイープのインパルス応答を切り出して平均する（spec 5.1.3）。

- 1台モード：既知のスケジュールと最初のピーク位置から切り出す。
- 2台モード：予定位置の近くでピークを探し、相互相関で時間を合わせる。
"""
function extract_impulse_responses(
    deconvolved::AbstractVector{<:Real},
    signal::SignalParameters,
    settings::AnalysisSettings;
    mode::Symbol = :dual,
    includes_preroll::Bool = true,
)
    fs = signal.sample_rate
    pre = round(Int, settings.pre_peak_s * fs)
    post = round(Int, settings.post_peak_s * fs)
    seg = pre + post
    seg <= 0 && error("切り出し長が 0 です")

    sweep_len = round(Int, signal.sweep_s * fs)
    # 逆フィルタとの畳み込みでスイープ長 − 1 サンプル遅れる。
    delay = sweep_len - 1
    expected = sweep_start_indices(signal; includes_preroll = includes_preroll) .+ delay

    period = round(Int, (signal.sweep_s + signal.gap_s) * fs)
    search_end = min(expected[1] + period ÷ 2, length(deconvolved))
    first_peak = peak_index(deconvolved, 1:search_end)
    first_peak === nothing && error("インパルスのピークが見つかりません")
    offset = first_peak - expected[1]

    peaks = if mode === :single
        expected .+ offset
    else
        tolerance = round(Int, 0.05 * fs)
        map(expected) do e
            center = e + offset
            p = peak_index(deconvolved, (center - tolerance):(center + tolerance))
            p === nothing ? center : p
        end
    end

    starts = peaks .- pre
    shifts = zeros(Int, length(starts))
    responses = [segment(deconvolved, s, seg) for s in starts]

    if mode === :dual && length(responses) > 1
        max_shift = round(Int, 0.005 * fs)
        window = min(round(Int, 0.05 * fs), seg)
        reference = responses[1]
        for i in 2:length(responses)
            shifts[i] = best_alignment_shift(reference, responses[i], window, max_shift)
            starts[i] += shifts[i]
            responses[i] = segment(deconvolved, starts[i], seg)
        end
    end

    average = reduce(+, responses) ./ length(responses)
    return (responses = responses, average = average, starts = starts,
        peak_offset = pre, shifts = shifts)
end

"""
    segment(x, start, count)

範囲外をゼロで埋めて切り出す（`start` は 1 始まり）。
"""
function segment(x::AbstractVector{<:Real}, start::Int, count::Int)
    out = zeros(Float64, count)
    for i in 0:(count - 1)
        p = start + i
        if 1 <= p <= length(x)
            out[i + 1] = x[p]
        end
    end
    return out
end

"""
    best_alignment_shift(reference, target, window, max_shift)

相互相関が最大になるずらし量（spec 5.1.3 の2台モード）。
"""
function best_alignment_shift(reference, target, window::Int, max_shift::Int)
    best_shift = 0
    best = -Inf
    for shift in (-max_shift):max_shift
        acc = 0.0
        for i in 1:window
            p = i + shift
            (1 <= p <= length(target)) || continue
            acc += reference[i] * target[p]
        end
        if acc > best
            best = acc
            best_shift = shift
        end
    end
    return best_shift
end

"""
    octave_band_filter(fc, fs, order)

オクターブバンドの帯域通過フィルタ（spec 5.3）。
`order` は帯域通過としての次数で、低域通過原型は `order ÷ 2` 次になる。
"""
function octave_band_filter(fc::Real, fs::Real, order::Int)
    lo, hi = band_edges(fc)
    return digitalfilter(Bandpass(lo, hi), Butterworth(order ÷ 2); fs = fs)
end

"""
    filter_time_reversed(f, x)

時間反転してフィルタをかけ、再び反転する（spec 5.3）。
"""
filter_time_reversed(f, x::AbstractVector{<:Real}) = reverse(filt(f, reverse(x)))

"""
    integration_start(x, peak, below_peak_db, fc, fs)

積分を始める位置。ピークから手前にさかのぼり、包絡がピークより一定 dB 低い値を
下回る点まで戻る。判定は帯域の下端の 1 周期分の窓の最大値で行う。
"""
function integration_start(x, peak::Int, below_peak_db::Float64, fc::Real, fs::Real)
    (peak <= 1 || below_peak_db <= 0) && return max(peak, 1)
    lo, _ = band_edges(fc)
    threshold = abs(x[peak]) * 10^(-below_peak_db / 20)
    window = max(round(Int, fs / lo), 1)
    i = peak
    while i > 1
        lower = max(i - window, 1)
        if maximum(abs, @view x[lower:(i - 1)]) < threshold
            break
        end
        i = lower
    end
    return i
end

"""
    remove_direct_sound(x, peak, window_ms, fs)

先頭からピーク位置 + 一定時間までをゼロにする（spec 5.2）。

帯域フィルタを時間反転してかける（spec 5.3）と直接音のエネルギーがピークより前にも
広がるため、ピーク以降だけをゼロにすると残ったそれが残響の尾部を上回ってしまう。
"""
function remove_direct_sound(x::AbstractVector{<:Real}, peak::Int, window_ms::Float64, fs::Real)
    window_ms <= 0 && return copy(x)
    y = copy(x)
    n = round(Int, window_ms / 1000 * fs)
    stop = min(peak + n - 1, length(y))
    stop >= 1 && (y[1:stop] .= 0)
    return y
end

"""
    lundeby_truncation(energy, fs, settings)

Lundeby 法（簡略版）で積分の打ち切り点と暗騒音レベルを求める（spec 5.4）。
手順は spec が詳細を定めていないため、アプリ側と同じ手順（`analysis.json` に記録される
パラメータ）に合わせてある。
"""
function lundeby_truncation(energy::Vector{Float64}, fs::Real, settings::AnalysisSettings)
    block = max(round(Int, settings.block_duration_s * fs), 1)
    count = length(energy) ÷ block
    count < 4 && return (index = length(energy), noise_db = -Inf, converged = false)

    levels = [level_db(mean(@view energy[((b - 1) * block + 1):(b * block)])) for b in 1:count]
    peak_db = maximum(levels)
    levels .-= peak_db

    tail_start = length(energy) - max(length(energy) ÷ 10, 1) + 1
    noise_db = level_db(mean(@view energy[tail_start:end])) - peak_db
    crosspoint = count
    converged = false

    for _ in 1:max(settings.max_iterations, 1)
        line = regression_line(levels, settings.regression_upper_db,
            noise_db + settings.margin_above_noise_db)
        line === nothing && break
        slope, intercept = line
        slope >= 0 && break

        target = noise_db + settings.crosspoint_margin_db
        new_crosspoint = round(Int, (target - intercept) / slope)
        new_crosspoint <= 0 && break

        changed = abs(new_crosspoint - crosspoint)
        crosspoint = min(new_crosspoint, count)
        if changed <= 1
            converged = true
            break
        end

        noise_start = (crosspoint + max(count ÷ 10, 1)) * block
        if noise_start < length(energy) - block
            noise_db = level_db(mean(@view energy[(noise_start + 1):end])) - peak_db
        end
    end

    index = min(max(crosspoint * block, block), length(energy))
    return (index = index, noise_db = noise_db, converged = converged)
end

"""
    regression_line(levels, upper_db, lower_db)

指定した dB の範囲で直線回帰する（横軸は区間番号、0 始まり）。
"""
function regression_line(levels::Vector{Float64}, upper_db::Float64, lower_db::Float64)
    upper_db <= lower_db && return nothing
    first_index = nothing
    last_index = nothing
    for (i, level) in enumerate(levels)
        if first_index === nothing && level <= upper_db
            first_index = i
        end
        if first_index !== nothing && level >= lower_db
            last_index = i
        end
        if first_index !== nothing && level < lower_db
            break
        end
    end
    (first_index === nothing || last_index === nothing) && return nothing
    last_index - first_index < 2 && return nothing
    xs = Float64.((first_index:last_index) .- 1)
    ys = levels[first_index:last_index]
    return least_squares(xs, ys)
end

"""
    least_squares(xs, ys)

最小二乗法による直線あてはめ。`(傾き, 切片)` を返す。
"""
function least_squares(xs::AbstractVector{Float64}, ys::AbstractVector{Float64})
    n = length(xs)
    sx = sum(xs)
    sy = sum(ys)
    sxx = sum(xs .^ 2)
    sxy = sum(xs .* ys)
    denominator = n * sxx - sx^2
    denominator == 0 && return (0.0, sy / n)
    slope = (n * sxy - sx * sy) / denominator
    return (slope, (sy - slope * sx) / n)
end

"""
    decay_curve(response, start, fs, settings)

シュレーダー後方積分で減衰曲線を作る（spec 5.4）。
"""
function decay_curve(response::Vector{Float64}, start::Int, fs::Real, settings::AnalysisSettings)
    (start < 1 || start > length(response)) && return nothing
    energy = (@view response[start:end]) .^ 2
    length(energy) <= 2 && return nothing

    truncation = lundeby_truncation(Vector{Float64}(energy), fs, settings)
    limit = min(max(truncation.index, 2), length(energy))

    integral = similar(energy, limit)
    running = 0.0
    for i in limit:-1:1
        running += energy[i]
        integral[i] = running
    end
    total = integral[1]
    total <= 0 && return nothing
    levels = [10 * log10(max(v / total, floatmin(Float64))) for v in integral]
    return (levels_db = levels, truncation_index = limit, noise_db = truncation.noise_db,
        converged = truncation.converged, sample_rate = fs)
end

"""
    reverberation_time(curve, range_db)

指定した減衰量の範囲で直線回帰し、60 dB 減衰に換算した時間を返す（spec 5.4）。
必要な減衰が得られていない場合は `nothing`。
"""
function reverberation_time(curve, range_db::Tuple{Float64,Float64})
    lower, upper = range_db
    upper <= lower && return nothing
    levels = curve.levels_db
    start = findfirst(<=(upper), levels)
    stop = findfirst(<=(lower), levels)
    (start === nothing || stop === nothing || stop <= start + 1) && return nothing

    xs = Float64.((start:stop) .- 1)
    ys = levels[start:stop]
    slope, intercept = least_squares(xs, ys)
    slope_db_per_s = slope * curve.sample_rate
    slope_db_per_s >= 0 && return nothing

    return (seconds = -60 / slope_db_per_s,
        start_s = (start - 1) / curve.sample_rate,
        end_s = (stop - 1) / curve.sample_rate,
        slope_db_per_s = slope_db_per_s,
        intercept_db = intercept,
        correlation = correlation(xs, ys))
end

"""
    correlation(xs, ys)

相関係数。
"""
function correlation(xs::AbstractVector{Float64}, ys::AbstractVector{Float64})
    length(xs) < 2 && return 0.0
    mx = mean(xs)
    my = mean(ys)
    dx = xs .- mx
    dy = ys .- my
    vx = sum(dx .^ 2)
    vy = sum(dy .^ 2)
    (vx <= 0 || vy <= 0) && return 0.0
    return sum(dx .* dy) / sqrt(vx * vy)
end

"""
    analyze_band(response, fc, signal, settings; direct_removal_ms)

1本のインパルス応答を 1 つの帯域について解析する（spec 5.2〜5.4）。
"""
function analyze_band(
    response::Vector{Float64},
    fc::Real,
    signal::SignalParameters,
    settings::AnalysisSettings;
    direct_removal_ms::Union{Nothing,Float64} = nothing,
)
    fs = signal.sample_rate
    f = octave_band_filter(fc, fs, settings.filter_order)
    filtered = filter_time_reversed(f, response)

    peak = something(peak_index(filtered, 1:length(filtered)), 1)
    start = integration_start(filtered, peak, settings.integration_start_below_peak_db, fc, fs)
    after = direct_removal_ms === nothing ? filtered :
        remove_direct_sound(filtered, peak, direct_removal_ms, fs)

    curve = decay_curve(after, start, fs, settings)
    metrics = Dict{String,Any}()
    if curve !== nothing
        for (name, range) in
            ("EDT" => settings.edt_range_db, "T20" => settings.t20_range_db,
            "T30" => settings.t30_range_db)
            result = reverberation_time(curve, range)
            result !== nothing && (metrics[name] = result)
        end
    end

    return (center_hz = Float64(fc), excited = is_excited(fc, signal), filtered = filtered,
        after_removal = after, curve = curve, metrics = metrics,
        integration_start = start)
end

"""
    direct_removal_window_ms(mode, mounting, settings)

直接音を除去する時間窓（spec 5.2）。2台モードでは除去しない。
"""
function direct_removal_window_ms(mode::Symbol, mounting::Symbol, settings::AnalysisSettings)
    mode === :dual && return nothing
    return mounting === :handheld ? settings.single_handheld_ms : settings.single_placed_ms
end

"""
    analyze(recording, signal, settings; mode, mounting, includes_preroll)

録音から帯域ごとの結果までをまとめて計算する。
"""
function analyze(
    recording::AbstractVector{<:Real},
    signal::SignalParameters,
    settings::AnalysisSettings;
    mode::Symbol = :dual,
    mounting::Symbol = :tripod,
    includes_preroll::Bool = true,
)
    deconvolved = deconvolve(recording, signal)
    set = extract_impulse_responses(deconvolved, signal, settings;
        mode = mode, includes_preroll = includes_preroll)
    window = direct_removal_window_ms(mode, mounting, settings)
    bands = [analyze_band(set.average, fc, signal, settings; direct_removal_ms = window)
             for fc in settings.center_frequencies_hz]
    return (deconvolved = deconvolved, impulse_responses = set, bands = bands,
        direct_removal_ms = window)
end
