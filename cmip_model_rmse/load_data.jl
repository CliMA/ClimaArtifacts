# The input data of the archive and how it is loaded as monthly OutputVars.
# Everything specific to a dataset is in the tables of this file; the functions
# below them and rmse.jl are generic.

import ClimaAnalysis
import Dates
import NCDatasets

const DATA_DIR = joinpath(
    get(ENV, "CMIP_RMSE_DOWNLOAD_DIR", "sim_and_obs_data"),
    "Climate_Model_RMSE_Analysis",
    "data",
)

# Variables with CSV files
const VARIABLES = ("pr", "rlut", "rsut")

# Units of the files => units of the RMSEs and the factor that converts to them
const CONVERSIONS = Dict(
    "mm/day" => ("mm/day", 1),
    # 1 kg m^-2 of water is 1 mm deep
    "kg m-2 s-1" => ("mm/day", 86400),
    "m s-1" => ("mm/day", 86400 * 1000),
    "W m-2" => ("W m-2", 1),
)

"""
    Source(; files, name, units = nothing, dates = nothing, scale = 1, obs = nothing)

The monthly variable `name`, averaged over `files`, paths in `DATA_DIR`.

When those of the files are wrong, `units` is `units in the files => actual
units` and `dates` is the time axis. The data is multiplied by `scale`. `obs` is
the observed variable it is compared with, if it is not the variable of its CSV
file.
"""
Base.@kwdef struct Source
    files::Vector{String}
    name::String
    units::Union{Pair{String, String}, Nothing} = nothing
    dates::Union{Vector{Dates.DateTime}, Nothing} = nothing
    scale::Int = 1
    obs::Union{String, Nothing} = nothing
end

"""
    Model(name, months, sources)

A row of the CSV files: the months of its climatologies and the source of each
of `VARIABLES`.
"""
struct Model
    name::String
    months::Vector{Dates.DateTime}
    sources::Dict{String, Source}
end

months_in(years) = [Dates.DateTime(year, month) for year in years for month in 1:12]

const GPCP = joinpath("OBS", "gpcp.precip.mon.mean.197901-202305.nc")
const CERES = joinpath("OBS", "CERES_EBAF-TOA_Ed4.2_Subset_200003-202303.g025.nc")
const OBS = Dict(
    "pr" => Source(; files = [GPCP], name = "precip"),
    "rlut" => Source(; files = [CERES], name = "toa_lw_all_mon"),
    "rsut" => Source(; files = [CERES], name = "toa_sw_all_mon"),
    "rsdt" => Source(; files = [CERES], name = "solar_mon"),
)
# Observed variables that are the difference of two of `OBS`: the net downward
# TOA shortwave radiation is the incoming minus the outgoing
const OBS_DIFFERENCES = Dict("rsnt" => ("rsdt", "rsut"))
const OBS_MONTHS = collect(Dates.DateTime(2000, 12):Dates.Month(1):Dates.DateTime(2020, 11))

const AMIP_MODELS = [
    "ACCESS-CM2", "ACCESS-ESM1-5", "BCC-CSM2-MR", "BCC-ESM1", "CAMS-CSM1-0", "CIESM",
    "CNRM-CM6-1", "CNRM-CM6-1-HR", "CNRM-ESM2-1", "FGOALS-f3-L", "GISS-E2-2-G",
    "HadGEM3-GC31-LL", "HadGEM3-GC31-MM", "INM-CM4-8", "INM-CM5-0", "KACE-1-0-G",
    "MIROC6", "MIROC-ES2L", "MPI-ESM1-2-HR", "MRI-ESM2-0", "NESM3", "NorESM2-LM",
    "SAM0-UNICON", "UKESM1-0-LL",
]
# As in cmip_rmse_analysis.m, the years run from December to November, so that
# DJF is a contiguous season
const AMIP_MONTHS =
    collect(Dates.DateTime(1994, 12):Dates.Month(1):Dates.DateTime(2014, 11))
# Fields of `Source` that correct the AMIP file of a (model, variable)
const AMIP_CORRECTIONS = Dict(
    # The precipitation of CIESM is 1000 times too small
    ("CIESM", "pr") => (; scale = 1000),
)
# TYPO: cmip_rmse_analysis.m matches files by substring, so its CNRM-CM6-1 row
# is the average of the CNRM-CM6-1 and CNRM-CM6-1-HR runs. Kept to match
# cmip_rmse_analysis.m.
const AMIP_AVERAGED = Dict("CNRM-CM6-1" => ["CNRM-CM6-1", "CNRM-CM6-1-HR"])

const ICON = joinpath("nextGEMS_c3", "NextGems_cycle3_D17_3.1_ICON_202001-202412.g025.nc")
const IFS =
    joinpath("nextGEMS_c3", "NextGems_cycle3_D17_3.1_IFS_202001-202412_skip2023.g025.nc")
# The time values in the nextGEMS files are all zeros. These are the months of
# the monthly files listed in their history attribute.
const ICON_DATES = months_in(2020:2024)
const IFS_DATES = months_in([2020, 2021, 2022, 2024])

"""
    models()

Return the models of the CSV files, in the order of their rows.
"""
models() = [
    amip_model.(AMIP_MODELS)
    # The first year is dropped because of a large drift, as in
    # cmip_rmse_analysis.m. The nextGEMS years run from January to December.
    Model(
        "nextGEMS-ICON",
        months_in(2021:2024),
        Dict(
            v => Source(; files = [ICON], name = v, dates = ICON_DATES) for v in VARIABLES
        ),
    )
    # The units in the IFS file are those of accumulated fields, but the data
    # are rates
    Model(
        "nextGEMS-IFS",
        IFS_DATES,
        Dict(
            "pr" => Source(;
                files = [IFS],
                name = "tp",
                units = "m" => "m s-1",
                dates = IFS_DATES,
            ),
            # ttr is net downward
            "rlut" => Source(;
                files = [IFS],
                name = "ttr",
                units = "J m**-2" => "W m-2",
                dates = IFS_DATES,
                scale = -1,
            ),
            # There is no rsut. As in cmip_rmse_analysis.m, the net downward tsr is
            # compared with the observed one.
            "rsut" => Source(;
                files = [IFS],
                name = "tsr",
                units = "J m**-2" => "W m-2",
                dates = IFS_DATES,
                obs = "rsnt",
            ),
        ),
    )
]

"""
    amip_model(model)

Return the row of the AMIP `model`.
"""
function amip_model(model)
    sources = Dict(
        varname => Source(;
            files = amip_file.(varname, get(AMIP_AVERAGED, model, [model])),
            name = varname,
            get(AMIP_CORRECTIONS, (model, varname), (;))...,
        ) for varname in VARIABLES
    )
    return Model(model, AMIP_MONTHS, sources)
end

"""
    amip_file(varname, model)

Return the path in `DATA_DIR` of the AMIP file of `varname` for `model`.
"""
function amip_file(varname, model)
    # The files are <variable>_mon_<model>_amip_<variant>_g025.nc
    prefix = "$(varname)_mon_$(model)_amip_"
    files = filter(startswith(prefix), readdir(joinpath(DATA_DIR, "amip")))
    length(files) == 1 ||
        error("Expected one AMIP file of $varname for $model, found $(length(files))")
    return joinpath("amip", only(files))
end

"""
    load(source)

Load `source` as monthly means in Float64, with dates on the first day of the
month and in the units of `CONVERSIONS`. Error if the data has missing values.
"""
function load(source)
    description = "$(source.name) in $(source.files)"
    runs = map(source.files) do file
        var = read_monthly(joinpath(DATA_DIR, file), source.name, source.dates)
        ClimaAnalysis.transform_dates!(var, Dates.firstdayofmonth)
        any(x -> ismissing(x) || isnan(x), var.data) &&
            error("$(source.name) in $file has missing values")
        var
    end
    all(run -> run.dims == first(runs).dims, runs) ||
        error("$description have different dimensions")
    # The time dimension is relative to the start date of each file
    allequal(ClimaAnalysis.dates.(runs)) || error("$description have different dates")
    allequal(ClimaAnalysis.units.(runs)) || error("$description have different units")

    units = ClimaAnalysis.units(first(runs))
    if !isnothing(source.units)
        file_units, actual_units = source.units
        units == file_units ||
            error("Expected units \"$file_units\" for $description, got \"$units\"")
        units = actual_units
    end
    haskey(CONVERSIONS, units) || error("No conversion from \"$units\" for $description")
    rmse_units, factor = CONVERSIONS[units]

    data = sum(Float64.(run.data) for run in runs) ./ length(runs)
    var = ClimaAnalysis.remake(first(runs); data = data .* source.scale .* factor)
    ClimaAnalysis.set_units!(var, rmse_units)
    return var
end

"""
    read_monthly(path, name, dates)

Read the variable `name` of the file `path`. If `dates` is not `nothing`, it
replaces the time axis of the file.
"""
function read_monthly(path, name, dates)
    isnothing(dates) && return ClimaAnalysis.OutputVar(path, name)
    # ClimaAnalysis cannot read a file whose time axis NCDatasets cannot decode
    return NCDatasets.NCDataset(path) do ds
        length(dates) == ds.dim["time"] || error(
            "Expected $(length(dates)) months for $name in $path, found $(ds.dim["time"])",
        )
        times = (dates .- first(dates)) ./ Dates.Second(1)
        dim_names = NCDatasets.dimnames(ds[name])
        dims = ClimaAnalysis.Var.OrderedDict(
            dim => dim == "time" ? times : Array(ds[dim]) for dim in dim_names
        )
        dim_attribs = Dict(
            dim => Dict("units" => dim == "time" ? "s" : ds[dim].attrib["units"]) for
            dim in dim_names
        )
        attribs = Dict(
            "short_name" => name,
            "units" => ds[name].attrib["units"],
            "start_date" => string(first(dates)),
        )
        ClimaAnalysis.OutputVar(attribs, dims, dim_attribs, Array(ds[name]))
    end
end
