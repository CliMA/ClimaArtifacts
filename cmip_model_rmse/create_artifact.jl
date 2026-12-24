# RMSEs of the seasonal climatologies of CMIP6 AMIP and nextGEMS models against
# observations, following cmip_rmse_analysis.m of Wills and Schneider (2024). The input
# files are downloaded by download_data.py. See README.md.
import ClimaAnalysis
using ClimaArtifactsHelper

include("load_data.jl")

const OUTPUT_DIR = "cmip_model_rmse_v2_artifact"

# Variables with CSV files
const VARIABLES = ["pr", "rlut", "rsut"]

# The columns of the CSV files are these seasons, then the annual mean (ANN)
const SEASONS = ("DJF", "MAM", "JJA", "SON")

"""
    climatology(var)

Return the time averages of `var` over each of `SEASONS` and over all months. Each month
has the same weight.
"""
function climatology(var)
    seasons = ClimaAnalysis.split_by_season(var; seasons = SEASONS)
    return ClimaAnalysis.average_time.([seasons..., var])
end

"""
    climatology_rmses(var, obs)

Return the area-weighted RMSEs of the `climatology` of `var` against the climatology
`obs`, one for each column of the CSV files.
"""
function climatology_rmses(var, obs)
    model = climatology(var)
    # Otherwise, global_rmse interpolates the observations to the model grid
    all(ClimaAnalysis.arecompatible.(model, obs)) ||
        error("The model and the observations are not on the same grid")
    return ClimaAnalysis.global_rmse.(model, obs)
end

"""
    last_years(var, n)

Select the last `n` years of `var`, or all of them if there are fewer.
"""
last_years(var, n) = select_months(var, last(ClimaAnalysis.dates(var), 12n))

"""
    mean_yearly_rmses(var, obs)

Return the `climatology_rmses` of each year of `var`, averaged over the years.
"""
function mean_yearly_rmses(var, obs)
    years = Iterators.partition(ClimaAnalysis.dates(var), 12)
    rmses = [climatology_rmses(select_months(var, months), obs) for months in years]
    return sum(rmses) ./ length(rmses)
end

"""
    write_csv(variable, suffix, rows)

Write `rows`, a vector of `model => RMSEs`, in the format of `ClimaAnalysis.read_rmses`.
"""
function write_csv(variable, suffix, rows)
    # File name expected by ClimaCoupler
    path = joinpath(OUTPUT_DIR, "$(variable)_rmse_amip_$(variable)_$(suffix).csv")
    open(path, "w") do io
        println(io, join(["# Model", SEASONS..., "ANN"], ","))
        for (model, rmses) in rows
            println(io, join([model, rmses...], ","))
        end
    end
end

isdir(DATA_DIR) || error("$DATA_DIR not found. Run download_data.py first.")

if isdir(OUTPUT_DIR)
    @warn "$OUTPUT_DIR already exists. Content will end up in the artifact and may be overwritten."
    @warn "Abort this calculation, unless you know what you are doing."
end
mkpath(OUTPUT_DIR)

observed = Dict(name => climatology(var) for (name, var) in load_observations())
for variable in VARIABLES
    @info "Computing the RMSEs of $variable"
    # (model, monthly data, observed climatology). The observed variable is `variable`,
    # except for the `rsut` of IFS, see `IFS_VARIABLES`.
    amip = [
        (model, load_amip(model, variable), observed[CMIP_VARIABLES[variable].obs])
        for model in AMIP_MODELS
    ]
    nextgems = [
        (run.model, load_nextgems(run, variable), observed[run.variables[variable].obs])
        for run in NEXTGEMS_RUNS
    ]

    # All 20 years. The nextGEMS runs are too short.
    rows = [model => climatology_rmses(var, obs) for (model, var, obs) in amip]
    write_csv(variable, "amip", rows)

    # The last 5 years, or all 4 years of the nextGEMS runs
    rows = [
        model => climatology_rmses(last_years(var, 5), obs)
        for (model, var, obs) in [amip; nextgems]
    ]
    write_csv(variable, "amip_5yr", rows)

    # Each year, with the RMSEs averaged over the years
    rows = [model => mean_yearly_rmses(var, obs) for (model, var, obs) in [amip; nextgems]]
    write_csv(variable, "amip_1yr", rows)
end

@info "Data files generated!"
create_artifact_guided(OUTPUT_DIR; artifact_name = basename(@__DIR__))
