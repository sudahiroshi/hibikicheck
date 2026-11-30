#!/usr/bin/env julia
# 合成データを作る（spec 15.6）。
#
#   julia --project=tools tools/bin/generate.jl --out work/synth --mode dual
#
# 出力：
#   rec.wav      アプリの再生系列を既知の部屋に通した録音（24 bit 整数、モノラル）
#   truth.json   帯域ごとの真の残響時間と、作成に使った条件

using ReverbMeterTools
using JSON
using Printf

function parse_arguments(arguments::Vector{String})
    options = Dict{String,String}()
    i = 1
    while i <= length(arguments)
        argument = arguments[i]
        startswith(argument, "--") || error("予期しない引数: $argument")
        i + 1 <= length(arguments) || error("$argument に値がありません")
        options[argument[3:end]] = arguments[i + 1]
        i += 2
    end
    return options
end

const USAGE = """
使い方: julia --project=tools tools/bin/generate.jl --out <出力ディレクトリ> [オプション]

オプション:
  --mode single|dual     測定モード相当の作り分け（既定: dual）
                         single では強い直接音と近接反射を入れる（spec 5.2 の確認用）
  --content tone|noise   帯域成分の作り方（既定: tone）
                         tone は減衰曲線が指数関数そのものになり真値と厳密に比べられる
                         noise は実際の部屋と同じくゆらぐ
  --seed <整数>          乱数の種（既定: 20261130）
  --distortion <比>      非線形ひずみ（2次の係数。3次はその半分。既定: 入れない）
  --noise-dbfs <値>      暗騒音のレベル [dBFS]（既定: -80）
"""

function main()
    options = try
        parse_arguments(ARGS)
    catch error
        println(stderr, "エラー: ", error)
        println(stderr, "\n", USAGE)
        exit(1)
    end
    haskey(options, "out") || (println(stderr, "エラー: --out を指定してください\n\n", USAGE); exit(1))

    mode = Symbol(get(options, "mode", "dual"))
    content = Symbol(get(options, "content", "tone"))
    seed = parse(UInt64, get(options, "seed", "20261130"))
    noise_dbfs = parse(Float64, get(options, "noise-dbfs", "-80"))
    distortion = if haskey(options, "distortion")
        second = parse(Float64, options["distortion"])
        (second, second / 2)
    else
        nothing
    end

    # 低い帯域ほど長い、よくある傾向にする。
    truth = Dict{Float64,Float64}(
        125.0 => 0.80, 250.0 => 0.70, 500.0 => 0.60,
        1000.0 => 0.55, 2000.0 => 0.45, 4000.0 => 0.35)

    signal = SignalParameters()
    room = if mode === :single
        # 1台モード相当：再生と録音が同じ端末なので直接音が支配的になる（spec 5.2）。
        SyntheticRoom(reverberation_times = truth, duration_s = 2.0, content = content,
            direct_sound_amplitude = 100.0, early_reflection_delay_s = 0.003,
            early_reflection_amplitude = 30.0, seed = seed)
    else
        SyntheticRoom(reverberation_times = truth, duration_s = 2.0, content = content,
            seed = seed)
    end

    played = sequence(signal)
    recording = record(room, played; noise_level_dbfs = noise_dbfs, distortion = distortion)

    directory = options["out"]
    mkpath(directory)
    write_wave(joinpath(directory, "rec.wav"), [recording], signal.sample_rate;
        bit_depth = signal.bit_depth)

    metadata = Dict(
        "reverberation_times" => Dict(string(Int(k)) => v for (k, v) in truth),
        "mode" => String(mode),
        "content" => String(content),
        "seed" => seed,
        "noise_level_dbfs" => noise_dbfs,
        "distortion" => distortion === nothing ? nothing :
            Dict("second" => distortion[1], "third" => distortion[2]),
        "room" => Dict(
            "duration_s" => room.duration_s,
            "direct_sound_amplitude" => room.direct_sound_amplitude,
            "early_reflection_delay_s" => room.early_reflection_delay_s,
            "early_reflection_amplitude" => room.early_reflection_amplitude,
        ),
        "signal" => Dict(
            "f1_hz" => signal.f1_hz, "f2_hz" => signal.f2_hz, "sweep_s" => signal.sweep_s,
            "repeats" => signal.repeats, "gap_s" => signal.gap_s,
            "preroll_s" => signal.preroll_s, "sample_rate" => signal.sample_rate,
        ),
    )
    open(joinpath(directory, "truth.json"), "w") do io
        JSON.print(io, metadata, 2)
    end

    @printf("合成データを書き出しました: %s\n", directory)
    @printf("  録音 %.1f s（%d サンプル、ピーク %.3f）\n",
        length(recording) / signal.sample_rate, length(recording), maximum(abs, recording))
    @printf("  モード %s / 成分 %s / 暗騒音 %.0f dBFS\n", mode, content, noise_dbfs)
end

main()
