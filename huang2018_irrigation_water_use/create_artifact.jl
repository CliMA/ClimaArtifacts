# Creates the `huang2018_irrigation_water_use` artifact: the monthly climatology over
# 2001–2010 of the irrigation water withdrawal and consumption of Huang et al. (2018),
# "Reconstruction of global gridded monthly sectoral water withdrawals for 1971–2010 and
# analysis of their spatiotemporal patterns", Hydrology and Earth System Sciences, 22,
# 2117–2133, doi:10.5194/hess-22-2117-2018.
#
# The source (Zenodo, doi:10.5281/zenodo.1209296, version 2, CC BY 4.0) gives the monthly
# irrigation withdrawal and consumption of 1971–2010, in mm per month, on 64,028 land cells
# of a 0.5° grid, once for each of four global hydrological models. This script averages,
# for each model, each calendar month over 2001–2010 in mm per day, then averages the four
# models, and writes the result on the full 720 × 360 grid, NaN outside the source cells.
#
#     julia --project create_artifact.jl
#
# The source archive (296 MB) is downloaded, unless the environment variable
# `HUANG2018_IRRIGATION_ARCHIVE` gives a local copy.

using Dates
using Downloads
using NCDatasets
using SHA
using Statistics
using p7zip_jll
using ClimaArtifactsHelper

const ARCHIVE_URL = "https://zenodo.org/records/1209296/files/irrigation%20water%20use%20v2.7z"
const ARCHIVE_SHA256 = "901b1425ae8c0be471264f2ba615dc89d87f4cd81232a9b818e4b69a52ac0b45"
# Files of the archive for each model: (withdrawal, consumption)
const MODEL_FILES = [
    "H08" => ("withd_irr_h08.nc", "cons_irr_h08.nc"),
    "LPJmL" => ("withd_irr_lpjml.nc", "cons_irr_jpjml.nc"),
    "PCR-GLOBWB" => ("withd_irr_pcrglobwb.nc", "cons_irr_pcr.nc"),
    "WaterGAP" => ("withd_irr_watergap.nc", "cons_irr_watergap.nc"),
]
# Month 1 of the source is January 1971
const FIRST_YEAR = 1971
const YEARS = 2001:2010
# Cell centers of the 0.5° grid
const LON = collect(-179.75:0.5:179.75)
const LAT = collect(-89.75:0.5:89.75)
# The climatology is dated at the middle of each month of 2000, the year that
# ClimaLand repeats with `PeriodicCalendar(Year(1), DateTime(2000))`
const TIMES = [DateTime(2000, m) + (DateTime(2000, m) + Month(1) - DateTime(2000, m)) ÷ 2 for m in 1:12]

const OUTPUT_DIR = joinpath(@__DIR__, basename(@__DIR__) * "_artifact")
const OUTPUT_FILE = joinpath(OUTPUT_DIR, "huang2018_irrigation_2001_2010.nc")

function local_or_download(env_name, url, sha256)
    path = get(ENV, env_name) do
        Downloads.download(url; progress = download_rate_callback())
    end
    @assert bytes2hex(open(SHA.sha256, path)) == sha256 "$path does not match $url"
    return path
end

"""
    monthly_climatology(path)

The mean of each calendar month over `YEARS` (mm/day) of the variable of the source file
`path`, on its land cells, with the longitudes and latitudes of the cells.
"""
function monthly_climatology(path)
    NCDataset(path) do ds
        name = only(filter(k -> startswith(k, "withd_") || startswith(k, "cons_"), keys(ds)))
        ds[name].attrib["units"] == "mm/month" || error("Unexpected units in $path")
        data = ds[name].var[:, :]
        climatology = map(Iterators.product(axes(data, 1), 1:12)) do (cell, month)
            daily = [
                data[cell, 12 * (year - FIRST_YEAR) + month] / daysinmonth(year, month)
                for year in YEARS
            ]
            valid = filter(!isnan, daily)
            isempty(valid) ? NaN : mean(valid)
        end
        return climatology, ds["lon"].var[:], ds["lat"].var[:]
    end
end

"""
    grid_index(coordinate, centers)

The index of the cell center `coordinate` in the uniformly spaced `centers`.
"""
function grid_index(coordinate, centers)
    index = round(Int, (coordinate - first(centers)) / (centers[2] - centers[1])) + 1
    centers[index] ≈ coordinate || error("$coordinate is not a cell center of the 0.5° grid")
    return index
end

"""
    model_mean(paths)

The mean over the models of the monthly climatologies of the source files `paths`, on the
full grid, NaN where no model has data.
"""
function model_mean(paths)
    total = zeros(length(LON), length(LAT), 12)
    count = zeros(Int, length(LON), length(LAT), 12)
    for path in paths
        climatology, lon, lat = monthly_climatology(path)
        for cell in axes(climatology, 1)
            i = grid_index(lon[cell], LON)
            j = grid_index(lat[cell], LAT)
            for month in 1:12
                value = climatology[cell, month]
                isnan(value) && continue
                total[i, j, month] += value
                count[i, j, month] += 1
            end
        end
    end
    return @. ifelse(count > 0, total / count, NaN)
end

isdir(OUTPUT_DIR) && error("$OUTPUT_DIR exists; remove it to recreate the artifact")
mkpath(OUTPUT_DIR)

archive = local_or_download("HUANG2018_IRRIGATION_ARCHIVE", ARCHIVE_URL, ARCHIVE_SHA256)
source_dir = mktempdir()
run(`$(p7zip()) x -o$source_dir $archive`)

withdrawal = model_mean([joinpath(source_dir, first(files)) for (_, files) in MODEL_FILES])
consumption = model_mean([joinpath(source_dir, last(files)) for (_, files) in MODEL_FILES])

NCDataset(OUTPUT_FILE, "c") do out
    out.attrib["title"] = "Monthly climatology of irrigation water use, 2001-2010, from Huang et al. (2018)"
    out.attrib["source"] = "Global gridded monthly sectoral water use dataset for 1971-2010: v2, doi:10.5281/zenodo.1209296"
    out.attrib["references"] = "Huang, Z., et al. (2018), Hydrology and Earth System Sciences, 22, 2117-2133, doi:10.5194/hess-22-2117-2018"
    out.attrib["license"] = "CC BY 4.0"
    out.attrib["models"] = join(first.(MODEL_FILES), ", ")
    defVar(out, "lon", LON, ("lon",); attrib = ["units" => "degrees_east"])
    defVar(out, "lat", LAT, ("lat",); attrib = ["units" => "degrees_north"])
    defVar(
        out,
        "time",
        TIMES,
        ("time",);
        attrib = ["units" => "days since 2000-01-01", "calendar" => "standard"],
    )
    for (name, data, long_name) in (
        ("withdrawal", withdrawal, "Irrigation water withdrawal"),
        ("consumption", consumption, "Irrigation water consumption"),
    )
        defVar(
            out,
            name,
            Float32.(data),
            ("lon", "lat", "time");
            deflatelevel = 9,
            attrib = [
                "units" => "mm day-1",
                "long_name" => long_name,
                "description" => "Mean over 2001-2010 and over the four models, per unit area of the 0.5 degree cell; NaN outside the land cells of the source",
            ],
        )
    end
end

create_artifact_guided(OUTPUT_DIR; artifact_name = basename(@__DIR__))
