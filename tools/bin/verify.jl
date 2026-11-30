#!/usr/bin/env julia
# アプリの検証データを独立に検算する（spec 15.6）。
#
#   julia --project=tools tools/bin/verify.jl --bundle work/bundle --truth work/synth/truth.json \
#         --out work/report
#
# 出力：comparison.md（表）、comparison.csv、decay_{fc}.png（アプリと Julia の減衰曲線）
# 基準を外れた場合は終了コード 1 を返す。

using ReverbMeterTools
using JSON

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
使い方: julia --project=tools tools/bin/verify.jl --bundle <検証データ> --out <出力ディレクトリ> [オプション]

  --bundle <パス>      アプリが書き出した検証データ（ディレクトリまたは ZIP）
  --out <パス>         比較結果の出力先
  --truth <パス>       合成データの truth.json（あれば真値とも比べる）
  --tolerance <％>     アプリと Julia の差の許容値（既定: 2）
  --truth-tolerance <％>  真値との差の許容値（既定: 3）
"""

function load_truth(path::AbstractString)
    metadata = JSON.parsefile(path)
    values = Dict{Float64,Float64}(
        parse(Float64, k) => Float64(v) for (k, v) in metadata["reverberation_times"])
    return (values = values, content = get(metadata, "content", "tone"))
end

function main()
    options = try
        parse_arguments(ARGS)
    catch error
        println(stderr, "エラー: ", error, "\n\n", USAGE)
        exit(1)
    end
    for required in ("bundle", "out")
        haskey(options, required) ||
            (println(stderr, "エラー: --$required を指定してください\n\n", USAGE); exit(1))
    end

    loaded = haskey(options, "truth") ? load_truth(options["truth"]) : nothing
    truth = loaded === nothing ? nothing : loaded.values
    # 雑音で作った合成データは 1 回分の実現ごとにゆらぐため、真値との差は合否に含めない。
    enforce_truth = loaded === nothing || loaded.content == "tone"
    criteria = ComparisonCriteria(
        app_vs_julia_pct = parse(Float64, get(options, "tolerance", "2")),
        vs_truth_pct = parse(Float64, get(options, "truth-tolerance", "3")),
        enforce_truth = enforce_truth)

    bundle = load_bundle(options["bundle"])
    comparison = compare_bundle(bundle; truth = truth, criteria = criteria)
    paths = write_report(comparison, bundle, options["out"])

    print(markdown_table(comparison))
    println()
    println("出力: ", paths.markdown)
    println("      ", paths.csv)
    for figure in paths.figures
        println("      ", figure)
    end

    truth_result = truth === nothing ? nothing :
        truth_passes(comparison.rows, criteria, :julia)
    ok = comparison.passed && (!enforce_truth || truth_result === nothing || truth_result)
    exit(ok ? 0 : 1)
end

main()
