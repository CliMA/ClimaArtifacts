#!/usr/bin/env python3
"""Download MODIS MCD43C3 v061 (0.05 deg CMG, daily 16-day-composite albedo)
and reduce each granule to the 1 deg ClimaLand diagnostic grid.

For every selected day the script
  1. finds the granule via NASA CMR,
  2. downloads the HDF4 file with curl (Earthdata credentials from ~/.netrc),
  3. extracts the shortwave BSA/WSA, Albedo_Quality and Percent_Snow layers
     with `nccopy` (system netCDF is built with HDF4 support),
  4. averages valid 0.05 deg pixels into 1 deg boxes centred on the
     ClimaLand output points (lat -90..89, lon -180..179, integer degrees),
  5. writes  OUTDIR/daily_1deg/mcd43c3_1deg_YYYYMMDD.nc  and deletes the HDF.

Each MCD43C3 value is a 16-day composite centred on the file date, so
sampling every 4th day (default) loses essentially no information.

Usage:
  python3 -I download_mcd43c3.py --start 2009-01-01 --end 2009-12-31 \
      --step 4 --outdir ./modis_mcd43c3 --workers 8
"""
import argparse
import datetime as dt
import json
import os
import shutil
import subprocess
import sys
import tempfile
import urllib.request
from concurrent.futures import ProcessPoolExecutor, as_completed

import numpy as np
import netCDF4

CMR = "https://cmr.earthdata.nasa.gov/search/granules.json"
LAYERS = [
    "Albedo_Quality",
    "Percent_Snow",
    "Albedo_WSA_vis",
    "Albedo_WSA_nir",
    "Albedo_BSA_vis",
    "Albedo_BSA_nir",
]
NBOX = 20  # 0.05 deg pixels per 1 deg
COOKIES = "./.urs_cookies"


def cmr_granules(start, end):
    """Return {date: hdf_url} for MCD43C3 v061 between start and end."""
    out, page = {}, 1
    while True:
        q = (
            f"{CMR}?short_name=MCD43C3&version=061&page_size=2000&page_num={page}"
            f"&temporal={start - dt.timedelta(days=9)}T00:00:00Z,"
            f"{end + dt.timedelta(days=9)}T23:59:59Z"
        )
        with urllib.request.urlopen(q, timeout=120) as r:
            entries = json.load(r)["feed"]["entry"]
        if not entries:
            break
        for e in entries:
            # title like MCD43C3.A2008061.061.2021087093352 (date = composite centre)
            a = e["title"].split(".")[1]
            d = dt.date(int(a[1:5]), 1, 1) + dt.timedelta(days=int(a[5:8]) - 1)
            urls = [l["href"] for l in e["links"] if l["href"].endswith(".hdf")
                    and l["href"].startswith("https")]
            if urls:
                out[d] = urls[0]
        page += 1
    return out


def coarsen(a):
    """(3600, 7200) array, NaN = invalid, rows from 90N, cols from 180W
    -> (sum, count) on (180 lat [-90..89], 360 lon [-180..179]) boxes
    centred on integer degrees."""
    a = np.pad(a, ((NBOX // 2, NBOX // 2), (0, 0)), constant_values=np.nan)
    a = np.roll(a, NBOX // 2, axis=1)  # first box now centred on 180W
    a = a.reshape(181, NBOX, 360, NBOX)
    valid = np.isfinite(a)
    s = np.where(valid, a, 0.0).sum(axis=(1, 3))
    n = valid.sum(axis=(1, 3))
    # rows run 90N -> 90S; flip to ascending and drop the 90N box
    return s[::-1][:180], n[::-1][:180]


def process(day, url, outdir, max_qa, keep_hdf):
    out = os.path.join(outdir, "daily_1deg", f"mcd43c3_1deg_{day:%Y%m%d}.nc")
    if os.path.exists(out):
        return day, "exists"
    tmp = tempfile.mkdtemp(dir=os.path.join(outdir, "tmp"))
    try:
        hdf = os.path.join(tmp, os.path.basename(url))
        subprocess.run(
            ["curl", "-sS", "-f", "-n", "-L", "--location-trusted",
             "-c", COOKIES, "-b", COOKIES, "--retry", "4", "-o", hdf, url],
            check=True,
        )
        nc = os.path.join(tmp, "sub.nc")
        subprocess.run(["nccopy", "-k", "nc4", "-V", ",".join(LAYERS), hdf, nc],
                       check=True)
        if keep_hdf:
            shutil.move(hdf, os.path.join(outdir, "hdf", os.path.basename(url)))
        with netCDF4.Dataset(nc) as ds:
            ds.set_auto_maskandscale(True)
            bsa_nir = ds["Albedo_BSA_nir"][:].astype("f8").filled(np.nan)
            wsa_nir = ds["Albedo_WSA_nir"][:].astype("f8").filled(np.nan)
            bsa_vis = ds["Albedo_BSA_vis"][:].astype("f8").filled(np.nan)
            wsa_vis = ds["Albedo_WSA_vis"][:].astype("f8").filled(np.nan)
            qa = ds["Albedo_Quality"][:].astype("f8").filled(np.nan)
            snow = ds["Percent_Snow"][:].astype("f8").filled(np.nan)
        ok = np.isfinite(bsa_nir) & np.isfinite(wsa_nir) & np.isfinite(bsa_vis) & np.isfinite(wsa_vis) & (qa <= max_qa)
        bsa_nir[~ok] = np.nan
        wsa_nir[~ok] = np.nan
        bsa_vis[~ok] = np.nan
        wsa_vis[~ok] = np.nan        
        snow[~ok] = np.nan
        sb_nir, nb_nir = coarsen(bsa_nir)
        sw_nir, _ = coarsen(wsa_nir)
        sb_vis, nb_vis = coarsen(bsa_vis)
        sw_vis, _ = coarsen(wsa_vis)
        ss, ns = coarsen(snow)
        with np.errstate(invalid="ignore", divide="ignore"):
            fields = {
                "bsa_nir": sb_nir / nb_nir,
                "wsa_nir": sw_nir / nb_nir,
                "bsa_vis": sb_vis / nb_vis,
                "wsa_vis": sw_vis / nb_vis,
                "snow_pct": ss / ns,
            }
        tmp_out = out + ".part"
        with netCDF4.Dataset(tmp_out, "w") as o:
            o.createDimension("lat", 180)
            o.createDimension("lon", 360)
            o.createVariable("lat", "f4", ("lat",))[:] = np.arange(-90, 90)
            o.createVariable("lon", "f4", ("lon",))[:] = np.arange(-180, 180)
            for k, v in fields.items():
                var = o.createVariable(k, "f4", ("lat", "lon"), zlib=True,
                                       fill_value=np.float32(np.nan))
                var[:] = v.astype("f4")
            o.createVariable("n_valid", "i2", ("lat", "lon"), zlib=True)[:] = nb_nir
            o["bsa_nir"].long_name = "MCD43C3 NIR black-sky albedo, 1 deg box mean"
            o["wsa_nir"].long_name = "MCD43C3 NIR white-sky albedo, 1 deg box mean"
            o["bsa_vis"].long_name = "MCD43C3 VIS black-sky albedo, 1 deg box mean"
            o["wsa_vis"].long_name = "MCD43C3 VIS white-sky albedo, 1 deg box mean"
            o["snow_pct"].long_name = "Mean Percent_Snow of valid pixels"
            o["n_valid"].long_name = f"valid 0.05 deg pixels (of {NBOX*NBOX}), Albedo_Quality <= {max_qa}"
            o.date = f"{day:%Y-%m-%d}"
            o.source = os.path.basename(url)
            o.max_qa = max_qa
        os.replace(tmp_out, out)
        return day, "ok"
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def main():
    p = argparse.ArgumentParser(description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--start", default="2009-01-01")
    p.add_argument("--end", default="2009-12-31")
    p.add_argument("--step", type=int, default=4, help="sample every N days")
    p.add_argument("--outdir", default="./modis_mcd43c3")
    p.add_argument("--workers", type=int, default=8)
    p.add_argument("--max-qa", type=int, default=3,
                   help="keep pixels with Albedo_Quality <= this (0 best .. 5)")
    p.add_argument("--keep-hdf", action="store_true")
    a = p.parse_args()

    start = dt.date.fromisoformat(a.start)
    end = dt.date.fromisoformat(a.end)
    for sub in ("daily_1deg", "tmp", "hdf" if a.keep_hdf else "tmp"):
        os.makedirs(os.path.join(a.outdir, sub), exist_ok=True)

    granules = cmr_granules(start, end)
    days = [start + dt.timedelta(days=i)
            for i in range(0, (end - start).days + 1, a.step)]
    missing = [d for d in days if d not in granules]
    if missing:
        print(f"WARNING: no granule for {len(missing)} days: {missing[:5]}...",
              flush=True)
    todo = [(d, granules[d]) for d in days if d in granules]
    print(f"{len(todo)} granules to process -> {a.outdir}/daily_1deg", flush=True)

    failed = []
    with ProcessPoolExecutor(a.workers) as ex:
        futs = {ex.submit(process, d, u, a.outdir, a.max_qa, a.keep_hdf): d
                for d, u in todo}
        for i, f in enumerate(as_completed(futs), 1):
            d = futs[f]
            try:
                _, status = f.result()
                print(f"[{i}/{len(todo)}] {d} {status}", flush=True)
            except Exception as e:  # keep going; rerun picks up failures
                failed.append(d)
                print(f"[{i}/{len(todo)}] {d} FAILED: {e}", flush=True)
    if failed:
        print(f"{len(failed)} failed (rerun the script to retry): {failed}")
        sys.exit(1)
    print("done")


if __name__ == "__main__":
    main()
