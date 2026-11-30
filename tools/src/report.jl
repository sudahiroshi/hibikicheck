# 比較結果の出力（表と図）。

using Plots
using Printf

"""
    write_report(comparison, bundle, output_directory)

比較結果を Markdown の表・CSV・減衰曲線の図（PNG）として書き出す。
"""
function write_report(comparison, bundle, output_directory::AbstractString)
    mkpath(output_directory)
    markdown_path = joinpath(output_directory, "comparison.md")
    csv_path = joinpath(output_directory, "comparison.csv")
    write(markdown_path, markdown_table(comparison))
    write(csv_path, csv_table(comparison))
    figures = write_decay_figures(comparison, bundle, output_directory)
    return (markdown = markdown_path, csv = csv_path, figures = figures)
end

format_value(v) = v === nothing ? "—" : @sprintf("%.4f", v)
format_pct(v) = v === nothing ? "—" : @sprintf("%+.2f%%", v)

"""
    markdown_table(comparison)

人が読む表（Markdown）。
"""
function markdown_table(comparison)
    io = IOBuffer()
    println(io, "# 独立検証の結果")
    println(io)
    println(io, "- 測定モード: `", comparison.conditions.mode, "`　設置方法: `",
        comparison.conditions.mounting, "`")
    println(io, "- 判定基準: アプリと Julia の T20 の差 ≤ ",
        @sprintf("%.1f%%", comparison.criteria.app_vs_julia_pct),
        "、真値との差 ≤ ", @sprintf("%.1f%%", comparison.criteria.vs_truth_pct))
    println(io)
    println(io, "## 励振信号の突き合わせ")
    println(io)
    println(io, "Julia が spec 4.2 から作った信号と、アプリが書き出した信号の最大差（許容 ",
        @sprintf("%.0e", comparison.excitation.tolerance), "）。")
    println(io)
    println(io, "| 信号 | 最大差 | 長さの差 [サンプル] |")
    println(io, "|---|---|---|")
    for (name, difference) in
        ("excitation.wav" => comparison.excitation.sequence,
        "inverse_filter.wav" => comparison.excitation.inverse)
        if difference === nothing
            println(io, "| ", name, " | （ファイルなし） | — |")
        else
            println(io, "| ", name, " | ", @sprintf("%.2e", difference.max_abs), " | ",
                difference.length_difference, " |")
        end
    end
    println(io)
    println(io, "## T20")
    println(io)
    println(io, "| 帯域 | 励振 | 真値 [s] | アプリ [s] | Julia [s] | アプリ−真値 | Julia−真値 | Julia−アプリ |")
    println(io, "|---|---|---|---|---|---|---|---|")
    for row in comparison.rows
        println(io, "| ", Int(round(row.center_hz)), " Hz | ", row.excited ? "○" : "×",
            " | ", format_value(row.truth_s),
            " | ", format_value(get(row.app, "T20", nothing)),
            " | ", format_value(get(row.julia, "T20", nothing)),
            " | ", format_pct(vs_truth_pct(row, "T20", :app)),
            " | ", format_pct(vs_truth_pct(row, "T20", :julia)),
            " | ", format_pct(app_vs_julia_pct(row, "T20")), " |")
    end
    println(io)
    println(io, "## EDT と T30（アプリと Julia の差）")
    println(io)
    println(io, "| 帯域 | EDT アプリ | EDT Julia | 差 | T30 アプリ | T30 Julia | 差 |")
    println(io, "|---|---|---|---|---|---|---|")
    for row in comparison.rows
        row.excited || continue
        println(io, "| ", Int(round(row.center_hz)), " Hz",
            " | ", format_value(get(row.app, "EDT", nothing)),
            " | ", format_value(get(row.julia, "EDT", nothing)),
            " | ", format_pct(app_vs_julia_pct(row, "EDT")),
            " | ", format_value(get(row.app, "T30", nothing)),
            " | ", format_value(get(row.julia, "T30", nothing)),
            " | ", format_pct(app_vs_julia_pct(row, "T30")), " |")
    end
    println(io)
    println(io, "判定: ", comparison.passed ? "**合格**" : "**不合格**",
        "（励振信号の一致とアプリ・Julia の T20 の差）")
    truth_result = truth_passes(comparison.rows, comparison.criteria, :julia)
    if truth_result !== nothing
        if comparison.criteria.enforce_truth
            println(io, "真値との差（Julia）: ", truth_result ? "**合格**" : "**不合格**")
        else
            println(io, "真値との差（Julia）: ", truth_result ? "基準内" : "基準外",
                "（参考値。雑音で作った合成データは 1 回分の実現ごとに数 % ゆらぐため合否には使わない）")
        end
    end
    return String(take!(io))
end

"""
    csv_table(comparison)

機械で読む表（CSV）。
"""
function csv_table(comparison)
    io = IOBuffer()
    println(io, "center_hz,excited,metric,truth_s,app_s,julia_s,app_vs_truth_pct,",
        "julia_vs_truth_pct,julia_vs_app_pct")
    for row in comparison.rows, metric in ("EDT", "T20", "T30")
        value(d) = haskey(d, metric) ? @sprintf("%.6f", d[metric]) : ""
        pct(v) = v === nothing ? "" : @sprintf("%.4f", v)
        println(io, Int(round(row.center_hz)), ",", row.excited, ",", metric, ",",
            row.truth_s === nothing ? "" : @sprintf("%.6f", row.truth_s), ",",
            value(row.app), ",", value(row.julia), ",",
            pct(vs_truth_pct(row, metric, :app)), ",",
            pct(vs_truth_pct(row, metric, :julia)), ",",
            pct(app_vs_julia_pct(row, metric)))
    end
    return String(take!(io))
end

"""
    write_decay_figures(comparison, bundle, output_directory)

帯域ごとに、アプリと Julia の減衰曲線を重ねた図を書き出す。
"""
function write_decay_figures(comparison, bundle, output_directory::AbstractString)
    paths = String[]
    for (band, row) in zip(comparison.result.bands, comparison.rows)
        row.excited || continue
        band.curve === nothing && continue
        fs = comparison.signal.sample_rate
        julia_times = ((1:length(band.curve.levels_db)) .- 1) ./ fs
        # 図の文字は GR の既定フォントで出せる ASCII に限る。
        plot_object = plot(julia_times, band.curve.levels_db;
            label = "Julia", xlabel = "time [s]", ylabel = "level [dB]",
            title = "$(Int(round(row.center_hz))) Hz", legend = :topright, linewidth = 2)
        app_curve = app_decay_curve(bundle.directory, row.center_hz)
        app_curve !== nothing &&
            plot!(plot_object, app_curve.times_s, app_curve.levels_db;
                label = "App (Swift)", linestyle = :dash, linewidth = 2)
        ylims!(plot_object, -60, 5)
        path = joinpath(output_directory, "decay_$(Int(round(row.center_hz))).png")
        savefig(plot_object, path)
        push!(paths, path)
    end
    return paths
end
