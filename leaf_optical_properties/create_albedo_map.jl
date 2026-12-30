using Statistics
using StatsBase
using NCDatasets
using Random
import ClimaLand.Parameters as LP
using ClimaLand: Artifacts
using Dates
using ClimaAnalysis
year = 2009
using JLD2
using Flux
using NCDatasets
using CairoMakie
include("models.jl")
vcmax25_data_path = "vcmax25_8d_average.nc"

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
ann_a0 = ds["a0_annual"][:, :]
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
# The clipping below was done prior to computing means and variances
ann_precip .= log10.(ann_precip)
outlier = ann_precip .> 5.5
ann_precip[outlier] .= 5.5
tree_share[isnan.(tree_share)] .= 0
gs_vpd .= log10.(gs_vpd)
vc .= max.(vc, 2.85e-7)
vc .= log10.(vc)
# Now load in scales and shifts and apply
# furthermore, much of the world will be out of sample, but the tree share should be NaN there
# We need to figure out how to gracefully return fapar of 0 in these areas, return soil albedo 
# might be OK because LAI will be zero
@load "model.jld2" mRT x̄_train σ_train max_train min_train features
x = zeros(6, 360, 180)
x[1, :, :] .= f0
x[2, :, :] .= ann_precip
x[3, :, :] .= tree_share
x[4, :, :] .= gs_vpd
x[5, :, :] .= gs_length
x[6, :, :] .= vc
x̄_train = permutedims(x̄_train, (2, 1))
σ_train = permutedims(σ_train, (2, 1))
x .= (x .- x̄_train) ./ σ_train

L1 = leakyrelu.(mapslices(x -> mRT.a_w1 * x + mRT.a_b1, x, dims = 1));
α = sigmoid(mapslices(x -> mRT.a_w2 * x + mRT.a_b2, L1, dims = 1))
fig, ax, hm = heatmap(α[2, :, :])
Colorbar(fig[1, 2], hm)
save("global_nir_leaf.png", fig)
fig, ax, hm = heatmap(α[1, :, :])
Colorbar(fig[1, 2], hm)
save("global_par_leaf.png", fig)
sum_fvh = sigmoid(mRT.sum_fvh)
fh = sigmoid(mRT.fh) .* sum_fvh
K_diff = relu(mRT.Kdiff)
μ = collect(0.01:0.01:1)
G = @. fh * μ + (1-sum_fvh) * 1/2 + (sum_fvh - fh) * 2/π * sin(acos(μ))
K_dir = min.(G ./ μ, 100.0f0)
fig = Figure()
ax = Axis(fig[1, 1], xlabel = "Cosine(Z)", ylabel = "K_dir")
lines!(ax, acos.(μ) .* (180/π), K_dir[:])
ylims!(ax, (0, 3))
save("direct_extinction.png", fig)

newds = NCDataset("leaf_optical_properties.nc", "c")
defDim(newds, "lat", length(modis_lat))
defDim(newds, "lon", length(modis_lon))
v1 = defVar(newds, "par_albedo", Float32, ("lon", "lat"))
v2 = defVar(newds, "nir_albedo", Float32, ("lon", "lat"))
la = defVar(newds, "lat", Float32, ("lat",))
lo = defVar(newds, "lon", Float32, ("lon",))

la.attrib["units"] = "degrees_north"
la.attrib["standard_name"] = "latitude"
lo.attrib["units"] = "degrees_east"
lo.attrib["standard_name"] = "longitude"
v1.attrib["units"] = ""
v1.attrib["standard_name"] = "Leaf PAR albedo"
v2.attrib["units"] = ""
v2.attrib["standard_name"] = "Leaf NIR albedo"

la[:] = modis_lat
lo[:] = modis_lon

v1[:, :] .= α[1, :, :]
v2[:, :] .= α[2, :, :]

close(newds)
