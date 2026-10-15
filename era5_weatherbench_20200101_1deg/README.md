# ERA5 / GPCP / IMERG / WeatherBench2 verification data for 2020-01-01 (1 degree)

This folder builds the reference data for a WeatherBench-style check of a
10-day coupled ClimaCoupler/ClimaAtmos forecast that starts at
2020-01-01 00Z. The files contain:

- ERA5 pressure-level snapshots at 00Z
- ERA5 daily means of surface and top-of-atmosphere fields
- GPCP and IMERG daily precipitation
- RMSE and bias of the HRES and GraphCast forecasts from WeatherBench2 (WB2), to use as reference scores

All gridded files are on a regular 1 degree grid and follow ClimaAtmos
diagnostic names, units and sign conventions, so model output can be compared
directly.

> **Status: this data is not an uploaded artifact yet.** There is no
> `OutputArtifacts.toml` and no Artifacts.toml entry. The files are only on
> NCAR Derecho at
> `/glade/campaign/univ/ucit0011/cchristo/wxquest_data/ci_verification/20200101`.
> Before any CI job (for example on the Caltech cluster) can use them, they
> must be copied to that machine or uploaded and registered as an artifact.

## Usage

The script reads the NCAR RDA archive directly, so it must run on NCAR
Derecho or Casper (the campaign storage must be mounted). It does not
download anything.

```bash
module load conda
conda activate npl-2026a   # any env with numpy, pandas, xarray, netCDF4, zarr, dask
python create_verification_data.py all --outdir <output directory>
```

Each step can also run on its own: `pl`, `sfc`, `gpcp`, `imerg`, `wb2`, `check`.
`check` prints global means, NaN counts and time stamps (and the 60S-60N
mean for `pr`). On Derecho the
steps were run as separate jobs on the `develop` queue (2 cores, 40 to
80 GB memory, under 1 hour each), for example:

```bash
qcmd -A <account> -q develop -l walltime=01:00:00 -l select=1:ncpus=2:mem=80GB -- \
    conda run -n npl-2026a python create_verification_data.py sfc
```

The default output directory is the Derecho path above. You can override the
input locations with the environment variables `RDA_ROOT` (default
`/glade/campaign/collections/rda/data`) and `WB2_ROOT`.

## Requirements

- Python >= 3.10 with numpy, pandas, xarray, netCDF4, zarr and dask
  (see [`requirements.txt`](requirements.txt))
- Read access to the NCAR RDA campaign collection and to the WB2 zarr stores
- About 250 MB of free disk space for the outputs

## Sources

| Data | Source |
|---|---|
| ERA5 pressure-level analysis | NCAR RDA ds633.0, `d633000/e5.oper.an.pl` (0.25 degree, hourly) |
| ERA5 single-level analysis | NCAR RDA ds633.0, `d633000/e5.oper.an.sfc` (`sp tcc tclw tciw tcwv skt cape`) |
| ERA5 mean rates and fluxes | NCAR RDA ds633.0, `d633000/e5.oper.fc.sfc.meanflux` (06Z and 18Z forecasts, forecast hours 1 to 12) |
| GPCP | GPCP v3.2 daily, 0.5 degree (`GPCPDAY_L3_YYYYMMDD_V3.2.nc4`), NCAR RDA d728009, `gpcp_v3.2_daily/2020/` |
| IMERG | GPM IMERG V07B Final daily, 0.1 degree (`3B-DAY.MS.MRG.3IMERG.YYYYMMDD-S000000-E235959.V07B.nc4`, variable `precipitation`), NCAR RDA d734000, `gpm_3imergdf_v07/2020/01/` |
| WB2 forecasts and truth | WeatherBench2 1.5 degree zarr subsets (from `gs://weatherbench2/datasets/{hres,graphcast,era5}` at 240x121 with poles): `hres/20200101_00Z.zarr`, `graphcast/20200101_00Z.zarr`, `era5/20200101_00Z_valid_times.zarr` under `/glade/campaign/univ/ucit0011/cchristo/wxquest_data/weatherbench2/1p5deg` |

## Output dataset

The files below are in
`/glade/campaign/univ/ucit0011/cchristo/wxquest_data/ci_verification/20200101`
(about 220 MB in total). Every file has the global
attributes `source`, `history` and `created_by`.

### Grid

The grid is regular 1 degree, with cell centres at `lon` = 0.5 to 359.5 and
`lat` = -89.5 to 89.5 (ascending). Source fields are regridded
area-conservatively. Each source value is treated as a cell centred on its
grid point, and the weights are the exact overlap areas on the sphere.
Because the RDA ERA5 grid includes the poles, the weights are fractional at
the edges. Dimensions are ordered `(lon, lat[, pressure_level], time)`. Time
uses CF units (`hours since 2020-01-01 00:00:00`).

### `era5_pl_00z_1deg.nc` (183 MB)

This file holds the 11 ERA5 analyses at 00Z from 2020-01-01T00 to
2020-01-11T00 (lead 0 to 10 days) on 13 pressure levels: 50, 100, 150,
200, 250, 300, 400, 500, 600, 700, 850, 925 and 1000 hPa.

| Name | Units | ERA5 source |
|---|---|---|
| `zg` | m | `z / 9.80665` |
| `ta` | K | `t` |
| `husv` | kg/kg | `q` (water vapour only; ClimaAtmos `hus` is total water, so compare with `husv`) |
| `ua`, `va` | m/s | `u`, `v` |
| `clw`, `cli` | kg/kg | `clwc`, `ciwc` |
| `cl` | % | `cc * 100` |
| `ps` (2D) | Pa | `sp` (single level) |

### `era5_sfc_daily_1deg.nc` (36 MB)

This file holds 10 daily means, one for each day from 2020-01-01 to
2020-01-10. Each time is stamped at the **start** of its 24 h window
(00Z of the day), which matches ClimaAtmos `*_1d_average` output, so model
record `k-1` is the day-`k` mean.

- **Mean-rate fields** (first block of the table): the mean of the 24
  one-hour mean rates covering D 00Z to D+1 00Z. These hours come from three
  forecasts:
  - 01 to 06Z: steps 7 to 12 of the 18Z forecast from the previous day
  - 07 to 18Z: steps 1 to 12 of the 06Z forecast
  - 19 to 24Z: steps 1 to 6 of the 18Z forecast
- **Analysis fields** (`clt lwp iwp prw ts cape`): the mean of the 24 hourly
  analyses from 00Z to 23Z.

| Name | Units | Definition (ERA5 names; ERA5 fluxes are positive downward) |
|---|---|---|
| `pr` | mm/day | `mtpr * 86400`, positive |
| `prc` | mm/day | `mcpr * 86400`, positive |
| `hfls`, `hfss` | W m-2 | `-mslhf`, `-msshf` (positive **upward**, as in ClimaAtmos) |
| `tauu`, `tauv` | Pa | `metss`, `mntss`, ERA5 sign kept (stress on the surface; see the `comment` attribute) |
| `rsdt` | W m-2 | `mtdwswrf` |
| `rsut` | W m-2 | `mtdwswrf - mtnswrf` |
| `rlut` | W m-2 | `-mtnlwrf` |
| `rsds`, `rlds` | W m-2 | `msdwswrf`, `msdwlwrf` |
| `rsus` | W m-2 | `msdwswrf - msnswrf` |
| `rlus` | W m-2 | `msdwlwrf - msnlwrf` |
| `clt` | % | `tcc * 100` |
| `lwp`, `iwp`, `prw` | kg m-2 | `tclw`, `tciw`, `tcwv` |
| `ts` | K | `skt` |
| `cape` | J/kg | `cape` |

All radiative fluxes are positive magnitudes. Near-surface air temperature
(`tas`) and mean sea-level pressure are not included.

### `gpcp_daily_1deg.nc` (1.4 MB)

This file holds `pr` (mm/day), GPCP v3.2 daily precipitation for 2020-01-01
to 2020-01-10. It is regridded conservatively from 0.5 degree to 1 degree,
and each time is stamped at the start of its UTC day.

### `imerg_daily_1deg.nc` (1.7 MB)

This file holds `pr` (mm/day), IMERG V07B Final daily precipitation for
2020-01-01 to 2020-01-10, in the same layout as `gpcp_daily_1deg.nc`. It is
regridded conservatively from 0.1 degree to 1 degree (the source is ordered
`(time, lon, lat)` with `lon` -180 to 180; it is reordered and wrapped to the
grid above). Each time is stamped at the start of its UTC day.

Coverage: the V07 daily product spans 90S to 90N. A small number of
0.1 degree cells at high latitudes are missing (about 0.2% poleward of 60
degrees). They are skipped when averaging, so the 1 degree file has no NaN.
A 1 degree cell would be NaN only if all its 0.1 degree cells were missing.
Poleward of about 60 degrees, over snow and ice, IMERG estimates are much less
reliable: there IMERG is about half of GPCP (60N to 90N: 0.91 vs 1.74 mm/day;
90S to 60S: 0.77 vs 1.02 mm/day). Score against IMERG over 60S to 60N.

Check over 60S to 60N, 10-day mean: IMERG 3.05 mm/day, GPCP 3.05 mm/day.
The daily band means agree within 0.15 mm/day, and the spatial correlation with
GPCP is 0.91.

### `wb2_reference_rmse.csv` (68 kB, 1280 rows)

The columns are `model,var,level_hpa,region,lead_day,rmse,units,bias`. Lines
that start with `#` are metadata. `bias` (forecast minus ERA5, same units as
`rmse`) is the last column, so readers of the first seven columns are unaffected.

- **Models:** `hres` and `graphcast`, both initialised 2020-01-01 00Z.
- **Leads:** 1 to 10 days, verified at 00Z.
- **Truth:** WB2 ERA5 at 1.5 degree.
- **Variables:**
  - `zg` (m), `ta` (K), `husv` (kg/kg), `ua` and `va` (m/s) at 250, 500 and 850 hPa.
  - `pr`: the 24 h accumulation ending at the lead time, in mm/day, with an
    empty `level_hpa`.
- **Weighting:** RMSE and bias are weighted by cos(lat).
- **Regions:** `global`, `tropics` (20S to 20N), `nh_extratropics` (20N to
  90N) and `sh_extratropics` (90S to 20S). The latitude bands include their
  boundaries.

These scores come from one start date. Use them as a sanity reference, not
as a statistically robust benchmark.

## Citation

- Hersbach, H. et al. (2020): The ERA5 global reanalysis. QJRMS 146, 1999-2049.
  ERA5 data from the NCAR RDA (ds633.0), DOI: 10.5065/BH6N-5N20
- Huffman, G.J., Behrangi, A., Bolvin, D.T., Nelkin, E.J. (2022): GPCP Version 3.2
  Daily Precipitation Data Set. NASA GES DISC, DOI: 10.5067/MEASURES/GPCP/DATA305
- Huffman, G.J. et al. (2023): GPM IMERG Final Precipitation L3 1 day 0.1 degree x
  0.1 degree V07. NASA GES DISC, DOI: 10.5067/GPM/IMERGDF/DAY/07
- Rasp, S. et al. (2024): WeatherBench 2: A benchmark for the next generation of
  data-driven global weather models. JAMES 16, e2023MS004019.
