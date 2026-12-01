# 検証プログラム自身のテスト。
#
# ここで確かめるのは Julia 側の実装が spec どおりかどうか。
# アプリとの突き合わせは tools/bin/verify.jl で行う。

using Test
using ReverbMeterTools

@testset "ReverbMeterTools" begin
    @testset "線形畳み込み" begin
        a = [1.0, 2.0, 3.0]
        b = [0.0, 1.0]
        @test linear_convolution(a, b) ≈ [0.0, 1.0, 2.0, 3.0]

        # 定義どおりの計算と一致する。
        x = randn(37)
        y = randn(21)
        expected = zeros(length(x) + length(y) - 1)
        for i in eachindex(x), j in eachindex(y)
            expected[i + j - 1] += x[i] * y[j]
        end
        @test linear_convolution(x, y) ≈ expected atol = 1e-9

        @test next_power_of_two(100) == 128
        @test next_power_of_two(1) == 8
    end

    @testset "励振信号（spec 4.2）" begin
        p = SignalParameters(sweep_s = 1.0, gap_s = 0.5, preroll_s = 0.25)
        x = sweep(p)
        @test length(x) == round(Int, p.sweep_s * p.sample_rate)
        @test maximum(abs, x) ≈ 10^(p.amplitude_dbfs / 20) atol = 0.01

        # x * x_inv がインパルスになる（spec 13.1）。
        response = linear_convolution(x, inverse_filter(p))
        peak = length(x)
        @test response[peak] ≈ 1.0 atol = 0.001
        # 帯域制限されたインパルスは 1/f1 程度の広がりを持つため、その外側で評価する。
        guard = round(Int, 2 / p.f1_hz * p.sample_rate)
        outside = [abs(response[i]) for i in eachindex(response) if abs(i - peak) > guard]
        @test 20 * log10(maximum(outside)) < -60

        # 再生系列の長さと各スイープの位置。
        s = sequence(p)
        @test length(s) == round(Int,
            (p.preroll_s + p.repeats * (p.sweep_s + p.gap_s)) * p.sample_rate)
        @test sweep_start_indices(p) == [12001, 84001, 156001]
        @test all(iszero, s[1:12000])

        # 本番の設定では 22 秒。
        @test length(sequence(SignalParameters())) == 22 * 48000
    end

    @testset "帯域（spec 5.3）" begin
        lo, hi = band_edges(1000)
        @test lo ≈ 1000 / sqrt(2)
        @test hi ≈ 1000 * sqrt(2)

        # 初期値では 125 Hz 帯だけが無効。
        signal = SignalParameters()
        @test !is_excited(125, signal)
        @test all(is_excited(fc, signal) for fc in (250, 500, 1000, 2000, 4000))

        # フィルタは中心で 0 dB、帯域端で −3 dB になる。
        settings = AnalysisSettings()
        f = ReverbMeterTools.octave_band_filter(1000, 48000, settings.filter_order)
        for (frequency, expected) in ((1000.0, 0.0), (1000 / sqrt(2), -3.01), (1000 * sqrt(2), -3.01))
            n = 24000
            input = [sin(2π * frequency * (i - 1) / 48000) for i in 1:n]
            output = ReverbMeterTools.filt(f, input)
            gain = 20 * log10(maximum(abs, output[(n ÷ 2):end]))
            @test gain ≈ expected atol = 0.1
        end
    end

    @testset "合成データの解析（spec 15.6）" begin
        truth = Dict(250.0 => 0.70, 500.0 => 0.60, 1000.0 => 0.55,
            2000.0 => 0.45, 4000.0 => 0.35)
        signal = SignalParameters(repeats = 1, gap_s = 1.5, preroll_s = 0.3)
        settings = AnalysisSettings(post_peak_s = 2.0)
        room = SyntheticRoom(reverberation_times = truth, duration_s = 2.0, content = :tone)
        recording = record(room, sequence(signal))
        result = analyze(recording, signal, settings; mode = :dual)

        @test length(result.bands) == length(settings.center_frequencies_hz)
        for band in result.bands
            if !band.excited
                @test band.center_hz == 125.0
                continue
            end
            measured = band.metrics["T20"].seconds
            expected = truth[band.center_hz]
            @test abs(measured - expected) / expected <= 0.03
        end
    end

    @testset "直接音の除去（spec 5.2）" begin
        # 先頭からピーク + 窓までがゼロになる。ピーク以降だけにすると、時間反転
        # フィルタリングでピークより前へ広がった直接音が残ってしまう。
        x = ones(1000)
        y = ReverbMeterTools.remove_direct_sound(x, 101, 2.0, 48000)
        @test y[1] == 0
        @test y[100] == 0
        @test y[101] == 0
        @test y[196] == 0
        @test y[197] == 1

        # 残響の短い部屋で直接音が支配的でも、除去すれば T20 が真値に近い。
        truth = Dict(500.0 => 0.26, 1000.0 => 0.25, 2000.0 => 0.24, 4000.0 => 0.22)
        signal = SignalParameters(repeats = 1, gap_s = 1.5, preroll_s = 0.3)
        settings = AnalysisSettings(post_peak_s = 2.0)
        room = SyntheticRoom(reverberation_times = truth, duration_s = 1.5,
            content = :tone, direct_sound_amplitude = 2000.0)
        recording = record(room, sequence(signal))
        result = analyze(recording, signal, settings; mode = :single, mounting = :furniture)
        for band in result.bands
            haskey(truth, band.center_hz) || continue
            measured = band.metrics["T20"].seconds
            @test abs(measured - truth[band.center_hz]) / truth[band.center_hz] <= 0.03
        end
    end

    @testset "WAV の読み書き" begin
        path = joinpath(mktempdir(), "test.wav")
        samples = [sin(2π * 1000 * (i - 1) / 48000) * 0.5 for i in 1:4800]
        write_wave(path, [samples], 48000.0; bit_depth = 24)
        back = read_mono(path)
        @test back.sample_rate == 48000
        @test length(back.samples) == length(samples)
        @test maximum(abs, back.samples .- samples) < 2 / 8388608
    end
end
