# Compute the RMSEs of the seasonal climatologies of the models against
# the observations

import ClimaAnalysis
import Dates

# The columns of the CSV files are these seasons, then the annual mean (ANN)
const SEASONS = ("DJF", "MAM", "JJA", "SON")

# Suffix of the CSV file => the windows of the months of a model, each the
# months of a climatology, or `nothing` if the model is not in the file. The
# RMSEs of the windows are averaged.
const PERIODS = [
    # The last 20 years, for the models that have them
    "amip" => months -> length(months) >= 20 * 12 ? [last(months, 20 * 12)] : nothing,
    # The last 5 years, or all the years of a shorter run
    "amip_5yr" => months -> [last(months, min(5 * 12, length(months)))],
    # Each year
    "amip_1yr" => months -> collect(Iterators.partition(months, 12)),
]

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

Return the time averages over each of `SEASONS` and over all months (ANN). Each
month has the same weight.
"""
function seasonal_means(var)
    seasons = ClimaAnalysis.split_by_season(var; seasons = SEASONS)
    return [ClimaAnalysis.average_time(v) for v in (seasons..., var)]
end

"""
    observed_climatology(varname)

Return the seasonal means of the observations of `varname` over `OBS_MONTHS`.
"""
function observed_climatology(varname)
    if haskey(OBS_DIFFERENCES, varname)
        minuend, subtrahend = OBS_DIFFERENCES[varname]
        return observed_climatology(minuend) .- observed_climatology(subtrahend)
    end
    return seasonal_means(window_months(load(OBS[varname]), OBS_MONTHS))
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

Return a dictionary mapping each period of `PERIODS` to its rows, a vector of
`model name => RMSEs` with the RMSEs of the seasons of `seasonal_means`.
"""
function rmse_rows(varname)
    rows = Dict(period => Pair{String, Vector{Float64}}[] for (period, _) in PERIODS)
    climatologies = Dict{String, Any}()
    for model in models()
        source = model.sources[varname]
        model_var = load(source)
        obs_name = something(source.obs, varname)
        obs_means = get!(() -> observed_climatology(obs_name), climatologies, obs_name)
        for (period, period_windows) in PERIODS
            windows = period_windows(model.months)
            isnothing(windows) && continue
            push!(rows[period], model.name => mean_rmse(model_var, obs_means, windows))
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
        println(io, join(("# Model", SEASONS..., "ANN"), ","))
        for (model, rmses) in rows
            println(io, join([model, rmses...], ","))
        end
    end
end
