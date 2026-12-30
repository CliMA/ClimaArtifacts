using Statistics
using StatsBase
using NCDatasets
using CSV
using Random
using Insolation
import ClimaLand.Parameters as LP
using ClimaLand: Artifacts
using Dates
using ClimaAnalysis
import Insolation.Parameters as IP
using DataFrames

vcmax25_data_path = "vcmax25_8d_average.nc"
swc_path = "rswc_8d_average.nc"
year = 2009
~isdir("appended_data") ? mkdir("appended_data") : nothing
function nan_percentile(x, p)
    valid = .~isnan.(x)
    if sum(valid) > 10
        return percentile(x[valid], p)
    elseif sum(valid) > 1
        return median(x[valid])
    else
        return NaN
    end
end
# Get MODIS data lat and long grid; all of the predictors need to be on the same grid.
modis_dir = "./MODIS/daily_1deg/"
modis_files = readdir(modis_dir)
ds = NCDataset(joinpath(modis_dir, modis_files[1]))
modis_lat = ds["lat"][:];
modis_lon = ds["lon"][:];
close(ds)


# Read in some other fields from net cdf that could be useful predictors
data_path = Artifacts.optimal_lai_initial_conditions_path()
ds = NCDataset(data_path)
gs_length = ds["gsl"][:, :]
gs_vpd = ds["vpd_gs"][:, :]
ann_precip = ds["precip_annual"][:, :]
f0 = ds["f0"][:, :]
x_nc = ds["lon"][:]
y_nc = ds["lat"][:]
@assert x_nc ≈ modis_lon
@assert y_nc ≈ modis_lat
close(ds)


data_path = Artifacts.clm_tree_share_path()
tree_share_var = ClimaAnalysis.OutputVar(data_path, "tree_share")
tree_share_var = ClimaAnalysis.shift_longitude(tree_share_var, -180.0, 180.0)
tree_share_var = ClimaAnalysis.resampled_as(
    tree_share_var;
    nan_threshold = 0.99,
    lon = modis_lon,
    lat = modis_lat,
)
tree_share = tree_share_var.data
x_nc = tree_share_var.dims["lon"]
y_nc = tree_share_var.dims["lat"]
@assert x_nc ≈ modis_lon
@assert y_nc ≈ modis_lat

ds = NCDataset(vcmax25_data_path)
vc = mapslices(x -> nan_percentile(x, 0.5), ds["vcmax25"][:, :, :], dims = 1)[1, :, :];
x_nc = ds["lon"][:]
y_nc = ds["lat"][:]
@assert x_nc ≈ modis_lon
@assert y_nc ≈ modis_lat
close(ds)

# Time Varying - LAI; Diffuse fraction, Zenith angle at local noon, soil albedo, Fapar
fapar_path = "./HiQ_fapar/hiq_fapar.nc"
fpar_var0 = ClimaAnalysis.OutputVar(fapar_path, "fapar")
fpar_var = ClimaAnalysis.resampled_as(fpar_var0; lon = modis_lon, lat = modis_lat)
fpar_data = fpar_var.data;
fpar_dates = Second.(fpar_var.dims["time"]) .+ DateTime(2009)

swc_data = NCDataset(swc_path)
@assert swc_data["lon"][:] ≈ modis_lon
@assert swc_data["lat"][:] ≈ modis_lat
swc_dates = swc_data["time"][:]
swc_top =
    swc_data["rswc"][swc_dates .> DateTime(2008).&&swc_dates .< DateTime(2010), :, :, 15];
swc_dates = swc_dates[swc_dates .> DateTime(2008).&&swc_dates .< DateTime(2010)]
swc_top = permutedims(swc_top, (2, 3, 1))
close(swc_data)

clm_albedo_path = joinpath(Artifacts.clm_data_folder_path(), "soil_properties_map.nc")
par_dry_var0 = ClimaAnalysis.OutputVar(clm_albedo_path, "PAR_albedo_dry")
nir_dry_var0 = ClimaAnalysis.OutputVar(clm_albedo_path, "NIR_albedo_dry")
par_wet_var0 = ClimaAnalysis.OutputVar(clm_albedo_path, "PAR_albedo_wet")
nir_wet_var0 = ClimaAnalysis.OutputVar(clm_albedo_path, "NIR_albedo_wet")
par_dry_var0 = ClimaAnalysis.shift_longitude(par_dry_var0, -180.0, 180.0)
par_wet_var0 = ClimaAnalysis.shift_longitude(par_wet_var0, -180.0, 180.0)
nir_dry_var0 = ClimaAnalysis.shift_longitude(nir_dry_var0, -180.0, 180.0)
nir_wet_var0 = ClimaAnalysis.shift_longitude(nir_wet_var0, -180.0, 180.0)

par_dry = ClimaAnalysis.resampled_as(par_dry_var0; lon = modis_lon, lat = modis_lat).data
par_wet = ClimaAnalysis.resampled_as(par_wet_var0; lon = modis_lon, lat = modis_lat).data
nir_dry = ClimaAnalysis.resampled_as(nir_dry_var0; lon = modis_lon, lat = modis_lat).data
nir_wet = ClimaAnalysis.resampled_as(nir_wet_var0; lon = modis_lon, lat = modis_lat).data
era5_ncdata_path = Artifacts.find_era5_year_paths(DateTime(year), DateTime(year))[1]

function compute_diffuse_fraction(total, direct)
    diff = max(total - direct, Float32(0))
    return min(diff / (total + eps(Float32)), Float32(1))
end
function compute_diffuse_fraction_broadcasted(total, direct)
    return @. compute_diffuse_fraction(total, direct)
end

msdwswrf_var = ClimaAnalysis.OutputVar(era5_ncdata_path, "msdwswrf")
msdwswrf_var = ClimaAnalysis.shift_longitude(msdwswrf_var, -180.0, 180.0)
msdwswrf_var = ClimaAnalysis.resampled_as(
    msdwswrf_var;
    nan_threshold = 0.99,
    lon = modis_lon,
    lat = modis_lat,
)
msdwswrf = msdwswrf_var.data;
msdrswrf_var = ClimaAnalysis.OutputVar(era5_ncdata_path, "msdrswrf")
msdrswrf_var = ClimaAnalysis.shift_longitude(msdrswrf_var, -180.0, 180.0)
msdrswrf_var = ClimaAnalysis.resampled_as(
    msdrswrf_var;
    nan_threshold = 0.99,
    lon = modis_lon,
    lat = modis_lat,
)
msdrswrf = msdrswrf_var.data;
era5_times = msdrswrf_var.dims["time"][:];
era5_dates = Second.(era5_times) .+ DateTime(msdrswrf_var.attributes["start_date"])
diffuse_fraction = compute_diffuse_fraction_broadcasted(msdwswrf, msdrswrf);
f_diff_times = msdrswrf_var.dims["time"][:];
lai_path = Artifacts.modis_lai_multiyear_paths(;
    context = nothing,
    start_date = DateTime(year),
    stop_date = DateTime(year),
)[1]
lai_var = ClimaAnalysis.OutputVar(lai_path, "lai")
lai_var = ClimaAnalysis.resampled_as(
    lai_var;
    nan_threshold = 0.99,
    lon = modis_lon,
    lat = modis_lat,
)
lai = lai_var.data;
lai_times = lai_var.dims["time"][:];
lai_dates = Second.(lai_times) .+ DateTime(year)
FT = Float32
toml_dict = LP.create_toml_dict(FT)
insol_params = LP.LandParameters(toml_dict).insol_params
zenith_only = (args...) -> Insolation.insolation(args...).μ # args

function interpolate(x, xt, t) # x = matrix, xt = vector; t = scalar
    early = sum(t .<= xt) == length(xt) # before or eq first date in data
    late = sum(t .>= xt) == length(xt) # after or eq last date in data

    if early
        return x[:, :, 1]
    elseif late
        return x[:, :, end]
    else
        id1 = findlast(t .> xt)[1]
        id2 = findfirst(t .< xt)[1]
        if id2 - 1 == id1+1
            return x[:, :, id2-1]
        else # interpolate
            w1 = (xt[id2] - t)/(xt[id2] - xt[id1])
            w2 = (t - xt[id1])/(xt[id2] - xt[id1])
            return (x[:, :, id2] .* w2 + x[:, :, id1] .* w1)
        end
    end
end
function find_nearest_time_index(d, xd)
    return findmin(abs.(d .- xd))[2]
end
function local_noon_value!(output, x, xd, local_noon, doy) # x = matrix, local_noon = vector; doy = datetime
    tid = find_nearest_time_index.(doy .+ local_noon, Ref(xd))
    for j = 1:180
        for i = 1:360
            output[i, j] = x[i, j, tid[i, j]]
        end
    end
    return output
end
output = zeros(360, 180);
daily_μs = zeros(180, 24);
seconds_in_a_day = IP.day(insol_params)
local_noon = @. Second(round(seconds_in_a_day * (FT(1 / 2) - modis_lon / 360)))
local_noon = repeat(local_noon, 1, 180)

#Assemble training data
for file in modis_files
    @show file
    ds = NCDataset(joinpath(modis_dir, file))
    doy = split(split(file, "_")[end], ".nc")[1]
    yr = doy[1:4]
    month = doy[5:6]
    day = doy[7:8]
    doy = DateTime(yr) + Month(month) + Day(day) - Month(1) - Day(1)
    lai_date = interpolate(lai, lai_dates, doy)
    swc_date = interpolate(swc_top, swc_dates, doy)
    fpar_date = interpolate(fpar_data, fpar_dates, doy)
    alpha_par_ground = @. (1 - swc_date) * par_dry + swc_date * par_wet
    alpha_nir_ground = @. (1 - swc_date) * nir_dry + swc_date * nir_wet

    for i = 1:24
        daily_μs[:, i] .=
            max.(zenith_only.(doy+Hour(i), modis_lat, FT(0), insol_params), eps(Float32))
    end
    local_noon_μ = transpose(repeat(maximum(daily_μs, dims = 2), 1, 360));
    local_noon_value!(output, diffuse_fraction, era5_dates, local_noon, doy)
    ds_new = NCDataset("appended_data/$(file)", "c")
    write(ds_new, ds)
    v = defVar(ds_new, "local_noon_μ", local_noon_μ, ("lon", "lat"))
    v.attrib["units"] = ""
    v.attrib["long_name"] = "cosine of zenith at local noon"

    v2 = defVar(ds_new, "f_diff", output, ("lon", "lat"))
    v2.attrib["units"] = ""
    v2.attrib["long_name"] = "Diffuse fraction at local noon from ERA5"

    v3 = defVar(ds_new, "LAI", lai_date, ("lon", "lat"))
    v3.attrib["units"] = ""
    v3.attrib["long_name"] = "Interpolated LAI on date"

    v4 = defVar(ds_new, "fapar", fpar_date, ("lon", "lat"))
    v4.attrib["units"] = ""
    v4.attrib["long_name"] = "Estimated FAPAR (HiQ)"

    v5 = defVar(ds_new, "gs_length", gs_length, ("lon", "lat"))
    v5.attrib["units"] = "Days"
    v5.attrib["long_name"] = "Growing season length"

    v6 = defVar(ds_new, "gs_vpd", gs_vpd, ("lon", "lat"))
    v6.attrib["units"] = ""
    v6.attrib["long_name"] = "Growing season VPD"

    v7 = defVar(ds_new, "vcmax25", vc, ("lon", "lat"))
    v7.attrib["units"] = ""
    v7.attrib["long_name"] = "90th percentile vcmax25"

    v8 = defVar(ds_new, "tree_share", tree_share, ("lon", "lat"))
    v8.attrib["units"] = ""
    v8.attrib["long_name"] = "Tree share"

    v9 = defVar(ds_new, "f0", f0, ("lon", "lat"))
    v9.attrib["units"] = ""
    v9.attrib["long_name"] = "Aridity measure"

    v10 = defVar(ds_new, "ann_precip", ann_precip, ("lon", "lat"))
    v10.attrib["units"] = "tbd"
    v10.attrib["long_name"] = "Annual precipitation"

    v11 = defVar(ds_new, "par_albedo", alpha_par_ground, ("lon", "lat"))
    v11.attrib["units"] = ""
    v11.attrib["long_name"] = "Albedo of ground in PAR band"

    v12 = defVar(ds_new, "nir_albedo", alpha_nir_ground, ("lon", "lat"))
    v12.attrib["units"] = ""
    v12.attrib["long_name"] = "Albedo of ground in NIR band"

    close(ds_new)
end

gridded_longitude = repeat(Float32.(modis_lon), 1, 180);
gridded_latitude = transpose(repeat(Float32.(modis_lat), 1, 360));
# Now read in these NC files and remove points with snow, LAI less than a certain value
new_modis_dir = "appended_data"
new_modis_files = readdir(new_modis_dir)
df = DataFrame()
for file in new_modis_files
    @show findall(new_modis_files .== file)[1]
    ds = NCDataset(joinpath(new_modis_dir, file))
    snow_pct = ds["snow_pct"][:, :]
    snow_pct[ismissing.(snow_pct)] .= NaN
    to_keep =
        .~isnan.(snow_pct) .&&
        (snow_pct .< 1) .&&
        (ds["LAI"][:, :] .> 2) .&&
        (.~isnan.(ds["gs_tair"][:, :])) .&&
        (.~isnan.(ds["fapar"][:, :])) .&&
        (.~isnan.(ds["f0"][:, :]))
    if file == new_modis_files[1]
        fdiff = ds["f_diff"][:, :][to_keep]
        df[!, "blue_sky_nir"] =
            ds["bsa_nir"][:, :][to_keep] .* (1 .- fdiff) .+
            fdiff .* ds["wsa_nir"][:, :][to_keep]
        df[!, "blue_sky_vis"] =
            ds["bsa_vis"][:, :][to_keep] .* (1 .- fdiff) .+
            fdiff .* ds["wsa_vis"][:, :][to_keep]
        df[!, "lai"] = ds["LAI"][:, :][to_keep]
        df[!, "μ"] = ds["local_noon_μ"][:, :][to_keep]
        df[!, "f_diff"] = ds["f_diff"][:, :][to_keep]
        df[!, "fapar"] = ds["fapar"][:, :][to_keep]
        df[!, "gs_length"] = ds["gs_length"][:, :][to_keep]
        df[!, "gs_vpd"] = ds["gs_vpd"][:, :][to_keep]
        df[!, "vcmax25"] = ds["vcmax25"][:, :][to_keep]
        df[!, "tree_share"] = ds["tree_share"][:, :][to_keep]
        df[!, "f0"] = ds["f0"][:, :][to_keep]
        df[!, "ann_precip"] = ds["ann_precip"][:, :][to_keep]
        df[!, "a_par_g"] = ds["par_albedo"][:, :][to_keep]
        df[!, "a_nir_g"] = ds["nir_albedo"][:, :][to_keep]
        df[!, "lat"] = gridded_latitude[to_keep]
        df[!, "lon"] = gridded_longitude[to_keep]
    else
        df2 = DataFrame()
        fdiff = ds["f_diff"][:, :][to_keep]
        df2[!, "blue_sky_nir"] =
            ds["bsa_nir"][:, :][to_keep] .* (1 .- fdiff) .+
            fdiff .* ds["wsa_nir"][:, :][to_keep]
        df2[!, "blue_sky_vis"] =
            ds["bsa_vis"][:, :][to_keep] .* (1 .- fdiff) .+
            fdiff .* ds["wsa_vis"][:, :][to_keep]
        df2[!, "lai"] = ds["LAI"][:, :][to_keep]
        df2[!, "μ"] = ds["local_noon_μ"][:, :][to_keep]
        df2[!, "f_diff"] = ds["f_diff"][:, :][to_keep]
        df2[!, "fapar"] = ds["fapar"][:, :][to_keep]
        df2[!, "gs_length"] = ds["gs_length"][:, :][to_keep]
        df2[!, "gs_vpd"] = ds["gs_vpd"][:, :][to_keep]
        df2[!, "vcmax25"] = ds["vcmax25"][:, :][to_keep]
        df2[!, "tree_share"] = ds["tree_share"][:, :][to_keep]
        df2[!, "f0"] = ds["f0"][:, :][to_keep]
        df2[!, "ann_precip"] = ds["ann_precip"][:, :][to_keep]
        df2[!, "a_par_g"] = ds["par_albedo"][:, :][to_keep]
        df2[!, "a_nir_g"] = ds["nir_albedo"][:, :][to_keep]
        df2[!, "lat"] = gridded_latitude[to_keep]
        df2[!, "lon"] = gridded_longitude[to_keep]
        df = vcat(df, df2)
    end
    close(ds)
end
# log10 of precip, gs_vpd
# clip vcmax25 to 2.85e-7 (1 percentile), take log
# clip elevation to 1, take log
df[!, "ann_precip"] .= log10.(df[!, "ann_precip"])
outlier = df[!, "ann_precip"] .> 5.5
df[outlier, "ann_precip"] .= 5.5
df[!, "gs_vpd"] .= log10.(df[!, "gs_vpd"])

df[!, "vcmax25"] .= max.(df[!, "vcmax25"], 2.85e-7)
df[!, "vcmax25"] .= log10.(df[!, "vcmax25"])

shuffled_df = shuffle(df)
CSV.write("output.csv", shuffled_df, delim = ",")
