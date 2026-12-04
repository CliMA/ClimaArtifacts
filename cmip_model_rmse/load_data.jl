# Read and preprocess the input data of the archive into monthly OutputVars in
# the units of `UNITS`. create_artifact.jl calls `preprocess` on each of
# `input_files()`, then rmse.jl reads the preprocessed files with `load_obs` and
# `load_model`.

import ClimaAnalysis
import Dates
import NCDatasets

const DATA_DIR = joinpath(
    get(ENV, "CMIP_RMSE_DOWNLOAD_DIR", "sim_and_obs_data"),
    "Climate_Model_RMSE_Analysis",
    "data",
)
# The input files read by ClimaAnalysis, at their path in `DATA_DIR`
const PREPROCESSED_DIR = "preprocessed_data"
# global_rmse requires the same unit strings for models and observations
const UNITS = Dict(
    "pr" => "mm/day",
    "rlut" => "W m^-2",
    "rsut" => "W m^-2",
    "rsdt" => "W m^-2",
    "rsnt" => "W m^-2",
)

"""
    preprocess(file)

Put the downloaded `file`, a path relative to `DATA_DIR`, in `PREPROCESSED_DIR`:
the corrected files written by its fix if `fixes` lists it, and a symlink at the
same path otherwise.
"""
function preprocess(file)
    # Called with the path of the downloaded file and its path in
    # `PREPROCESSED_DIR`
    fixes = Dict(
        joinpath(
            "nextGEMS_c3",
            "NextGems_cycle3_D17_3.1_ICON_202001-202412.g025.nc",
        ) => (path, dest) -> fix_nextgems(path, dest, "ICON"),
        joinpath(
            "nextGEMS_c3",
            "NextGems_cycle3_D17_3.1_IFS_202001-202412_skip2023.g025.nc",
        ) => (path, dest) -> fix_nextgems(path, dest, "IFS"),
        # The precipitation of CIESM is 1000 times too small
        joinpath("amip", "pr_mon_CIESM_amip_r1i1p1f1_g025.nc") =>
            (path, dest) -> scale_variable(path, dest, "pr", 1000),
    )
    path = abspath(joinpath(DATA_DIR, file))
    dest = joinpath(PREPROCESSED_DIR, file)
    mkpath(dirname(dest))
    fix = get(fixes, file, nothing)
    isnothing(fix) ? symlink(path, dest) : fix(path, dest)
    return nothing
end

"""
    input_files()

Return the paths in `DATA_DIR` of the downloaded netCDF files.
"""
input_files() = [
    relpath(joinpath(root, file), DATA_DIR) for (root, _, files) in walkdir(DATA_DIR) for
    file in files if endswith(file, ".nc")
]

"""
    fix_nextgems(path, dest, model)

Write pr, rlut, and rsut of the file `path` of the nextGEMS `model` in mm/day
and W m^-2 and with the months as time axis. IFS has no rsut, so rsnt, the net
downward TOA shortwave radiation, is written instead. As in the AMIP files, each
variable is in its own file, `<variable>_<name of dest>` in the directory of
`dest`. Error if the data has missing values or unexpected units.
"""
function fix_nextgems(path, dest, model)
    # The time values in the files are all zeros. The years below are those of
    # the monthly files listed in their history attribute. `variables` maps each
    # variable to its name and units in the file, the factor that converts the
    # data, and the units after conversion.
    if model == "ICON"
        years = 2020:2024
        variables = Dict(
            "pr" => ("pr", "kg m-2 s-1", 86400, "mm/day"),
            "rlut" => ("rlut", "W m-2", 1, "W m^-2"),
            "rsut" => ("rsut", "W m-2", 1, "W m^-2"),
        )
    elseif model == "IFS"
        years = [2020, 2021, 2022, 2024]
        # The units are those of accumulated fields, but the data are rates
        # (m/s and W m^-2). ttr and tsr are net downward, so rlut = -ttr and
        # rsnt = tsr.
        variables = Dict(
            "pr" => ("tp", "m", 86400 * 1000, "mm/day"),
            "rlut" => ("ttr", "J m**-2", -1, "W m^-2"),
            "rsnt" => ("tsr", "J m**-2", 1, "W m^-2"),
        )
    else
        error("Unknown nextGEMS model $model")
    end
    months = [Dates.DateTime(year, month) for year in years for month in 1:12]
    time_units = "days since $(Dates.format(first(months), "yyyy-mm-dd HH:MM:SS"))"
    NCDatasets.NCDataset(path) do ds
        for (varname, (name, file_units, factor, units)) in variables
            description = "$name in $path"
            NCDatasets.dimnames(ds[name]) == ("lon", "lat", "time") ||
                error("Unexpected dimensions of $description")
            size(ds[name], 3) == length(months) ||
                error("Expected $(length(months)) months for $description")
            check_units(get(ds[name].attrib, "units", ""), file_units, description)
            data = float_data(ds[name][:, :, :], description) .* factor
            var_dest = joinpath(dirname(dest), "$(varname)_$(basename(dest))")
            NCDatasets.NCDataset(var_dest, "c") do out
                for dim in ("lon", "lat")
                    attrib = ["units" => ds[dim].attrib["units"]]
                    NCDatasets.defVar(out, dim, Array(ds[dim]), (dim,); attrib)
                end
                attrib = ["units" => time_units]
                NCDatasets.defVar(out, "time", months, ("time",); attrib)
                attrib = ["units" => units]
                NCDatasets.defVar(out, varname, data, ("lon", "lat", "time"); attrib)
            end
        end
    end
end

"""
    scale_variable(path, dest, name, factor)

Copy the file `path` to `dest` with the variable `name` multiplied by `factor`
and stored in Float64, erroring if it has missing values.
"""
function scale_variable(path, dest, name, factor)
    NCDatasets.NCDataset(path) do ds
        NCDatasets.NCDataset(dest, "c") do out
            write(out, ds; exclude = [name])
            data = float_data(ds[name][:, :, :], "$name in $path") .* factor
            # The fill value of the original type does not apply to Float64 data
            attrib = filter(collect(ds[name].attrib)) do (key, _)
                key ∉ ("_FillValue", "missing_value")
            end
            NCDatasets.defVar(out, name, data, NCDatasets.dimnames(ds[name]); attrib)
        end
    end
end

"""
    load_obs(varname)

Load the monthly observations of `varname`.
"""
function load_obs(varname)
    gpcp_file = "OBS/gpcp.precip.mon.mean.197901-202305.nc"
    ceres_file = "OBS/CERES_EBAF-TOA_Ed4.2_Subset_200003-202303.g025.nc"
    # File and name in the file
    file, short_name = Dict(
        "pr" => (gpcp_file, "precip"),
        "rlut" => (ceres_file, "toa_lw_all_mon"),
        "rsut" => (ceres_file, "toa_sw_all_mon"),
        "rsdt" => (ceres_file, "solar_mon"),
    )[varname]
    var = read_monthly(joinpath(PREPROCESSED_DIR, file), short_name)
    return to_units(var, UNITS[varname], "$short_name in $file")
end

"""
    load_model(varname, model, dir)

Load the monthly means of `varname` for `model`, averaged over the files of
`model` in the directory `dir` of `PREPROCESSED_DIR`.
"""
function load_model(varname, model, dir)
    # TYPO: cmip_rmse_analysis.m matches files by substring, so "CNRM-CM6-1"
    # also matches the CNRM-CM6-1-HR files and its row is the average of both
    # runs. Its CMIP6 model list writes "CNRM-CM6-1_" to avoid this. Kept to
    # match cmip_rmse_analysis.m.
    model_dir = joinpath(PREPROCESSED_DIR, dir)
    files = filter(readdir(model_dir)) do file
        startswith(file, "$(varname)_") && occursin(model, file)
    end
    isempty(files) && error("No $varname files for $model in $model_dir")
    length(files) > 1 && @info "Averaging $varname of $model over $files"
    runs = [read_monthly(joinpath(model_dir, file), varname) for file in files]
    all(run -> run.dims == first(runs).dims, runs) ||
        error("The $varname files for $model have different dimensions")
    # The time dimension is relative to the start date of each file
    allequal(ClimaAnalysis.dates.(runs)) ||
        error("The $varname files for $model have different dates")
    allequal(ClimaAnalysis.units.(runs)) ||
        error("The $varname files for $model have different units")
    data = sum(run.data for run in runs) ./ length(runs)
    var = ClimaAnalysis.remake(first(runs); data)
    return to_units(var, UNITS[varname], "$varname of $model in $model_dir")
end

"""
    read_monthly(path, short_name)

Read monthly means with dates on the first day of the month and data in Float64,
erroring if the data has missing values.
"""
function read_monthly(path, short_name)
    description = "$short_name in $path"
    var = ClimaAnalysis.OutputVar(path, short_name)
    ClimaAnalysis.transform_dates!(var, Dates.firstdayofmonth)
    return ClimaAnalysis.remake(var; data = float_data(var.data, description))
end

"""
    to_units(var, units, description)

Return `var` converted to `units`, erroring if its units have no known
conversion to `units`.
"""
function to_units(var, units, description)
    var_units = ClimaAnalysis.units(var)
    if var_units == units
        return var
    elseif var_units == "W m-2" && units == "W m^-2"
        return ClimaAnalysis.set_units(var, units)
    elseif var_units == "kg m-2 s-1" && units == "mm/day"
        # 1 kg m^-2 of water is 1 mm deep, and a day has 86400 s
        var = ClimaAnalysis.remake(var; data = var.data .* 86400)
        return ClimaAnalysis.set_units(var, units)
    end
    error("No conversion from \"$var_units\" to \"$units\" for $description")
end

"""
    check_units(units, expected_units, description)

Error if `units` is not `expected_units`.
"""
function check_units(units, expected_units, description)
    units == expected_units ||
        error("Expected units \"$expected_units\" for $description, got \"$units\"")
    return nothing
end

"""
    float_data(data, description)

Return `data` as Float64, erroring if it has missing or NaN values.
"""
function float_data(data, description)
    any(x -> ismissing(x) || isnan(x), data) && error("$description has missing values")
    return Float64.(data)
end
