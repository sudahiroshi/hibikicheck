# 励振信号（ESS）と再生系列（spec 4.2）。
#
# spec の式から独立に実装する。アプリ側（Swift の AcousticsCore）とはコードを共有しない
# （spec 16.1）。検証データの excitation.wav と突き合わせることで、両実装が同じ信号を
# 作っていることを確かめられる。

"""
    SignalParameters

励振信号と録音形式のパラメータ（spec 4.2）。
"""
Base.@kwdef struct SignalParameters
    f1_hz::Float64 = 150.0
    f2_hz::Float64 = 16000.0
    sweep_s::Float64 = 4.0
    repeats::Int = 3
    gap_s::Float64 = 3.0
    preroll_s::Float64 = 1.0
    fade_ms::Float64 = 10.0
    amplitude_dbfs::Float64 = -1.0
    sample_rate::Float64 = 48000.0
    bit_depth::Int = 24
end

"""
    decay_time_constant(p)

`L = T / ln(f2 / f1)`（spec 4.2）。
"""
decay_time_constant(p::SignalParameters) = p.sweep_s / log(p.f2_hz / p.f1_hz)

"""
    sweep(p)

1スイープ分の信号。フェード（ハーフハン窓）とデジタル振幅を含む。
"""
function sweep(p::SignalParameters)
    n = round(Int, p.sweep_s * p.sample_rate)
    L = decay_time_constant(p)
    amplitude = 10^(p.amplitude_dbfs / 20)
    x = Vector{Float64}(undef, n)
    for i in 0:(n - 1)
        t = i / p.sample_rate
        x[i + 1] = amplitude * sin(2π * p.f1_hz * L * (exp(t / L) - 1))
    end
    apply_fades!(x, p.fade_ms, p.sample_rate)
    return x
end

"""
    apply_fades!(x, fade_ms, sample_rate)

開始と終了にハーフハン窓をかける（spec 4.2）。
"""
function apply_fades!(x::Vector{Float64}, fade_ms::Float64, sample_rate::Float64)
    n = min(round(Int, fade_ms / 1000 * sample_rate), length(x) ÷ 2)
    n <= 0 && return x
    for i in 0:(n - 1)
        w = 0.5 * (1 - cos(π * i / n))
        x[i + 1] *= w
        x[end - i] *= w
    end
    return x
end

"""
    inverse_filter(p)

逆フィルタ（spec 4.2）。時間反転した信号に `exp(-t'/L)` をかけ、
`x * x_inv` のピークが 1 になるよう正規化する。t' は反転後の信号での時刻。
"""
function inverse_filter(p::SignalParameters)
    x = sweep(p)
    L = decay_time_constant(p)
    n = length(x)
    inv = Vector{Float64}(undef, n)
    for i in 0:(n - 1)
        t = i / p.sample_rate
        inv[i + 1] = x[n - i] * exp(-t / L)
    end
    peak = maximum(abs, linear_convolution(x, inv))
    peak == 0 && error("スイープの振幅が 0 です")
    return inv ./ peak
end

"""
    sequence(p; includes_preroll = true)

1テイクの再生系列（spec 4.2）。プリロール → [スイープ ＋ 無音] × 繰り返し回数。
2台モードの再生側はプリロールを鳴らさない（spec 4.9）。
"""
function sequence(p::SignalParameters; includes_preroll::Bool = true)
    x = sweep(p)
    preroll = includes_preroll ? round(Int, p.preroll_s * p.sample_rate) : 0
    gap = round(Int, p.gap_s * p.sample_rate)
    period = length(x) + gap
    out = zeros(Float64, preroll + period * p.repeats)
    for k in 0:(p.repeats - 1)
        start = preroll + k * period
        out[(start + 1):(start + length(x))] .+= x
    end
    return out
end

"""
    sweep_start_indices(p; includes_preroll = true)

再生系列の中で各スイープが始まる位置（1 始まり）。
"""
function sweep_start_indices(p::SignalParameters; includes_preroll::Bool = true)
    preroll = includes_preroll ? round(Int, p.preroll_s * p.sample_rate) : 0
    period = round(Int, p.sweep_s * p.sample_rate) + round(Int, p.gap_s * p.sample_rate)
    return [preroll + k * period + 1 for k in 0:(p.repeats - 1)]
end
