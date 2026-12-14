using GeoTIFF
using NCDatasets
using Dates
~isdir("tiff_data") ? mkdir("tiff_data") : nothing
~isdir("nc_data") ? mkdir("nc_data") : nothing

raw_files = readdir("tiff_data/")# Unzipped 2009.7z from https://zenodo.org/records/18435572
for rf in raw_files
    file = joinpath("tiff_data/$(rf)")
    stem = rf[1:(end - 4)]
    outfile = "nc_data/$(stem).nc"
    run(`gdalwarp -t_srs "+proj=longlat +datum=WGS84 +no_defs" $(file) tmp.tif`)
    run(`gdal_translate -ot Int16 -of NetCDF tmp.tif $outfile`)
end
nc_files = readdir("nc_data/")

times = [parse(Int16, f[(end - 5):(end - 3)])*86400 for f in nc_files]
nf = nc_files[1]
file = joinpath("nc_data/$(nf)")
ds = NCDataset(file)
lats = ds["lat"][:]
lons = ds["lon"][:]
close(ds)

newds = NCDataset("hiq_fapar.nc", "c")
defDim(newds, "lat", length(lats))
defDim(newds, "lon", length(lons))
defDim(newds, "time", length(times))
v = defVar(newds, "fapar", Float32, ("lon", "lat", "time"))

la = defVar(newds, "lat", Float32, ("lat",))
lo = defVar(newds, "lon", Float32, ("lon",))
t = defVar(newds, "time", Float32, ("time",))
# Set the attributes of the variables.
la.attrib["units"] = "degrees_north"
la.attrib["standard_name"] = "latitude"
lo.attrib["units"] = "degrees_east"
lo.attrib["standard_name"] = "longitude"
t.attrib["units"] = "seconds since 2009-01-01"
t.attrib["standard_name"] = "time"
t.attrib["calendar"] = "proleptic_gregorian"

v.attrib["units"] = ""
v.attrib["standard_name"] = "FPAR"


# Write the data for each variable out to the nc file
la[:] = lats
lo[:] = lons
t[:] = times
for (i, nf) in enumerate(nc_files)
    @show i
    file = joinpath("nc_data/$(nf)")
    ds = NCDataset(file)
    tmp = ds["Band1"][:, :] .* 0.01;
    qc = ds["Band2"][:, :];
    tmp[tmp .> 1 .&& ((qc .!= 0) .|| (qc .!== 8))] .= NaN;
    v[:, :, i] .= tmp
    close(ds)
end
close(newds)
