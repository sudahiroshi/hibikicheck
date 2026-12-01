# アプリが書き出した検証データ（spec 15.3）の読み込み。

using JSON

"""
    load_bundle(path)

検証データを読み込む。`path` はディレクトリでも ZIP でもよい
（ZIP の場合はシステムの `unzip` で一時ディレクトリに展開する）。
"""
function load_bundle(path::AbstractString)
    directory = if isdir(path)
        path
    elseif isfile(path) && endswith(lowercase(path), ".zip")
        temporary = mktempdir()
        run(`unzip -q -o $path -d $temporary`)
        temporary
    else
        error("検証データが見つかりません: $path")
    end

    # アプリの ZIP は中身をディレクトリ 1 段で包む（NSFileCoordinator の
    # .forUploading がディレクトリごと固めるため）。直下に無ければ 1 段降りる。
    if !isfile(joinpath(directory, "analysis.json"))
        subdirectories = filter(e -> isdir(joinpath(directory, e)), readdir(directory))
        if length(subdirectories) == 1
            directory = joinpath(directory, only(subdirectories))
        end
    end

    report_path = joinpath(directory, "analysis.json")
    isfile(report_path) || error("analysis.json がありません: $directory")
    report = JSON.parsefile(report_path)
    return (directory = directory, report = report)
end

"""
    signal_parameters(report)

`analysis.json` の `parameters.ess` から励振信号のパラメータを作る。
Julia 側に値を直書きせず、アプリが実際に使った値で再計算するため（spec 16.1）。
"""
function signal_parameters(report::AbstractDict)
    ess = report["parameters"]["ess"]
    return SignalParameters(
        f1_hz = Float64(ess["f1_hz"]),
        f2_hz = Float64(ess["f2_hz"]),
        sweep_s = Float64(ess["sweep_s"]),
        repeats = Int(ess["repeats"]),
        gap_s = Float64(ess["gap_s"]),
        preroll_s = Float64(ess["preroll_s"]),
        fade_ms = Float64(ess["fade_ms"]),
        amplitude_dbfs = Float64(ess["amplitude_dbfs"]),
        sample_rate = Float64(ess["sample_rate"]),
        bit_depth = Int(ess["bit_depth"]),
    )
end

"""
    analysis_settings(report)

`analysis.json` の `parameters.analysis` から解析のパラメータを作る。
"""
function analysis_settings(report::AbstractDict)
    a = report["parameters"]["analysis"]
    extraction = a["extraction"]
    removal = a["direct_removal"]
    bands = a["bands"]
    decay = a["decay"]
    truncation = a["truncation"]
    range_of(key) = (Float64(decay[key][1]), Float64(decay[key][2]))
    return AnalysisSettings(
        pre_peak_s = Float64(extraction["pre_peak_s"]),
        post_peak_s = Float64(extraction["post_peak_s"]),
        single_placed_ms = Float64(removal["single_placed_ms"]),
        single_handheld_ms = Float64(removal["single_handheld_ms"]),
        center_frequencies_hz = Float64.(bands["center_frequencies_hz"]),
        filter_order = Int(bands["filter_order"]),
        edt_range_db = range_of("edt_range_db"),
        t20_range_db = range_of("t20_range_db"),
        t30_range_db = range_of("t30_range_db"),
        integration_start_below_peak_db = Float64(decay["integration_start_below_peak_db"]),
        block_duration_s = Float64(truncation["block_duration_s"]),
        regression_upper_db = Float64(truncation["regression_upper_db"]),
        margin_above_noise_db = Float64(truncation["margin_above_noise_db"]),
        crosspoint_margin_db = Float64(truncation["crosspoint_margin_db"]),
        max_iterations = Int(truncation["max_iterations"]),
    )
end

"""
    app_values(report, metric)

`analysis.json` に記録されたアプリ側の値（中心周波数 => 秒）。
"""
function app_values(report::AbstractDict, metric::AbstractString)
    values = Dict{Float64,Float64}()
    for band in report["bands"]
        band["excited"] === true || continue
        metrics = band["metrics"]
        haskey(metrics, metric) || continue
        values[Float64(band["center_hz"])] = Float64(metrics[metric]["seconds"])
    end
    return values
end

"""
    app_decay_curve(directory, center_hz)

アプリが書き出した減衰曲線 CSV（`decay_{fc}.csv`）を読む。
"""
function app_decay_curve(directory::AbstractString, center_hz::Real)
    path = joinpath(directory, "decay_$(Int(round(center_hz))).csv")
    isfile(path) || return nothing
    times = Float64[]
    levels = Float64[]
    for (i, line) in enumerate(eachline(path))
        i == 1 && continue
        isempty(strip(line)) && continue
        parts = split(line, ',')
        length(parts) < 2 && continue
        push!(times, parse(Float64, parts[1]))
        push!(levels, parse(Float64, parts[2]))
    end
    return (times_s = times, levels_db = levels)
end

"""
    mode_and_mounting(report)

`analysis.json` に記録された測定モードと設置方法。
"""
function mode_and_mounting(report::AbstractDict)
    recording = report["recording"]
    return (mode = Symbol(recording["mode"]), mounting = Symbol(recording["mounting"]),
        includes_preroll = get(recording, "includes_preroll", true))
end
