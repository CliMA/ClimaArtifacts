# GPCP Version 3.3 monthly precipitation from the NOAA Climate Data Record
# (https://doi.org/10.25921/bw8h-xr11), combined into one NetCDF file
using Dates
using Downloads
using NCDatasets

using ClimaArtifactsHelper

const BUCKET_URL = "https://archive.data.noaa.gov/climatedatarecords"
const PREFIX = "UMD_ESSIC/GPCP/Monthly/GPCP-M-CDR_01B-34"

# Files to download look like gpcp_v03r03_monthly_d202511_c20260318.nc4
# For the example file, the file contains data for 2025/11 and was created on
# 2026/03/18.
const FILE_REGEX = r"^gpcp_v03r03_monthly_d(\d{6})_c\d{8}\.nc4$"

# Name for v3 of the GPCP dataset
const INPUT_VARNAME = "sat_gauge_precip"
# Same file and variable names as the previous (GPCP v2.3) version of this
# artifact
const OUTPUT_FILE = "precip.mon.mean.nc"
const OUTPUT_VARNAME = "precip"

const DOWNLOAD_DIR = "gpcp_v03r03_monthly"
const OUTPUT_DIR = "precipitation_obs_gpcp_v3_3_artifact"

"""
    date_of_data(path)

Return the date of the data (dYYYYMM) in the name of the GPCP file at `path`, as
the first day of that month.
"""
date_of_data(path) = Date(match(FILE_REGEX, basename(path))[1], dateformat"yyyymm")

"""
    monthly_file_urls()

Return the URLs of the monthly files in the NOAA bucket, sorted by month.
"""
function monthly_file_urls()
    # The S3 listing is an XML document with the path of every file under PREFIX
    # in a <Key>
    listing = read(Downloads.download("$BUCKET_URL?list-type=2&prefix=$PREFIX/"), String)

    # A listing holds at most 1000 files, so we check if it is truncated or not
    occursin("<IsTruncated>true</IsTruncated>", listing) &&
        error("The listing of $PREFIX is truncated")

    files = [m[1] for m in eachmatch(r"<Key>([^<]+)</Key>", listing)]
    filter!(file -> occursin(FILE_REGEX, basename(file)), files)
    sort!(files; by = date_of_data)

    months = date_of_data.(files)
    allunique(months) || error("Some months have more than one file")
    months == first(months):Month(1):last(months) || error("Some months are missing")
    return ["$BUCKET_URL/$file" for file in files]
end

"""
    download_files(urls, dir)

Download `urls` into `dir`, skipping files that are already there, and return
their paths.
"""
function download_files(urls, dir)
    mkpath(dir)
    return asyncmap(urls; ntasks = 8) do url
        path = joinpath(dir, basename(url))
        if !isfile(path)
            @info "Downloading $(basename(url))"
            Base.mv(Downloads.download(url), path)
        end
        return path
    end
end

"""
    combine_monthly_files(paths, output_path)

Concatenate the monthly files `paths` along time into one NetCDF file at
`output_path` with the coordinates and `INPUT_VARNAME`, renamed to
`OUTPUT_VARNAME`.

Types, values and attributes are those of the source files (attributes from the
first file), except the attributes that describe a single month. The latitudes
are sorted in increasing order.
"""
function combine_monthly_files(paths, output_path)
    NCDataset(first(paths)) do first_ds
        source_var = first_ds[INPUT_VARNAME]
        source_lat = first_ds["lat"].var[:]
        lat_order = sortperm(source_lat)
        NCDataset(output_path, "c"; attrib = first_ds.attrib) do out
            defDim(out, "time", length(paths))
            defDim(out, "bnds", first_ds.dim["bnds"])
            defVar(out, first_ds["lon"])
            defVar(
                out,
                "lat",
                source_lat[lat_order],
                dimnames(first_ds["lat"]);
                attrib = first_ds["lat"].attrib,
            )
            for name in ("time", "time_bnds")
                var = first_ds[name]
                defVar(out, name, eltype(var.var), dimnames(var); attrib = var.attrib)
            end
            # Compress so we can store the artifact on Box
            defVar(
                out,
                OUTPUT_VARNAME,
                eltype(source_var.var),
                dimnames(source_var);
                attrib = source_var.attrib,
                deflatelevel = 1,
                shuffle = true,
                chunksizes = (size(source_var, 1), size(source_var, 2), 1),
            )
            for (i, path) in enumerate(paths)
                NCDataset(path) do ds
                    ds["lat"].var[:] == source_lat ||
                        error("The latitudes of $(basename(path)) differ from the first file")
                    out["time"].var[i] = ds["time"].var[1]
                    out["time_bnds"].var[:, i] = ds["time_bnds"].var[:, 1]
                    out[OUTPUT_VARNAME].var[:, :, i] =
                        ds[INPUT_VARNAME].var[:, :, 1][:, lat_order]
                end
            end
        end
    end
    NCDataset(last(paths)) do last_ds
        NCDataset(output_path, "a") do out
            out["time"][:] == DateTime.(date_of_data.(paths)) ||
                error("The times in the files do not match the months in their names")
            # Concatenating the datasets use the same attributes as the first
            # file
            out.attrib["RangeEndingDate"] = last_ds.attrib["RangeEndingDate"]
            out["time"].attrib["end_date"] = last_ds["time"].attrib["end_date"]
            # Not relevant to have in the dataset
            delete!(out.attrib, "GranuleID")
            # Differ between files
            delete!(out.attrib, "ProductionDateTime")
            delete!(out.attrib, "Dataset_Release_Date")
            out.attrib["history"] = "Concatenated $(basename(first(paths))) to $(basename(last(paths))) along time. See precipitation_obs artifact in ClimaArtifacts"
        end
    end
    return output_path
end

if isdir(OUTPUT_DIR)
    @warn "$OUTPUT_DIR already exists. Content will end up in the artifact and may be overwritten."
    @warn "Abort this calculation, unless you know what you are doing."
end
mkpath(OUTPUT_DIR)

urls = monthly_file_urls()
@info "Found $(length(urls)) monthly files from $(date_of_data(first(urls))) to $(date_of_data(last(urls)))"
paths = download_files(urls, DOWNLOAD_DIR)
combine_monthly_files(paths, joinpath(OUTPUT_DIR, OUTPUT_FILE))

@info "Data file generated!"
create_artifact_guided(OUTPUT_DIR; artifact_name = basename(@__DIR__))
