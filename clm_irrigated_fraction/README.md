# Irrigated crop fraction of the CLM5 surface data

This artifact holds the fraction of the land under irrigated crops in the CLM5 surface
data for the year 2000:

| File | Grid | Content |
|---|---|---|
| `clm_irrigated_fraction.nc` | 0.9° × 1.25° (288 × 192) | `irrigated_fraction(lon, lat)`: fraction of the land under irrigated crops, NaN over ocean |

## Method

The map comes from `surfdata_0.9x1.25_16pfts__CMIP6_simyr2000_c170616.nc`, from the
[CESM input data repository](https://svn-ccsm-inputdata.cgd.ucar.edu/trunk/inputdata/lnd/clm2/surfdata_map/)
(see also the `clm_data` artifact). In this 16-PFT surface data, the crop land unit
(`PCT_CROP`, percent of the land) holds two crop functional types (`PCT_CFT`, percent of
the crop land unit): the rainfed (cft 15) and the irrigated (cft 16) generic C3 crop. The
irrigated fraction is

    irrigated_fraction = PCT_CROP / 100 × PCT_CFT[cft = 16] / 100

where `LANDFRAC_PFT > 0`, and NaN elsewhere. Of the 22,648 land cells, 4,245 have
irrigated crops, up to 83 % of their land; weighted by the land area of each cell
(`AREA × LANDFRAC_PFT`), the irrigated crops cover 2.28 million km².

## Creating the artifact

```
julia --project create_artifact.jl
```

The script downloads the surface data (500 MB), unless the environment variable
`CLM_SURFDATA` gives a local copy, and checks its SHA-256.

## References

- Lawrence, D. M., et al. (2019). The Community Land Model Version 5: Description of new
  features, benchmarking, and impact of forcing uncertainty. *Journal of Advances in
  Modeling Earth Systems*, 11, 4245–4287. https://doi.org/10.1029/2018MS001583
