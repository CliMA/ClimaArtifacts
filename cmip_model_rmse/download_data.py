"""Download the input files of create_artifact.jl from the data archive of
Wills and Schneider (2024), https://data.caltech.edu/records/z24s9-nqc90.

Usage: python download_data.py

The files are downloaded to sim_and_obs_data/, or to CMIP_RMSE_DOWNLOAD_DIR if
set. They keep their path in the archive and are skipped if they were already
downloaded.
"""

import fnmatch
import os
import shutil
import zipfile

import fsspec

ARCHIVE_URL = "https://data.caltech.edu/api/records/z24s9-nqc90/files/Climate_Model_RMSE_Analysis.zip/content"
DATA_DIR = "Climate_Model_RMSE_Analysis/data"
PATTERNS = [
    f"{DATA_DIR}/amip/*.nc",
    f"{DATA_DIR}/OBS/gpcp.precip.mon.mean.197901-202305.nc",
    f"{DATA_DIR}/OBS/CERES_EBAF-TOA_Ed4.2_Subset_200003-202303.g025.nc",
    f"{DATA_DIR}/nextGEMS_c3/NextGems_cycle3_D17_3.1_ICON_202001-202412.g025.nc",
    f"{DATA_DIR}/nextGEMS_c3/NextGems_cycle3_D17_3.1_IFS_202001-202412_skip2023.g025.nc",
]


def download(download_dir, patterns):
    # fsspec reads the remote file with HTTP range requests, so zipfile only
    # downloads the parts of the archive it reads
    with fsspec.open(ARCHIVE_URL, "rb") as remote, zipfile.ZipFile(remote) as archive:
        for info in archive.infolist():
            name = info.filename
            if info.is_dir() or not any(fnmatch.fnmatch(name, p) for p in patterns):
                continue
            path = os.path.join(download_dir, name)
            if os.path.isfile(path) and os.path.getsize(path) == info.file_size:
                continue

            print(f"Downloading {name} ({info.compress_size / 1e6:.1f} MB)", flush=True)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            # zipfile checks the CRC-32 while reading. Write to a temporary file
            # first so that an interrupted download is not kept.
            with archive.open(info) as source, open(path + ".part", "wb") as target:
                shutil.copyfileobj(source, target)
            os.replace(path + ".part", path)


if __name__ == "__main__":
    download(os.environ.get("CMIP_RMSE_DOWNLOAD_DIR", "sim_and_obs_data"), PATTERNS)
