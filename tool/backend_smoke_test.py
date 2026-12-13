"""Create a synthetic DATX file and exercise the packaged backend."""
import json
import subprocess
import sys
import tempfile
from pathlib import Path

import h5py
import numpy as np
from PIL import Image


APP = Path(__file__).resolve().parents[1]
SCRIPT = APP / "backend" / "datx_png.py"
RUNTIME = APP / "backend" / "runtime" / "python.exe"


def make_datx(path: Path) -> None:
    y, x = np.indices((256, 256), dtype=float)
    plane = 0.08 * x + 0.05 * y
    pinhole = -0.6 * np.exp(-((x - 58) ** 2 + (y - 76) ** 2) / (2 * 9**2))
    ridge = -0.25 * np.exp(-((x - 160) ** 2) / (2 * 5**2))
    values = plane + pinhole + ridge + 0.04 * np.sin(x / 9) * np.cos(y / 13)
    values[60:64, 110:116] = np.finfo(np.float64).max

    converter_dtype = np.dtype(
        [("Category", "S16"), ("Unit", "S16"), ("Coefficient", "<f8", (2,))]
    )
    converter = np.array(
        [(b"LateralCat", b"Pixels", [1.0, 0.868e-6])],
        dtype=converter_dtype,
    )
    with h5py.File(path, "w") as handle:
        surface_group = handle.create_group("Data/Surface")
        dataset = surface_group.create_dataset("Surface", data=values)
        dataset.attrs["Unit"] = np.bytes_("NanoMeters")
        dataset.attrs["No Data"] = np.array([np.finfo(np.float64).max])
        dataset.attrs["X Converter"] = converter
        dataset.attrs["Y Converter"] = converter


def run_backend(source: Path, output: Path, extra: list[str]) -> str:
    command = [
        str(RUNTIME),
        "-B",
        "-X",
        "utf8",
        str(SCRIPT),
        "--out",
        str(output),
        *extra,
        str(source),
    ]
    result = subprocess.run(
        command,
        cwd=APP,
        text=True,
        encoding="utf-8",
        capture_output=True,
        check=False,
    )
    if result.returncode != 0:
        raise RuntimeError(result.stderr or result.stdout)
    if "SUMMARY\t1\t0\t0" not in result.stdout:
        raise RuntimeError(f"Unexpected backend output:\n{result.stdout}")
    return result.stdout


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="datx-studio-") as directory:
        root = Path(directory)
        source = root / "synthetic.datx"
        output = root / "output"
        preview = root / "surface-preview.json"
        make_datx(source)

        run_backend(
            source,
            output,
            [
                "--filter",
                "spline",
                "--filter-period",
                "100",
                "--palette",
                "viridis",
                "--scale-mode",
                "minmax",
                "--height-unit",
                "nm",
                "--preview-json",
                str(preview),
                "--overwrite",
            ],
        )
        first = next(output.glob("*Viridis*.png"))
        with Image.open(first) as image:
            if image.width < 1000 or image.height < 500:
                raise RuntimeError("Unexpected PNG dimensions")
            if image.info.get("Palette") != "viridis":
                raise RuntimeError("PNG palette metadata was not written")
        payload = json.loads(preview.read_text(encoding="utf-8"))
        if (
            payload["palette"] != "viridis"
            or len(payload["z"]) < 2
            or len(payload["colors"]) != 96
        ):
            raise RuntimeError("Interactive preview grid was not written")

        run_backend(
            source,
            output,
            [
                "--filter",
                "none",
                "--no-fill-missing",
                "--palette",
                "rdbu",
                "--scale-mode",
                "maxabs",
                "--height-unit",
                "um",
                "--no-footer",
                "--overwrite",
            ],
        )
        second = next(output.glob("*冷暖*无底部文字.png"))
        if second.stat().st_size < 10_000:
            raise RuntimeError("Second PNG is unexpectedly small")

    print("PASS: backend generated filtered and unfiltered PNG outputs")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
