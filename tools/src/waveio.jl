# WAV の読み書き（WAV.jl を使う）。

using WAV

"""
    read_wave(path)

WAV を読み込み、`(channels, sample_rate)` を返す。`channels` は各チャンネルのベクトル。
"""
function read_wave(path::AbstractString)
    samples, fs = wavread(path; format = "double")
    channels = [Vector{Float64}(samples[:, c]) for c in 1:size(samples, 2)]
    return (channels = channels, sample_rate = Float64(fs))
end

"""
    read_mono(path)

モノラルとして読み込む（多チャンネルの場合は 1ch 目）。
"""
function read_mono(path::AbstractString)
    w = read_wave(path)
    return (samples = w.channels[1], sample_rate = w.sample_rate)
end

"""
    write_wave(path, channels, sample_rate; bit_depth)

WAV を書き出す。`bit_depth` が 24 なら整数 PCM、32 なら浮動小数点。
"""
function write_wave(path::AbstractString, channels::Vector{Vector{Float64}}, sample_rate::Real;
        bit_depth::Int = 24)
    n = maximum(length, channels)
    matrix = zeros(Float64, n, length(channels))
    for (c, channel) in enumerate(channels)
        matrix[1:length(channel), c] .= clamp.(channel, -1.0, 1.0)
    end
    # WAV.jl は Float64 の配列を渡すと既定で浮動小数点形式にするため、整数 PCM は明示する。
    if bit_depth == 32
        wavwrite(matrix, path; Fs = sample_rate, nbits = 32, compression = WAVE_FORMAT_IEEE_FLOAT)
    else
        wavwrite(matrix, path; Fs = sample_rate, nbits = bit_depth,
            compression = WAVE_FORMAT_PCM)
    end
    return path
end
