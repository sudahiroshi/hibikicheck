using FFTW

# 基本的な信号処理（FFT による線形畳み込みなど）。

"""
    next_power_of_two(n)

`n` 以上で最小の 2 のべき乗（最小 8）。
"""
function next_power_of_two(n::Integer)
    m = 8
    while m < n
        m *= 2
    end
    return m
end

"""
    linear_convolution(a, b)

線形畳み込み（spec 5.1.1）。「長さの和 − 1」以上の 2 のべき乗にゼロ詰めして
循環畳み込みの回り込みを防ぐ。戻り値の長さは `length(a) + length(b) - 1`。
"""
function linear_convolution(a::AbstractVector{<:Real}, b::AbstractVector{<:Real})
    (isempty(a) || isempty(b)) && error("空の信号は畳み込めません")
    n = next_power_of_two(length(a) + length(b) - 1)
    pa = zeros(Float64, n)
    pb = zeros(Float64, n)
    pa[1:length(a)] .= a
    pb[1:length(b)] .= b
    full = irfft(rfft(pa) .* rfft(pb), n)
    return full[1:(length(a) + length(b) - 1)]
end

"""
    peak_index(x, range)

指定した範囲で絶対値が最大になる位置（1 始まり）。
"""
function peak_index(x::AbstractVector{<:Real}, range::UnitRange{Int})
    lo = max(first(range), 1)
    hi = min(last(range), length(x))
    lo > hi && return nothing
    best = lo
    best_value = abs(x[lo])
    for i in (lo + 1):hi
        v = abs(x[i])
        if v > best_value
            best_value = v
            best = i
        end
    end
    return best
end

"""
    level_db(energy)

エネルギーを dB にする（0 以下は非常に小さい値として扱う）。
"""
level_db(energy::Real) = 10 * log10(max(energy, floatmin(Float64)))
