# Land topography statistics

`land_topography_statistics.nc` contains three `Float64` fields on a global
5′ grid (4320 × 2160 cell centers, east from 180°W and north from 90°S):

- `land_fraction` (0–1): fraction of tile area contributing elevations.
- `mean_elevation` (m): area-weighted mean land elevation.
- `elevation_variance` (m²): area-weighted population variance over land.

Each tile combines 5 × 5 one-arcminute pixels. A valid elevation contributes
if the land mask is 1 and either the elevation is positive or the IMERG water
fraction is below 50%. IMERG does not resolve Lake Baikal's steep shores, so
we also exclude the four-connected region below 456 m containing the lake's
deepest pixel (108.125°E, 53.292°N). Both moments are zero in empty tiles.

For a coarser grid, weight each tile by its area of overlap times
`land_fraction`. Combine the within-tile variance and the variance of the
tile means **before** taking the square root. Interpolating standard
deviations alone loses the relief between tiles.

## Reproduce

From this directory, run `julia +1.13 --project=. -e 'using Pkg; Pkg.instantiate()'`
then `julia +1.13 --project=. create_artifact.jl`. The recipe resolves the three
source artifacts from their sibling directories. It installs the result in
the Julia depot, writes `land_topography_statistics.tar.gz` in the working
directory and reports the artifact tree hash and archive SHA-256. Compare
rebuilds by tree hash. The SHA-256 in `OutputArtifacts.toml` is specific to
the published archive, including its compression and tar metadata.

## Sources and attribution

- NOAA National Centers for Environmental Information (2022),
  [ETOPO 2022 15 Arc-Second Global Relief Model](https://doi.org/10.25921/fd45-gt74)
  (public domain), [60″ ice-surface elevation](../earth_orography) and the
  derived [60″ land mask](../landsea_mask).
- NASA GPM, [IMERG land–sea mask](../imerg_landsea_mask), under the
  [NASA open data policy](https://www.earthdata.nasa.gov/engage/open-data-services-software-policies/data-use-guidance).
