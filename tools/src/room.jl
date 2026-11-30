# 既知の残響時間を持つ部屋の合成（spec 15.6）。
#
# 帯域ごとに「中心周波数の純音」または「帯域に切り出した雑音」に指数包絡をかけて作る。
#
# - `:tone`  包絡が時間によらず一定なので減衰曲線が指数関数そのものになり、
#            真値との比較が厳密にできる。
# - `:noise` 実際の部屋と同じく 1 回の実現ごとにゆらぐ。帯域幅 × 残響時間が小さいほど
#            ゆらぎが大きく、1 回の測定では T20 が数 % ずれる。

using Random

"""
    SyntheticRoom

合成する部屋の設定。
"""
Base.@kwdef struct SyntheticRoom
    sample_rate::Float64 = 48000.0
    "帯域ごとの真の残響時間 [s]（中心周波数 => T60）。"
    reverberation_times::Dict{Float64,Float64}
    "インパルス応答の長さ [s]。"
    duration_s::Float64 = 2.5
    "帯域成分の作り方（`:tone` または `:noise`）。"
    content::Symbol = :tone
    "各帯域成分の幅 [オクターブ]（`:noise` のときだけ使う）。"
    band_width_octaves::Float64 = 1.0
    "早期減衰の時定数（その帯域の T60 に対する比）。0 なら単一勾配。"
    early_decay_fraction::Float64 = 0.0
    "早期減衰の成分の初期振幅。"
    early_decay_amplitude::Float64 = 0.0
    "直接音の振幅（帯域成分の初期振幅 1.0 に対する比）。1台モード相当では大きくする。"
    direct_sound_amplitude::Float64 = 0.0
    "初期反射の遅れ [s]。"
    early_reflection_delay_s::Float64 = 0.0
    "初期反射の振幅。"
    early_reflection_amplitude::Float64 = 0.0
    "乱数の種。"
    seed::UInt64 = 20261130
end

"""
    impulse_response(room)

合成インパルス応答。
"""
function impulse_response(room::SyntheticRoom)
    n = round(Int, room.duration_s * room.sample_rate)
    out = zeros(Float64, n)
    seed = room.seed

    for fc in sort(collect(keys(room.reverberation_times)))
        t60 = room.reverberation_times[fc]
        seed += 0x1EEF
        half = 2.0^(room.band_width_octaves / 2)
        carrier = if room.content === :tone
            tone(n, fc, room.sample_rate)
        else
            band_limited_noise(n, fc / half, fc * half, room.sample_rate, seed)
        end
        for i in 1:n
            t = (i - 1) / room.sample_rate
            envelope = 10^(-3 * t / t60)
            if room.early_decay_fraction > 0 && room.early_decay_amplitude > 0
                envelope += room.early_decay_amplitude *
                    10^(-3 * t / (room.early_decay_fraction * t60))
            end
            out[i] += carrier[i] * envelope
        end
    end

    room.direct_sound_amplitude > 0 && (out[1] += room.direct_sound_amplitude)
    if room.early_reflection_amplitude > 0
        i = round(Int, room.early_reflection_delay_s * room.sample_rate) + 1
        i <= n && (out[i] += room.early_reflection_amplitude)
    end
    return out
end

"""
    tone(n, frequency_hz, sample_rate)

指定した周波数の純音。
"""
tone(n::Int, frequency_hz::Real, sample_rate::Real) =
    [sin(2π * frequency_hz * (i - 1) / sample_rate) for i in 1:n]

"""
    band_limited_noise(n, low_hz, high_hz, sample_rate, seed)

周波数領域で帯域を切り出した白色雑音。振幅の最大値が 1 になるよう正規化する。
"""
function band_limited_noise(n::Int, low_hz::Real, high_hz::Real, sample_rate::Real, seed::UInt64)
    rng = MersenneTwister(seed)
    length_padded = next_power_of_two(n)
    x = zeros(Float64, length_padded)
    x[1:n] .= randn(rng, n)
    spectrum = rfft(x)
    for k in eachindex(spectrum)
        f = (k - 1) * sample_rate / length_padded
        (f < low_hz || f > high_hz) && (spectrum[k] = 0)
    end
    filtered = irfft(spectrum, length_padded)[1:n]
    peak = maximum(abs, filtered)
    peak == 0 && return zeros(Float64, n)
    return filtered ./ peak
end

"""
    record(room, sequence; noise_level_dbfs, distortion, normalize_peak)

再生系列を合成インパルス応答に通した録音を作る。

- `normalize_peak` を指定すると、暗騒音を足す前にその値まで正規化する
  （実機の録音レベルに合わせ、音割れ判定に掛からないようにするため）。
- `distortion` は 2 次・3 次のひずみ係数。再生系列に加えてから畳み込む（spec 13.1）。
"""
function record(
    room::SyntheticRoom,
    sequence::Vector{Float64};
    noise_level_dbfs::Union{Nothing,Float64} = -80.0,
    distortion::Union{Nothing,Tuple{Float64,Float64}} = nothing,
    normalize_peak::Union{Nothing,Float64} = 0.3,
)
    played = copy(sequence)
    if distortion !== nothing
        second, third = distortion
        @. played = played + second * played^2 + third * played^3
    end

    out = linear_convolution(played, impulse_response(room))

    if normalize_peak !== nothing
        peak = maximum(abs, out)
        peak > 0 && (out .*= normalize_peak / peak)
    end
    if noise_level_dbfs !== nothing
        rng = MersenneTwister(room.seed + 0x19937)
        amplitude = 10^(noise_level_dbfs / 20)
        out .+= amplitude .* randn(rng, length(out))
    end
    return out
end
