# The observations and the model output, loaded as monthly OutputVars in the units of the
# RMSEs. What is specific to a dataset is in the constants at the top.
using Dates
using NCDatasets

import ClimaAnalysis
import ClimaAnalysis.Template: TemplateVar, add_attribs, add_data, add_dim, initialize

const DATA_DIR = joinpath(
    get(ENV, "CMIP_RMSE_DOWNLOAD_DIR", "sim_and_obs_data"),
    "Climate_Model_RMSE_Analysis",
    "data",
)

# Units of the loaded variables
const UNITS = Dict("pr" => "mm/day", "rlut" => "W m-2", "rsut" => "W m-2")

months_in(years) = [DateTime(year, month) for year in years for month in 1:12]

# Observations

const GPCP_FILE = joinpath(DATA_DIR, "OBS", "gpcp.precip.mon.mean.197901-202305.nc")
const CERES_FILE =
    joinpath(DATA_DIR, "OBS", "CERES_EBAF-TOA_Ed4.2_Subset_200003-202303.g025.nc")
const OBS_MONTHS = DateTime(2000, 12):Month(1):DateTime(2020, 11)

# Models
#
# For each variable: its name and units attribute in the model files, the factor that
# converts the data to `UNITS`, and the observed variable it is compared with

const CMIP_VARIABLES = Dict(
    # 1 kg m-2 of water is 1 mm deep
    "pr" => (; name = "pr", units = "kg m-2 s-1", factor = 86400, obs = "pr"),
    "rlut" => (; name = "rlut", units = "W m-2", factor = 1, obs = "rlut"),
    "rsut" => (; name = "rsut", units = "W m-2", factor = 1, obs = "rsut"),
)
# The units attributes in the IFS file are those of accumulated fields, but the data are
# rates in m s-1 and W m-2. The radiation is net downward. The file has no outgoing
# shortwave radiation, so its net is compared with the observed net.
const IFS_VARIABLES = Dict(
    "pr" => (; name = "tp", units = "m", factor = 86400 * 1000, obs = "pr"),
    "rlut" => (; name = "ttr", units = "J m**-2", factor = -1, obs = "rlut"),
    "rsut" => (; name = "tsr", units = "J m**-2", factor = 1, obs = "rsnt"),
)

const AMIP_MODELS = [
    "ACCESS-CM2", "ACCESS-ESM1-5", "BCC-CSM2-MR", "BCC-ESM1", "CAMS-CSM1-0", "CIESM",
    "CNRM-CM6-1", "CNRM-CM6-1-HR", "CNRM-ESM2-1", "FGOALS-f3-L", "GISS-E2-2-G",
    "HadGEM3-GC31-LL", "HadGEM3-GC31-MM", "INM-CM4-8", "INM-CM5-0", "KACE-1-0-G",
    "MIROC6", "MIROC-ES2L", "MPI-ESM1-2-HR", "MRI-ESM2-0", "NESM3", "NorESM2-LM",
    "SAM0-UNICON", "UKESM1-0-LL",
]
# The years run from December to November, so that DJF is a contiguous season
const AMIP_MONTHS = DateTime(1994, 12):Month(1):DateTime(2014, 11)
# The precipitation in the CIESM file is 1000 times too small, with a global mean of
# 0.003 mm/day. cmip_rmse_analysis.m has the same correction.
const AMIP_CORRECTIONS = Dict(("CIESM", "pr") => 1000)

# `file_months` are the months in the file, which has no usable time axis, and `months`
# are those used. The years run from January to December, so DJF is January, February, and
# December of the same year.
const NEXTGEMS_RUNS = [
    (;
        model = "nextGEMS-ICON",
        file = "NextGems_cycle3_D17_3.1_ICON_202001-202412.g025.nc",
        file_months = months_in(2020:2024),
        # The first year has a large drift
        months = months_in(2021:2024),
        variables = CMIP_VARIABLES,
    ),
    (;
        model = "nextGEMS-IFS",
        file = "NextGems_cycle3_D17_3.1_IFS_202001-202412_skip2023.g025.nc",
        file_months = months_in([2020, 2021, 2022, 2024]),
        months = months_in([2020, 2021, 2022, 2024]),
        variables = IFS_VARIABLES,
    ),
]

# Functions

"""
    read_monthly(path, name, units, months; file_months = nothing)

Read `months` of the variable `name` of the file at `path` in Float64.

Error if its units are not `units` or if it has missing months or values. The months of
the file are `file_months`, or those of its time axis if `nothing`.
"""
function read_monthly(path, name, units, months; file_months = nothing)
    if isnothing(file_months)
        var = ClimaAnalysis.OutputVar(path, name)
        # Some files have dates in the middle of the month
        ClimaAnalysis.transform_dates!(var, firstdayofmonth)
    else
        var = read_without_time_axis(path, name, file_months)
    end

    file_units = ClimaAnalysis.units(var)
    file_units == units ||
        error("Expected units \"$units\" for $name in $path, got \"$file_units\"")
    missing_months = setdiff(months, ClimaAnalysis.dates(var))
    isempty(missing_months) || error("$name in $path has no data for $missing_months")
    any(x -> ismissing(x) || isnan(x), var.data) &&
        error("$name in $path has missing values")

    var = select_months(var, months)
    return ClimaAnalysis.remake(var; data = Float64.(var.data))
end

"""
    read_without_time_axis(path, name, months)

Read the variable `name` of the file at `path` with `months` as its time axis.

The times in the nextGEMS files are all zeros with units that cannot be decoded.
"""
function read_without_time_axis(path, name, months)
    return NCDataset(path) do ds
        length(months) == ds.dim["time"] ||
            error("Expected $(length(months)) months in $path, got $(ds.dim["time"])")
        TemplateVar() |>
        add_dim("lon", Array(ds["lon"]); units = ds["lon"].attrib["units"]) |>
        add_dim("lat", Array(ds["lat"]); units = ds["lat"].attrib["units"]) |>
        add_dim("time", (months .- first(months)) ./ Second(1); units = "s") |>
        add_attribs(;
            short_name = name,
            units = ds[name].attrib["units"],
            start_date = string(first(months)),
        ) |>
        add_data(; data = Array(ds[name])) |>
        initialize
    end
end

"""
    select_months(var, months)

Select `months`, given as the first day of each month.
"""
select_months(var, months) =
    ClimaAnalysis.select(var; by = ClimaAnalysis.MatchValue(), time = collect(months))

"""
    convert_to_units(var, variable, factor)

Multiply `var` by `factor`, which converts it to the `UNITS` of `variable`.
"""
convert_to_units(var, variable, factor) = ClimaAnalysis.convert_units(
    var,
    UNITS[variable];
    conversion_function = x -> factor * x,
)

"""
    load_amip(model, variable)

Return the monthly `variable` of the AMIP `model` in `UNITS`.
"""
function load_amip(model, variable)
    # The files are <variable>_mon_<model>_amip_<variant>_g025.nc
    prefix = joinpath(DATA_DIR, "amip", "$(variable)_mon_$(model)_amip_")
    paths = filter(startswith(prefix), readdir(dirname(prefix); join = true))
    length(paths) == 1 || error("Expected one file $prefix*, found $(length(paths))")

    (; name, units, factor) = CMIP_VARIABLES[variable]
    var = read_monthly(only(paths), name, units, AMIP_MONTHS)
    correction = get(AMIP_CORRECTIONS, (model, variable), 1)
    return convert_to_units(var, variable, correction * factor)
end

"""
    load_nextgems(run, variable)

Return the monthly `variable` of `run`, one of `NEXTGEMS_RUNS`, in `UNITS`. The `rsut` of
IFS is the net downward radiation, see `IFS_VARIABLES`.
"""
function load_nextgems(run, variable)
    path = joinpath(DATA_DIR, "nextGEMS_c3", run.file)
    (; name, units, factor) = run.variables[variable]
    var = read_monthly(path, name, units, run.months; run.file_months)
    return convert_to_units(var, variable, factor)
end

"""
    load_observations()

Return a dictionary from the name of each observed variable to its monthly data in
`OBS_MONTHS`.
"""
function load_observations()
    rsdt = read_monthly(CERES_FILE, "solar_mon", "W m-2", OBS_MONTHS)
    rsut = read_monthly(CERES_FILE, "toa_sw_all_mon", "W m-2", OBS_MONTHS)
    return Dict(
        "pr" => read_monthly(GPCP_FILE, "precip", "mm/day", OBS_MONTHS),
        "rlut" => read_monthly(CERES_FILE, "toa_lw_all_mon", "W m-2", OBS_MONTHS),
        "rsut" => rsut,
        # Net downward: incoming minus outgoing
        "rsnt" => rsdt - rsut,
    )
end
