# Compute the RMSEs of the seasonal climatologies of the models against
# the observations

import ClimaAnalysis
import Dates

"""
    window_months(var, months)

Select `months`, a sorted vector of first days of months, erroring if the months
of `var` between the first and last of `months` are not exactly `months`.
"""
function window_months(var, months)
    windowed = ClimaAnalysis.window(
        var,
        "time";
        left = first(months),
        right = last(months),
        by = ClimaAnalysis.MatchValue(),
    )
    dates = ClimaAnalysis.dates(windowed)
    dates == months || error(
        "Months from $(first(months)) to $(last(months)) do not match: missing " *
        "$(setdiff(months, dates)), unexpected $(setdiff(dates, months))",
    )
    return windowed
end

"""
    seasonal_means(var)

Return the time averages over DJF, MAM, JJA, SON, and all months (ANN). Each
month has the same weight.
"""
function seasonal_means(var)
    MAM, JJA, SON, DJF = ClimaAnalysis.split_by_season(var)
    return [ClimaAnalysis.average_time(v) for v in (DJF, MAM, JJA, SON, var)]
end

"""
    observed_climatology(varname)

Return the seasonal means of the observations of `varname` from December 2000 to
November 2020.
"""
function observed_climatology(varname)
    months = Dates.DateTime(2000, 12):Dates.Month(1):Dates.DateTime(2020, 11)
    return seasonal_means(window_months(load_obs(varname), months))
end

"""
    mean_rmse(model_var, obs_means, windows)

Return the area-weighted RMSE of each season of `model_var` against `obs_means`,
averaged over `windows`, a vector of the months of each climatology. With one
window, this is the RMSE of the climatology over that window.
"""
function mean_rmse(model_var, obs_means, windows)
    rmses = map(windows) do months
        model_means = seasonal_means(window_months(model_var, months))
        # Otherwise, global_rmse interpolates the observations to the model grid
        all(ClimaAnalysis.arecompatible.(model_means, obs_means)) ||
            error("The model and the observations are not on the same grid")
        ClimaAnalysis.global_rmse.(model_means, obs_means)
    end
    return sum(rmses) ./ length(rmses)
end

"""
    rmse_rows(varname)

Return a dictionary mapping each period to its rows, a vector of
`model name => RMSEs` with the RMSEs of the seasons of `seasonal_means`.
"""
function rmse_rows(varname)
    amip_models = [
        "ACCESS-CM2", "ACCESS-ESM1-5", "BCC-CSM2-MR", "BCC-ESM1", "CAMS-CSM1-0", "CIESM",
        "CNRM-CM6-1", "CNRM-CM6-1-HR", "CNRM-ESM2-1", "FGOALS-f3-L", "GISS-E2-2-G",
        "HadGEM3-GC31-LL", "HadGEM3-GC31-MM", "INM-CM4-8", "INM-CM5-0", "KACE-1-0-G",
        "MIROC6", "MIROC-ES2L", "MPI-ESM1-2-HR", "MRI-ESM2-0", "NESM3", "NorESM2-LM",
        "SAM0-UNICON", "UKESM1-0-LL",
    ]
    # As in cmip_rmse_analysis.m, the AMIP years run from December to November,
    # so that DJF is a contiguous season, and the nextGEMS years from January to
    # December. ICON drops its first year because of a large drift, and IFS has
    # no 2023.
    amip_months = collect(Dates.DateTime(1994, 12):Dates.Month(1):Dates.DateTime(2014, 11))
    icon_months = collect(Dates.DateTime(2021, 1):Dates.Month(1):Dates.DateTime(2024, 12))
    ifs_months = filter(
        month -> Dates.year(month) != 2023,
        Dates.DateTime(2020, 1):Dates.Month(1):Dates.DateTime(2024, 12),
    )
    # Row name, name in the files, directory in `PREPROCESSED_DIR`, and months
    models = [
        [(model, model, "amip", amip_months) for model in amip_models]
        ("nextGEMS-ICON", "ICON", "nextGEMS_c3", icon_months)
        ("nextGEMS-IFS", "IFS", "nextGEMS_c3", ifs_months)
    ]

    obs_means = observed_climatology(varname)
    rows = Dict(
        period => Pair{String, Vector{Float64}}[] for period in ("amip", "amip_5yr", "amip_1yr")
    )
    for (row_name, model, dir, months) in models
        # Each period is a list of windows, each the months of a climatology;
        # the RMSE is averaged over the windows. The models with fewer than 20
        # years, the nextGEMS runs, are not in the 20-year period, and their
        # 5-year climatology is over all their years.
        periods = Dict(
            "amip_5yr" => [last(months, 5 * 12)],
            "amip_1yr" => collect(Iterators.partition(months, 12)),
        )
        if length(months) >= 20 * 12
            periods["amip"] = [last(months, 20 * 12)]
        end
        if model == "IFS" && varname == "rsut"
            # IFS has no rsut, so compare its net TOA shortwave rsnt with the
            # observed solar minus reflected, as in cmip_rmse_analysis.m
            model_var = load_model("rsnt", model, dir)
            model_obs_means = observed_climatology("rsdt") .- obs_means
        else
            model_var = load_model(varname, model, dir)
            model_obs_means = obs_means
        end
        for (period, windows) in periods
            rmses = mean_rmse(model_var, model_obs_means, windows)
            push!(rows[period], row_name => rmses)
        end
    end
    return rows
end

"""
    write_csv(path, rows)

Write `rows`, a vector of `model name => RMSEs`, to `path` in the format read by
`ClimaAnalysis.read_rmses`.
"""
function write_csv(path, rows)
    open(path, "w") do io
        # The columns are in the order of seasonal_means
        println(io, "# Model,DJF,MAM,JJA,SON,ANN")
        for (model, rmses) in rows
            println(io, join([model, rmses...], ","))
        end
    end
end
