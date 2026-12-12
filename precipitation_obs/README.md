# Precipitation data from GPCP Version 3.3

This artifact contains monthly mean precipitation from the Global Precipitation Climatology
Project (GPCP) Version 3.3, from the NOAA Climate Data Record (CDR) [Precipitation - GPCP
Monthly](https://www.ncei.noaa.gov/metadata/geoportal/rest/metadata/item/gov.noaa.ncdc:C01725/html)
spanning from January 1983 to November 2025.

## Usage

To recreate the artifact, run from this directory

```bash
julia --project -e 'using Pkg; Pkg.instantiate()'
julia --project create_artifact.jl
```

This needs about 4.6 GB of free disk space.

## Data Specifications

### Temporal Coverage

- Monthly values 1983/01 through 2025/11
- Each time is the first day of the month

### Spatial Coverage

- 89.75S - 89.75N, 179.75W - 179.75E
- 0.5 degree latitude x 0.5 degree longitude global grid (720 x 360)

### Files

- This artifact contains one file, `precip.mon.mean.nc`, with the variables
  `precip`, `lon`, `lat`, `time` and `time_bnds`.

### Description

The following description is taken directly from the
[NCEI](https://www.ncei.noaa.gov/metadata/geoportal/rest/metadata/item/gov.noaa.ncdc:C01725/html):

The Global Precipitation Climatology Project (GPCP) consists of monthly satellite-gauge and
associated precipitation error estimates and covers the period January 1983 to the present.
For GPCP V3 monthly precipitation, the primary outputs include combined satellite-gauge
precipitation rate, combined satellite-gauge precipitation random error, multi-satellite
precipitation, wind-loss adjusted gauge precipitation, and probability of liquid phase,
among others. The product is archived on a 0.5-degree global grid.

### Variables

#### precip

- **long_name**: combined satellite-gauge precipitation
- **Dimensions**: lon × lat × time
- **Datatype**: Union{Missing, Float32}
- **units**: mm/day
- **_FillValue**: -99999

`precip` is `sat_gauge_precip` from the source files, renamed to keep the variable name of
the previous version of this artifact. Its type, values and attributes are unchanged, apart
from reordering the latitudes. The other attributes come from the first monthly file,
except:

- `RangeEndingDate` and the `end_date` of `time`, which are set to the end of the whole period,
- `GranuleID`, `ProductionDateTime` and `Dataset_Release_Date`, which differ between the
  monthly files and are removed,
- `history`, which is added and names the first and last monthly files.

## Citations and Usage Restrictions

This data is in the public domain and may be used freely, as long as you do not claim it as
your own, use in it a manner that implies affiliation with NOAA, or modify it and present it
as official government data. The NOAA also requests that they be acknowledged when the data
is used in documents or publications using this data.

### Citation

Cite as: Adler, Robert; Gu, Guojun; Behrangi, Ali; Huffman, George; Bolvin, David; Nelkin, Eric; and NOAA CDR Program. 2025. NOAA Climate Data Record (CDR) of the Global Precipitation Climatology Project (GPCP) Monthly Version 3.3. [indicate subset used]. National Centers for Environmental Information. https://doi.org/10.25921/bw8h-xr11. Accessed [date].
