using NCDatasets
using Pkg.Artifacts: ensure_artifact_installed, create_artifact, archive_artifact

function source(folder, name, file)
    toml = joinpath(@__DIR__, "..", folder, "OutputArtifacts.toml")
    return joinpath(ensure_artifact_installed(name, toml), file)
end

# A missing elevation must not connect otherwise separate drainage basins.
const ETOPO_FILL = -99999.0f0
valid_elevation(h) = isfinite(h) && h != ETOPO_FILL

# Each 5′ tile contains 5 × 5 ETOPO pixels. Weights are proportional to
# spherical pixel area; the common longitude width cancels in all ratios.
function tile_statistics(z, land, water, w, rows, cols)
    area = weight = μ = m2 = 0.0
    for j in rows, i in cols
        area += w[j]
        land[i, j] == 1 || continue
        h = Float64(z[i, j])
        valid_elevation(h) || continue
        # IMERG starts at 0° and spans six ETOPO pixels per axis.
        x = mod(cld(i, 6) - 1 + 1800, 3600) + 1
        h > 0 || 0 <= water[x, cld(j, 6)] < 50 || continue
        # Weighted online variance, including the between-pixel differences.
        total = weight + w[j]
        δ = h - μ
        m2 += (w[j] * weight / total) * δ^2
        μ += (w[j] / total) * δ
        weight = total
    end
    return weight / area, μ, iszero(weight) ? 0.0 : m2 / weight
end

# Remove Lake Baikal from the land mask. The lake is narrow enough that IMERG
# puts parts of its bed, which reaches 1180 m below sea level, under 50% water.
# It is the connected region below the 456 m lake surface around its deepest
# point.
function remove_baikal!(land, z)
    start = CartesianIndex(17288, 8598) # 108.125°E, 53.292°N
    @assert land[start] == 1 && valid_elevation(z[start]) && z[start] < -1000
    steps = CartesianIndex.(((1, 0), (-1, 0), (0, 1), (0, -1)))
    land[start] = 0
    stack = [start]
    n = 1
    while !isempty(stack)
        pixel = pop!(stack)
        for step in steps
            next = pixel + step
            land[next] == 1 && valid_elevation(z[next]) && z[next] < 456 ||
                continue
            land[next] = 0
            push!(stack, next)
            n += 1
        end
    end
    @assert 15_000 < n < 16_000 # The lake covers 31 700 km².
end

function build(path, etopo, mask, imerg)
    # The two ETOPO rasters are co-indexed to within half a pixel. IMERG has
    # one duplicate column on either side of its periodic longitude axis.
    for (axis, origin, n) in (("lon", -180, 21600), ("lat", -90, 10800))
        centers = origin .+ ((1:n) .- 0.5) ./ 60
        @assert maximum(abs, etopo[axis][:] .- centers) < 1e-8
        @assert maximum(abs, mask[axis][:] .- centers) < 1 / 120
    end
    @assert imerg["lon"][:] ≈ -0.05:0.1:360.05
    @assert imerg["lat"][:] ≈ -89.95:0.1:89.95
    water = coalesce.(imerg["landseamask"][2:end-1, :], NaN32)
    z = etopo["z"].var[:, :]
    land = mask["landsea"].var[:, :]
    @assert size(z) == size(land) == (21600, 10800)
    @assert size(water) == (3600, 1800)
    @assert etopo["z"].attrib["_FillValue"] == ETOPO_FILL
    remove_baikal!(land, z)
    w = [sind(min(90, y + 1 / 120)) - sind(max(-90, y - 1 / 120))
         for y in etopo["lat"][:]]
    nx, ny = size(z) .÷ 5
    fraction, mean, variance = ntuple(_ -> zeros(nx, ny), 3)
    for j in 1:ny, i in 1:nx
        fraction[i, j], mean[i, j], variance[i, j] =
            tile_statistics(z, land, water, w, (5j - 4):5j, (5i - 4):5i)
    end
    @assert all(x -> 0 <= x <= 1, fraction) && all(isfinite, mean)
    @assert all(x -> isfinite(x) && x >= 0, variance)
    NCDataset(path, "c") do ds
        for (name, n, units) in (("lon", nx, "degrees_east"), ("lat", ny, "degrees_north"))
            defDim(ds, name, n)
            coord = defVar(ds, name, Float64, (name,); attrib = ("units" => units,))
            coord[:] = ((1:n) .- (n + 1) / 2) ./ 12
        end
        for (name, data, units) in (("land_fraction", fraction, "1"),
                                    ("mean_elevation", mean, "m"),
                                    ("elevation_variance", variance, "m2"))
            v = defVar(ds, name, Float64, ("lon", "lat"); deflatelevel = 4,
                       shuffle = true, attrib = ("units" => units,))
            v[:, :] = data
        end
    end
end

function main()
    name = basename(@__DIR__)
    etopo = source("earth_orography", "earth_orography_60arcseconds",
                   "ETOPO_2022_v1_60s_N90W180_surface.nc")
    mask = source("landsea_mask", "landsea_mask_60arcseconds", "landsea_mask.nc")
    imerg = source("imerg_landsea_mask", "imerg_landsea_mask", "IMERG_land_sea_mask.nc")
    hash = create_artifact() do dir
        NCDataset(etopo) do de
            NCDataset(mask) do dm
                NCDataset(imerg) do di
                    build(joinpath(dir, "$name.nc"), de, dm, di)
                end
            end
        end
    end
    sha256 = archive_artifact(hash, "$name.tar.gz")
    @info "Created $name.tar.gz" hash sha256
end

abspath(PROGRAM_FILE) == (@__FILE__) && main()
