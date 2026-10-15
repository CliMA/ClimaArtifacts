#!/usr/bin/env python3
"""
Build the verification data for a 10-day WeatherBench-style forecast that
starts 2020-01-01 00Z, on a regular 1 degree grid.

Reads raw ERA5 from the NCAR RDA archive (d633000), GPCP v3.2 daily
(d728009), IMERG V07 Final daily (d734000) and local WeatherBench2 (WB2) 1.5 degree zarr stores, and writes

  era5_pl_00z_1deg.nc       ERA5 00Z pressure-level snapshots (+ surface pressure)
  era5_sfc_daily_1deg.nc    ERA5 daily means of surface / TOA fields
  gpcp_daily_1deg.nc        GPCP v3.2 daily precipitation
  imerg_daily_1deg.nc       IMERG V07B Final daily precipitation
  wb2_reference_rmse.csv    RMSE and bias of HRES and GraphCast vs WB2 ERA5

Usage:
  python create_verification_data.py {pl,sfc,gpcp,imerg,wb2,check,all} [--outdir DIR]

See README.md for the full specification.
"""

from __future__ import annotations

import argparse
import calendar
import datetime as dt
import os
import sys
from pathlib import Path

import numpy as np
import pandas as pd
import xarray as xr

SCRIPT = Path(__file__).resolve()
RDA = Path(os.environ.get("RDA_ROOT", "/glade/campaign/collections/rda/data"))
ERA5 = RDA / "d633000"
GPCP = RDA / "d728009/gpcp_v3.2_daily"
IMERG = RDA / "d734000/gpm_3imergdf_v07"
WB2 = Path(os.environ.get(
    "WB2_ROOT", "/glade/campaign/univ/ucit0011/cchristo/wxquest_data/weatherbench2/1p5deg"))
DEFAULT_OUT = "/glade/campaign/univ/ucit0011/cchristo/wxquest_data/ci_verification/20200101"

START = dt.datetime(2020, 1, 1)
NDAYS = 10
HOUR = dt.timedelta(hours=1)
DAY = dt.timedelta(days=1)
G0 = 9.80665
PLEVELS = [50, 100, 150, 200, 250, 300, 400, 500, 600, 700, 850, 925, 1000]
TIME_UNITS = "hours since 2020-01-01 00:00:00"

# 1 degree target grid (cell centres)
LON1 = np.arange(360) + 0.5
LAT1 = np.arange(-90, 90) + 0.5


# ---------------------------------------------------------------------------
# Conservative regridding between regular lat-lon grids
# ---------------------------------------------------------------------------
def _bounds(centres, clip=None):
    """Cell bounds from (regularly spaced) centres."""
    c = np.asarray(centres, dtype=np.float64)
    d = np.median(np.abs(np.diff(c)))  # median: robust to the wrap jump in longitude
    lo, hi = np.minimum(c - d / 2, c + d / 2), np.maximum(c - d / 2, c + d / 2)
    if clip is not None:
        lo, hi = np.clip(lo, *clip), np.clip(hi, *clip)
    return lo, hi


def _overlap(src_lo, src_hi, dst_lo, dst_hi, period=None):
    """W[j, i] = length of overlap of target cell j with source cell i."""
    shifts = [0.0] if period is None else [-period, 0.0, period]
    W = np.zeros((dst_lo.size, src_lo.size))
    for s in shifts:
        lo = np.maximum(dst_lo[:, None], src_lo[None, :] + s)
        hi = np.minimum(dst_hi[:, None], src_hi[None, :] + s)
        W += np.clip(hi - lo, 0.0, None)
    return W


def regrid_weights(src_lat, src_lon):
    """Separable area-conservative weights (W_lat, W_lon) to the 1 degree grid.

    Latitude overlaps are measured in sin(lat) so each cell is weighted by its
    true area on the sphere.
    """
    slo, shi = _bounds(src_lat, clip=(-90, 90))
    dlo, dhi = _bounds(LAT1, clip=(-90, 90))
    Wy = _overlap(np.sin(np.deg2rad(slo)), np.sin(np.deg2rad(shi)),
                  np.sin(np.deg2rad(dlo)), np.sin(np.deg2rad(dhi)))
    src_lon = np.mod(np.asarray(src_lon, dtype=np.float64), 360.0)
    xlo, xhi = _bounds(src_lon)
    dxlo, dxhi = _bounds(LON1)
    Wx = _overlap(xlo, xhi, dxlo, dxhi, period=360.0)
    return Wy, Wx


def regrid(values, Wy, Wx):
    """Regrid (..., nlat_src, nlon_src) -> (..., 180, 360), NaN-aware."""
    x = np.asarray(values, dtype=np.float64)
    m = np.isfinite(x)
    num = Wy @ np.where(m, x, 0.0) @ Wx.T
    den = Wy @ m.astype(np.float64) @ Wx.T
    with np.errstate(invalid="ignore", divide="ignore"):
        out = num / den
    out[den < 1e-12] = np.nan
    return out.astype(np.float32)


# ---------------------------------------------------------------------------
# ERA5 RDA paths
# ---------------------------------------------------------------------------
PL_VARS = {  # ERA5 short name -> (param code, grid tag, netCDF name)
    "z": ("128_129_z", "ll025sc", "Z"),
    "t": ("128_130_t", "ll025sc", "T"),
    "q": ("128_133_q", "ll025sc", "Q"),
    "u": ("128_131_u", "ll025uv", "U"),
    "v": ("128_132_v", "ll025uv", "V"),
    "clwc": ("128_246_clwc", "ll025sc", "CLWC"),
    "ciwc": ("128_247_ciwc", "ll025sc", "CIWC"),
    "cc": ("128_248_cc", "ll025sc", "CC"),
}
AN_SFC_VARS = {
    "sp": ("128_134_sp", "SP"),
    "tcc": ("128_164_tcc", "TCC"),
    "tclw": ("128_078_tclw", "TCLW"),
    "tciw": ("128_079_tciw", "TCIW"),
    "tcwv": ("128_137_tcwv", "TCWV"),
    "skt": ("128_235_skt", "SKT"),
    "cape": ("128_059_cape", "CAPE"),
}
MEANFLUX_VARS = {
    "mtpr": "235_055_mtpr", "mcpr": "235_030_mcpr",
    "mslhf": "235_034_mslhf", "msshf": "235_033_msshf",
    "metss": "235_041_metss", "mntss": "235_042_mntss",
    "mtdwswrf": "235_053_mtdwswrf", "mtnswrf": "235_039_mtnswrf",
    "mtnlwrf": "235_040_mtnlwrf",
    "msdwswrf": "235_035_msdwswrf", "msnswrf": "235_037_msnswrf",
    "msdwlwrf": "235_036_msdwlwrf", "msnlwrf": "235_038_msnlwrf",
}


def pl_path(var, t):
    code, grid, _ = PL_VARS[var]
    d = t.strftime("%Y%m%d")
    return ERA5 / "e5.oper.an.pl" / t.strftime("%Y%m") / f"e5.oper.an.pl.{code}.{grid}.{d}00_{d}23.nc"


def an_sfc_path(var, t):
    code, _ = AN_SFC_VARS[var]
    ym = t.strftime("%Y%m")
    last = calendar.monthrange(t.year, t.month)[1]
    return ERA5 / "e5.oper.an.sfc" / ym / f"e5.oper.an.sfc.{code}.ll025sc.{ym}0100_{ym}{last:02d}23.nc"


def meanflux_path(var, init):
    code = MEANFLUX_VARS[var]
    ym = init.strftime("%Y%m")
    if (init.day, init.hour) >= (16, 6):
        nxt = (init.replace(day=1) + dt.timedelta(days=32)).replace(day=1)
        span = f"{ym}1606_{nxt:%Y%m}0106"
    else:
        span = f"{ym}0106_{ym}1606"
    return ERA5 / "e5.oper.fc.sfc.meanflux" / ym / f"e5.oper.fc.sfc.meanflux.{code}.ll025sc.{span}.nc"


def fc_step(valid):
    """(init, forecast_hour) of the 06Z/18Z forecast whose step covers the hour ending at `valid`."""
    init = valid - HOUR
    while init.hour not in (6, 18):
        init -= HOUR
    return init, int((valid - init) / HOUR)


def open_nc(path):
    if not Path(path).exists():
        raise FileNotFoundError(path)
    return xr.open_dataset(path, decode_timedelta=False)


# ---------------------------------------------------------------------------
# Output helpers
# ---------------------------------------------------------------------------
def time_coord(times):
    return xr.DataArray(pd.DatetimeIndex(times), dims="time", name="time")


def common_attrs(source):
    return {
        "source": source,
        "history": f"{dt.datetime.now(dt.timezone.utc):%Y-%m-%dT%H:%M:%SZ} "
                   f"created by {' '.join([SCRIPT.name] + sys.argv[1:])}",
        "created_by": str(SCRIPT),
        "grid": "regular 1 degree, cell centres lon 0.5..359.5, lat -89.5..89.5 (ascending); "
                "area-conservative regridding",
        "Conventions": "CF-1.8",
    }


def write_nc(ds, path):
    for v in ds.data_vars:
        ds[v].encoding.update(zlib=True, complevel=4, dtype="float32", _FillValue=np.float32(np.nan))
    ds["time"].encoding.update(units=TIME_UNITS, calendar="proleptic_gregorian", dtype="float64")
    tmp = Path(str(path) + ".tmp")
    ds.to_netcdf(tmp)
    tmp.replace(path)
    print(f"wrote {path} ({Path(path).stat().st_size / 1e6:.1f} MB)", flush=True)


def coords_1deg():
    lon = xr.DataArray(LON1, dims="lon", attrs={"units": "degrees_east", "standard_name": "longitude"})
    lat = xr.DataArray(LAT1, dims="lat", attrs={"units": "degrees_north", "standard_name": "latitude"})
    return lon, lat


# ---------------------------------------------------------------------------
# 1. ERA5 pressure levels, 00Z snapshots
# ---------------------------------------------------------------------------
PL_OUT = {  # output name -> (ERA5 var, scale, units, long_name)
    "zg": ("z", 1.0 / G0, "m", "geopotential height (ERA5 z / 9.80665)"),
    "ta": ("t", 1.0, "K", "air temperature"),
    "husv": ("q", 1.0, "kg kg-1", "specific humidity of water vapour (ERA5 q)"),
    "ua": ("u", 1.0, "m s-1", "eastward wind"),
    "va": ("v", 1.0, "m s-1", "northward wind"),
    "clw": ("clwc", 1.0, "kg kg-1", "specific cloud liquid water content (ERA5 clwc)"),
    "cli": ("ciwc", 1.0, "kg kg-1", "specific cloud ice water content (ERA5 ciwc)"),
    "cl": ("cc", 100.0, "%", "cloud area fraction in atmosphere layer (ERA5 cc * 100)"),
}


def build_pl(outdir):
    times = [START + i * DAY for i in range(NDAYS + 1)]
    W = None
    data = {k: np.empty((len(times), len(PLEVELS), 180, 360), np.float32) for k in PL_OUT}
    ps = np.empty((len(times), 180, 360), np.float32)
    for it, t in enumerate(times):
        for name, (var, scale, _, _) in PL_OUT.items():
            ds = open_nc(pl_path(var, t))
            da = ds[PL_VARS[var][2]].sel(time=t, level=PLEVELS)
            if W is None:
                W = regrid_weights(ds.latitude.values, ds.longitude.values)
            data[name][it] = regrid(da.values * scale, *W)
            ds.close()
            print(f"  pl {t:%Y-%m-%dT%H} {name}", flush=True)
        ds = open_nc(an_sfc_path("sp", t))
        ps[it] = regrid(ds["SP"].sel(time=t).values, *W)
        ds.close()
    lon, lat = coords_1deg()
    plev = xr.DataArray(np.array(PLEVELS, np.float64), dims="pressure_level",
                        attrs={"units": "hPa", "long_name": "pressure level", "positive": "down"})
    dims = ("lon", "lat", "pressure_level", "time")
    out = xr.Dataset(coords={"lon": lon, "lat": lat, "pressure_level": plev, "time": time_coord(times)})
    for name, (var, _, units, long_name) in PL_OUT.items():
        out[name] = xr.DataArray(data[name].transpose(3, 2, 1, 0), dims=dims,
                                 attrs={"units": units, "long_name": long_name, "era5_name": var})
    out["ps"] = xr.DataArray(ps.transpose(2, 1, 0), dims=("lon", "lat", "time"),
                             attrs={"units": "Pa", "long_name": "surface air pressure (ERA5 sp)", "era5_name": "sp"})
    out.attrs = common_attrs(
        "ERA5 hourly analysis on pressure levels and single levels (00Z snapshots), "
        "NCAR RDA ds633.0 (d633000: e5.oper.an.pl, e5.oper.an.sfc)")
    out.attrs["time_convention"] = "instantaneous analysis at the stamped time (00Z)"
    write_nc(out, Path(outdir) / "era5_pl_00z_1deg.nc")


# ---------------------------------------------------------------------------
# 2. ERA5 daily means (surface / TOA)
# ---------------------------------------------------------------------------
def meanflux_daily(var, day, cache):
    """Mean of the 24 hourly mean rates covering [day 00Z, day+1 00Z) on the native grid."""
    by_init = {}
    for h in range(1, 25):
        init, fh = fc_step(day + h * HOUR)
        by_init.setdefault(init, []).append(fh)
    acc = None
    for init, fhs in by_init.items():
        path = meanflux_path(var, init)
        if path not in cache:
            cache[path] = open_nc(path)
        da = cache[path][var.upper()].sel(forecast_initial_time=init, forecast_hour=fhs)
        if da.sizes["forecast_hour"] != len(fhs):
            raise ValueError(f"missing forecast hours for {var} {init}")
        s = da.values.astype(np.float64).sum(axis=0)
        acc = s if acc is None else acc + s
    return acc / 24.0


def an_daily(var, day, cache):
    path = an_sfc_path(var, day)
    if path not in cache:
        cache[path] = open_nc(path)
    da = cache[path][AN_SFC_VARS[var][1]].sel(time=slice(day, day + 23 * HOUR))
    if da.sizes["time"] != 24:
        raise ValueError(f"expected 24 hourly analyses of {var} on {day:%Y-%m-%d}, got {da.sizes['time']}")
    return da.values.astype(np.float64).mean(axis=0)


SFC_OUT = {  # name -> (units, long_name, notes)
    "pr": ("mm day-1", "precipitation rate, positive (ERA5 mtpr * 86400)", ""),
    "prc": ("mm day-1", "convective precipitation rate, positive (ERA5 mcpr * 86400)", ""),
    "hfls": ("W m-2", "surface upward latent heat flux (-ERA5 mslhf)", "positive upward"),
    "hfss": ("W m-2", "surface upward sensible heat flux (-ERA5 msshf)", "positive upward"),
    "tauu": ("Pa", "eastward turbulent surface stress (ERA5 metss)",
             "ERA5 sign convention kept as-is: positive = eastward stress exerted by the atmosphere "
             "on the surface (i.e. positive where surface winds are westerly)"),
    "tauv": ("Pa", "northward turbulent surface stress (ERA5 mntss)",
             "ERA5 sign convention kept as-is: positive = northward stress exerted by the atmosphere "
             "on the surface"),
    "rsdt": ("W m-2", "TOA incident shortwave (ERA5 mtdwswrf)", "positive magnitude"),
    "rsut": ("W m-2", "TOA outgoing shortwave (ERA5 mtdwswrf - mtnswrf)", "positive magnitude"),
    "rlut": ("W m-2", "TOA outgoing longwave (-ERA5 mtnlwrf)", "positive magnitude"),
    "rsds": ("W m-2", "surface downwelling shortwave (ERA5 msdwswrf)", "positive magnitude"),
    "rlds": ("W m-2", "surface downwelling longwave (ERA5 msdwlwrf)", "positive magnitude"),
    "rsus": ("W m-2", "surface upwelling shortwave (ERA5 msdwswrf - msnswrf)", "positive magnitude"),
    "rlus": ("W m-2", "surface upwelling longwave (ERA5 msdwlwrf - msnlwrf)", "positive magnitude"),
    "clt": ("%", "total cloud cover (ERA5 tcc * 100)", ""),
    "lwp": ("kg m-2", "liquid water path (ERA5 tclw)", ""),
    "iwp": ("kg m-2", "ice water path (ERA5 tciw)", ""),
    "prw": ("kg m-2", "water vapour path (ERA5 tcwv)", ""),
    "ts": ("K", "surface (skin) temperature (ERA5 skt)", ""),
    "cape": ("J kg-1", "convective available potential energy (ERA5 cape)", ""),
}


def build_sfc(outdir):
    days = [START + i * DAY for i in range(NDAYS)]
    cache = {}
    W = None
    data = {k: np.empty((NDAYS, 180, 360), np.float32) for k in SFC_OUT}
    for i, day in enumerate(days):
        mf = {}
        for v in MEANFLUX_VARS:
            mf[v] = meanflux_daily(v, day, cache)
        an = {v: an_daily(v, day, cache) for v in AN_SFC_VARS if v != "sp"}
        if W is None:
            ds = next(iter(cache.values()))
            W = regrid_weights(ds.latitude.values, ds.longitude.values)
        fields = {
            "pr": mf["mtpr"] * 86400.0,
            "prc": mf["mcpr"] * 86400.0,
            "hfls": -mf["mslhf"],
            "hfss": -mf["msshf"],
            "tauu": mf["metss"],
            "tauv": mf["mntss"],
            "rsdt": mf["mtdwswrf"],
            "rsut": mf["mtdwswrf"] - mf["mtnswrf"],
            "rlut": -mf["mtnlwrf"],
            "rsds": mf["msdwswrf"],
            "rlds": mf["msdwlwrf"],
            "rsus": mf["msdwswrf"] - mf["msnswrf"],
            "rlus": mf["msdwlwrf"] - mf["msnlwrf"],
            "clt": an["tcc"] * 100.0,
            "lwp": an["tclw"],
            "iwp": an["tciw"],
            "prw": an["tcwv"],
            "ts": an["skt"],
            "cape": an["cape"],
        }
        for k, f in fields.items():
            data[k][i] = regrid(f, *W)
        print(f"  sfc {day:%Y-%m-%d} done", flush=True)
    for ds in cache.values():
        ds.close()
    lon, lat = coords_1deg()
    out = xr.Dataset(coords={"lon": lon, "lat": lat, "time": time_coord(days)})
    for k, (units, long_name, note) in SFC_OUT.items():
        attrs = {"units": units, "long_name": long_name}
        if note:
            attrs["comment"] = note
        out[k] = xr.DataArray(data[k].transpose(2, 1, 0), dims=("lon", "lat", "time"), attrs=attrs)
    out.attrs = common_attrs(
        "ERA5 via NCAR RDA ds633.0 (d633000): e5.oper.fc.sfc.meanflux (mean rates from the "
        "06Z/18Z forecasts, forecast hours 1-12) and e5.oper.an.sfc (hourly analyses)")
    out.attrs["time_convention"] = (
        "daily mean stamped at the START of the averaging window (00Z of day D), same as ClimaAtmos "
        "*_1d_average output. Mean-rate fields: mean of the 24 one-hour mean rates covering "
        "D 00Z..D+1 00Z (hours 01-06Z from the D-1 18Z forecast steps 7-12, 07-18Z from the D 06Z "
        "forecast steps 1-12, 19-24Z from the D 18Z forecast steps 1-6). Analysis fields (clt, lwp, "
        "iwp, prw, ts, cape): mean of the 24 hourly analyses 00..23Z of D.")
    out.attrs["sign_convention"] = (
        "model conventions: precipitation positive (mm/day), turbulent heat fluxes positive upward, "
        "radiative fluxes positive magnitudes; tauu/tauv keep the ERA5 sign")
    write_nc(out, Path(outdir) / "era5_sfc_daily_1deg.nc")


# ---------------------------------------------------------------------------
# 3. GPCP v3.2 daily
# ---------------------------------------------------------------------------
def build_gpcp(outdir):
    days = [START + i * DAY for i in range(NDAYS)]
    W = None
    pr = np.empty((NDAYS, 180, 360), np.float32)
    files = []
    for i, day in enumerate(days):
        path = GPCP / f"{day:%Y}" / f"GPCPDAY_L3_{day:%Y%m%d}_V3.2.nc4"
        files.append(path.name)
        ds = open_nc(path)
        da = ds["precip"].isel(time=0)
        if pd.Timestamp(ds.time.values[0]) != pd.Timestamp(day):
            raise ValueError(f"unexpected GPCP time {ds.time.values} in {path}")
        if W is None:
            W = regrid_weights(ds.lat.values, ds.lon.values)
        vals = da.values.astype(np.float64)
        vals[vals < 0] = np.nan  # defensive: negative = missing
        pr[i] = regrid(vals, *W)
        ds.close()
    lon, lat = coords_1deg()
    out = xr.Dataset(coords={"lon": lon, "lat": lat, "time": time_coord(days)})
    out["pr"] = xr.DataArray(pr.transpose(2, 1, 0), dims=("lon", "lat", "time"),
                             attrs={"units": "mm day-1", "long_name": "GPCP v3.2 daily precipitation, positive"})
    out.attrs = common_attrs(
        "GPCP v3.2 daily 0.5 degree (GPCPDAY_L3 V3.2), NCAR RDA d728009; files: " + ", ".join(files))
    out.attrs["time_convention"] = "daily total over the UTC day, stamped at 00Z of the day (window start)"
    write_nc(out, Path(outdir) / "gpcp_daily_1deg.nc")


# ---------------------------------------------------------------------------
# 3b. IMERG V07B Final daily
# ---------------------------------------------------------------------------
def build_imerg(outdir):
    days = [START + i * DAY for i in range(NDAYS)]
    W = None
    pr = np.empty((NDAYS, 180, 360), np.float32)
    files = []
    for i, day in enumerate(days):
        path = (IMERG / f"{day:%Y}" / f"{day:%m}" /
                f"3B-DAY.MS.MRG.3IMERG.{day:%Y%m%d}-S000000-E235959.V07B.nc4")
        files.append(path.name)
        ds = open_nc(path)
        if ds.attrs.get("BeginDate") != f"{day:%Y-%m-%d}" or ds.attrs.get("EndDate") != f"{day:%Y-%m-%d}":
            raise ValueError(f"unexpected IMERG day {ds.attrs.get('BeginDate')} in {path}")
        # IMERG is (time, lon, lat) with lon -180..180; regrid wants (lat, lon)
        da = ds["precipitation"].isel(time=0).transpose("lat", "lon")
        if W is None:
            W = regrid_weights(ds.lat.values, ds.lon.values)
        vals = da.values.astype(np.float64)  # _FillValue already decoded to NaN
        vals[vals < 0] = np.nan  # defensive: negative = missing
        pr[i] = regrid(vals, *W)
        ds.close()
    lon, lat = coords_1deg()
    out = xr.Dataset(coords={"lon": lon, "lat": lat, "time": time_coord(days)})
    out["pr"] = xr.DataArray(pr.transpose(2, 1, 0), dims=("lon", "lat", "time"),
                             attrs={"units": "mm day-1",
                                    "long_name": "IMERG V07B Final daily precipitation, positive",
                                    "comment": "V07 spans 90S-90N, but poleward of ~60 degrees (snow/ice "
                                               "surfaces) the estimates are less reliable; prefer 60S-60N "
                                               "for scoring. The few missing 0.1 degree cells are skipped "
                                               "when averaging; a 1 degree cell is NaN only if all of its "
                                               "0.1 degree cells are missing"})
    out.attrs = common_attrs(
        "GPM IMERG V07B Final daily 0.1 degree (GPM_3IMERGDF, DOI 10.5067/GPM/IMERGDF/DAY/07, "
        "variable 'precipitation'), NCAR RDA d734000; files: " + ", ".join(files))
    out.attrs["time_convention"] = "daily mean over the UTC day, stamped at 00Z of the day (window start)"
    write_nc(out, Path(outdir) / "imerg_daily_1deg.nc")


# ---------------------------------------------------------------------------
# 4. WB2 reference RMSE and bias (HRES, GraphCast vs WB2 ERA5 at 1.5 degree)
# ---------------------------------------------------------------------------
WB2_VARS = {  # output name -> (WB2 name, scale, units, is_3d)
    "zg": ("geopotential", 1.0 / G0, "m", True),
    "ta": ("temperature", 1.0, "K", True),
    "husv": ("specific_humidity", 1.0, "kg kg-1", True),
    "ua": ("u_component_of_wind", 1.0, "m s-1", True),
    "va": ("v_component_of_wind", 1.0, "m s-1", True),
    "pr": ("total_precipitation_24hr", 1000.0, "mm day-1", False),
}
WB2_LEVELS = [250, 500, 850]
REGIONS = {
    "global": (-90.0, 90.0),
    "tropics": (-20.0, 20.0),
    "nh_extratropics": (20.0, 90.0),
    "sh_extratropics": (-90.0, -20.0),
}


def build_wb2(outdir):
    era = xr.open_zarr(WB2 / "era5" / "20200101_00Z_valid_times.zarr", decode_times=False)
    era_valid = era.time.values.astype(float) + 6.0  # 'hours since 2020-01-01 06:00'
    if "06:00" not in era.time.attrs.get("units", ""):
        raise ValueError(f"unexpected WB2 ERA5 time units {era.time.attrs}")
    lat = era.latitude.values
    w2d = np.broadcast_to(np.cos(np.deg2rad(lat))[None, :], (era.sizes["longitude"], lat.size))
    rows = []
    for model in ("hres", "graphcast"):
        fc = xr.open_zarr(WB2 / model / "20200101_00Z.zarr", decode_times=False)
        assert np.allclose(fc.latitude.values, lat) and np.allclose(fc.longitude.values, era.longitude.values)
        ptd = fc.prediction_timedelta.values.astype(float)  # hours
        for lead in range(1, NDAYS + 1):
            ifc = int(np.where(np.abs(ptd - 24 * lead) < 0.5)[0][0])
            iera = int(np.where(np.abs(era_valid - 24 * lead) < 0.5)[0][0])
            for name, (wname, scale, units, is3d) in WB2_VARS.items():
                for lev in (WB2_LEVELS if is3d else [None]):
                    f = fc[wname].isel(time=0, prediction_timedelta=ifc)
                    o = era[wname].isel(time=iera)
                    if lev is not None:
                        f, o = f.sel(level=lev), o.sel(level=lev)
                    f = f.transpose("longitude", "latitude").values.astype(np.float64) * scale
                    o = o.transpose("longitude", "latitude").values.astype(np.float64) * scale
                    d = f - o
                    for region, (lo, hi) in REGIONS.items():
                        sel = (lat >= lo) & (lat <= hi)
                        dd, ww = d[:, sel], w2d[:, sel]
                        m = np.isfinite(dd)
                        if m.any():
                            sw = ww[m].sum()
                            rmse = float(np.sqrt((ww[m] * dd[m] ** 2).sum() / sw))
                            bias = float((ww[m] * dd[m]).sum() / sw)
                        else:
                            rmse = bias = np.nan
                        # `bias` is the last column so readers of the original columns are unaffected
                        rows.append(dict(model=model, var=name, level_hpa=lev if lev else "",
                                         region=region, lead_day=lead, rmse=rmse, units=units,
                                         bias=bias))
        fc.close()
    df = pd.DataFrame(rows)
    path = Path(outdir) / "wb2_reference_rmse.csv"
    a = common_attrs(f"WeatherBench2 1.5 degree zarr stores under {WB2} "
                     "(hres/20200101_00Z.zarr, graphcast/20200101_00Z.zarr, era5/20200101_00Z_valid_times.zarr)")
    with open(path, "w") as fh:
        for k in ("source", "history", "created_by"):
            fh.write(f"# {k}: {a[k]}\n")
        fh.write("# init 2020-01-01T00Z; truth = WB2 ERA5 at 1.5 deg; cos(lat)-weighted RMSE and "
                 "bias (forecast - ERA5); regions inclusive lat bands: tropics [-20,20], nh_extratropics [20,90], "
                 "sh_extratropics [-90,-20]; pr = 24 h accumulation ending at the lead time (mm/day)\n")
        df.to_csv(fh, index=False, float_format="%.6g")
    print(f"wrote {path} ({len(df)} rows)", flush=True)


# ---------------------------------------------------------------------------
# Sanity checks
# ---------------------------------------------------------------------------
def gmean(da):
    w = np.cos(np.deg2rad(da.lat))
    return float(da.weighted(w).mean(("lon", "lat")).mean())  # also over any remaining dims (time)


def check(outdir):
    outdir = Path(outdir)
    for fname in ("era5_pl_00z_1deg.nc", "era5_sfc_daily_1deg.nc", "gpcp_daily_1deg.nc",
                  "imerg_daily_1deg.nc"):
        p = outdir / fname
        if not p.exists():
            print(f"MISSING {p}")
            continue
        ds = xr.open_dataset(p)
        print(f"\n== {fname}  ({p.stat().st_size / 1e6:.1f} MB) dims={dict(ds.sizes)}")
        print("   times:", [str(t)[:13] for t in ds.time.values])
        print("   lat ascending:", bool(np.all(np.diff(ds.lat.values) > 0)),
              " lon range:", float(ds.lon.min()), float(ds.lon.max()))
        for v in ds.data_vars:
            da = ds[v]
            nnan = int(da.isnull().sum())
            allnan = bool(da.isnull().all())
            if "pressure_level" in da.dims:
                gm = {lev: gmean(da.sel(pressure_level=lev)) for lev in (850, 500, 250)}
                msg = " ".join(f"{lev}:{x:.5g}" for lev, x in gm.items())
            else:
                per_t = [gmean(da.isel(time=i)) for i in range(ds.sizes["time"])]
                msg = f"mean {np.mean(per_t):.5g} (per-time {min(per_t):.4g}..{max(per_t):.4g})"
            print(f"   {v:5s} [{da.attrs.get('units', '')}] gmean {msg}  nNaN={nnan} allNaN={allnan}")
            if v == "pr":  # common band where IMERG is (nearly) complete
                band = da.sel(lat=slice(-60, 60))
                print(f"   {v:5s} 60S-60N mean {gmean(band):.5g}  nNaN={int(band.isnull().sum())}")
        ds.close()
    p = outdir / "wb2_reference_rmse.csv"
    if p.exists():
        df = pd.read_csv(p, comment="#")
        print(f"\n== {p.name} rows={len(df)}")
        g = df[df.region == "global"]
        for var, lev in (("zg", 500), ("ta", 850), ("ua", 250), ("husv", 850), ("pr", np.nan)):
            s = g[(g["var"] == var) & ((g.level_hpa == lev) if lev == lev else g.level_hpa.isna())]
            for model in ("hres", "graphcast"):
                r = s[s.model == model].sort_values("lead_day").rmse.values
                print(f"   {model:9s} {var}{'' if lev != lev else int(lev)} global RMSE lead1..10:",
                      " ".join(f"{x:.3g}" for x in r))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("step", choices=["pl", "sfc", "gpcp", "imerg", "wb2", "check", "all"])
    ap.add_argument("--outdir", default=DEFAULT_OUT)
    a = ap.parse_args()
    Path(a.outdir).mkdir(parents=True, exist_ok=True)
    steps = ["pl", "sfc", "gpcp", "imerg", "wb2", "check"] if a.step == "all" else [a.step]
    fn = {"pl": build_pl, "sfc": build_sfc, "gpcp": build_gpcp, "imerg": build_imerg,
          "wb2": build_wb2, "check": check}
    for s in steps:
        print(f"[{dt.datetime.now():%H:%M:%S}] step {s}", flush=True)
        fn[s](a.outdir)
    print(f"[{dt.datetime.now():%H:%M:%S}] done", flush=True)


if __name__ == "__main__":
    main()
