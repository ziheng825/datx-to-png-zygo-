"""Export offline inspection views from supported ZYGO surface datasets."""
import argparse
import sys
from pathlib import Path

import h5py
import matplotlib
import numpy as np

matplotlib.use("Agg")
from matplotlib import pyplot as plt
from matplotlib.colors import LinearSegmentedColormap, Normalize
from matplotlib.ticker import FuncFormatter


def spacing(attr):
    category, unit, coeff = attr[0]
    if category != b"LateralCat" or unit != b"Pixels" or not np.isfinite(coeff[1]) or coeff[1] <= 0:
        raise ValueError("Unsupported lateral calibration")
    return float(coeff[1]) * 1e6


def fill_small_holes(z, max_area, dx, dy):
    from scipy import ndimage, sparse
    from scipy.sparse.linalg import spsolve

    missing = ~np.isfinite(z)
    labels, _ = ndimage.label(missing, structure=np.ones((3, 3)))
    eligible = np.bincount(labels.ravel()) <= max_area
    eligible[0] = False
    for edge in (labels[0], labels[-1], labels[:, 0], labels[:, -1]):
        eligible[edge] = False
    y, x = np.nonzero(eligible[labels])
    n = len(x)
    if not n:
        return z, 0, int(missing.sum())
    # Harmonic extension with fixed measured boundary values; no extrapolation.
    index = np.full(z.shape, -1, dtype=int)
    index[y, x] = np.arange(n)
    wx, wy = 1 / dx**2, 1 / dy**2
    rows, cols, vals = [np.arange(n)], [np.arange(n)], [np.full(n, 2*(wx+wy))]
    rhs = np.zeros(n)
    for sy, sx, weight in ((0, -1, wx), (0, 1, wx), (-1, 0, wy), (1, 0, wy)):
        neighbor = index[y+sy, x+sx]
        inside = neighbor >= 0
        rows.append(np.flatnonzero(inside))
        cols.append(neighbor[inside])
        vals.append(np.full(inside.sum(), -weight))
        rhs[~inside] += weight * z[(y+sy)[~inside], (x+sx)[~inside]]
    matrix = sparse.csr_matrix((np.concatenate(vals), (np.concatenate(rows), np.concatenate(cols))), shape=(n, n))
    out = z.copy()
    out[y, x] = spsolve(matrix, rhs)
    return out, n, int(missing.sum())


def adaptive_limit(z, measured):
    # Use measured locations so a large interpolated hole cannot set the range.
    heights = np.abs(z[measured & np.isfinite(z)])
    if not heights.size:
        raise ValueError("No finite measured heights for colour scaling")
    bound = float(np.percentile(heights, 99))
    if bound == 0:
        bound = float(heights.max())
    if bound < 1e-12:
        return .001  # A flat surface stays neutral on a +/-1 nm scale.
    decade = 10. ** np.floor(np.log10(bound))
    return next(n * decade for n in (1, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10) if n * decade >= bound)


def scale_bounds(z, measured, mode):
    if mode == "p99":
        limit = adaptive_limit(z, measured)
        return -limit, limit
    finite = z[np.isfinite(z)]
    if not finite.size:
        raise ValueError("No finite heights")
    lo, hi = float(finite.min()), float(finite.max())
    if lo == hi == 0:
        return -.001, .001
    if mode == "maxabs":
        bound = max(abs(lo), abs(hi))
        return -bound, bound
    # Always round in nm, before formatting, so switching units preserves colours.
    return np.floor(lo*1000)/1000, np.ceil(hi*1000)/1000


def ask_choice(prompt, choices, default):
    print(prompt, flush=True)
    for i, (_, label) in enumerate(choices, 1):
        print(f"  {i}. {label}")
    while True:
        answer = input(f"输入编号，直接回车选 {default}；输入 q 取消：").strip().lower()
        if answer == "q":
            return None
        answer = answer or str(default)
        if answer in [str(i) for i in range(1,len(choices)+1)]:
            return choices[int(answer)-1][0]


def zygo_palette(low, high, z, measured):
    # The reference bar is green at zero and stays blue below its coloured band.
    # Adapt only the colour knots; all heights and the linear axis are untouched.
    span = np.percentile(np.abs(z[measured & np.isfinite(z)]), 98)
    span = min(span, max(-low, high)) or max(-low, high)
    stops = np.array([-.60, -.38, -.20, -.07, 0., .13, .27, .43, .60, .80, 1.0])
    colors = ["#0004d9", "#0329ad", "#017f59", "#02c317", "#4ad406", "#bbd906",
              "#dbba07", "#df9405", "#de5005", "#dc0d07", "#dc5356"]
    rgb = np.array([matplotlib.colors.to_rgb(c) for c in colors])
    positions = stops * span
    heights = np.r_[low, positions[(positions > low) & (positions < high)], high]
    samples = np.stack([np.interp(heights, positions, channel) for channel in rgb.T], axis=1)
    cmap = LinearSegmentedColormap.from_list("zygo_reference", list(zip((heights-low)/(high-low), samples)), N=8192)
    cmap.set_bad("#797979")
    return cmap


@plt.style.context("default")
def export(src, target, limit, fill_max=0, mx_proxy=False, hide_footer=False, auto_scale=False,
           mode="p99", height_unit="auto"):
    with h5py.File(src, "r") as f:
        surfaces = list(f["Data/Surface"].values())
        if len(surfaces) != 1:
            raise ValueError("Expected one surface; select the intended surface in Mx")
        s = surfaces[0]
        if np.asarray(s.attrs["Unit"]).flat[0] not in ("NanoMeters", b"NanoMeters"):
            raise ValueError("Unsupported Z unit; no image written")
        dx, dy = (spacing(s.attrs[k]) for k in ("X Converter", "Y Converter"))
        z = s[:].astype(float)
        z[z == np.asarray(s.attrs["No Data"]).flat[0]] = np.nan
    good = np.isfinite(z)
    iy, ix = np.nonzero(good)
    if len(ix) < 3:
        raise ValueError("Too few valid pixels")
    coefs, _, rank, _ = np.linalg.lstsq(np.column_stack((ix, iy, np.ones(ix.size))), z[good], rcond=None)
    if rank < 3:
        raise ValueError("Cannot fit a plane")
    h, w = z.shape
    z[~good] = np.nan
    z -= coefs[0] * np.arange(w) + coefs[1] * np.arange(h)[:, None] + coefs[2]
    if mx_proxy:
        from mx_proxy import highpass_fill
        z = highpass_fill(z, dx, dy, 800)
        v = z-z.mean()
        sa, sq, sz = np.mean(np.abs(v)), np.std(v), np.ptp(v)
    z = (z - np.nanmedian(z)) / 1000
    note = "DATX replot | best-fit plane removed; median = 0"
    if not auto_scale:
        note += " | fixed colour limits"
    if mx_proxy:
        note = (f"Free-end spline, 800 um (experimental) | interpolated {np.sum(~good):,} pixels | "
                f"Sa {sa:.1f} / Sq {sq:.1f} / Sz {sz:.1f} nm (not Mx results)")
    if fill_max:
        z, filled, missing = fill_small_holes(z, fill_max, dx, dy)
        note = (f"Display interpolation | interior holes <= {fill_max} pixels | "
                f"filled {filled:,} of {missing:,} missing pixels | plane removed")
        print(f"{src.name}: {filled}/{missing} missing pixels filled", flush=True)
    low, high = scale_bounds(z, good, mode) if auto_scale else (-limit, limit)
    small = height_unit == "nm" or (height_unit == "auto" and auto_scale and max(abs(low),abs(high)) < 1)
    unit, factor = ("nm", 1000.) if small else ("\u00b5m", 1.)
    formatter = FuncFormatter(lambda value, _: f"{value*factor:g}")
    normal = Normalize(low, high)
    cmap = zygo_palette(low, high, z, good)
    fig = plt.figure(figsize=(10.8, 5.4), layout="constrained")
    try:
        grid = fig.add_gridspec(1, 3, width_ratios=(1, 1.08, .032), wspace=.08)
        ax = fig.add_subplot(grid[0, 0])
        surf = fig.add_subplot(grid[0, 1], projection="3d")
        surf.grid(False)
        for axis in (surf.xaxis, surf.yaxis, surf.zaxis):
            axis.set_pane_color((0., 0., 0., 0.))
        im = ax.imshow(z, origin="upper", extent=(-dx/2,(w-.5)*dx,(h-.5)*dy,-dy/2),
                       cmap=cmap, norm=normal, interpolation="nearest")
        ax.set(xlabel="X (um)", ylabel="Y (um)", title="Height map")
        stride = max(1, int(np.ceil(max(h, w)/170)))
        ys, xs = np.mgrid[0:h:stride, 0:w:stride]
        surf.plot_surface(xs*dx, ys*dy, z[::stride, ::stride], rstride=1, cstride=1,
                          cmap=cmap, norm=normal, linewidth=0, antialiased=False)
        surf.set(xlabel="X", ylabel="Y", title=f"3D view | Z ({unit})")
        if auto_scale or height_unit != "auto":
            surf.zaxis.set_major_formatter(formatter)
        surf.set_xlim(0, (w-1)*dx)
        surf.set_ylim(0, (h-1)*dy)
        surf.set_xticks([])
        surf.set_yticks([])
        surf.set_proj_type("ortho")
        surf.view_init(elev=34, azim=-45, roll=0)
        color_opts = {}
        extend = "both"
        if auto_scale:
            ticks = [low, low/2, 0., high/2, high] if low < 0 < high else np.linspace(low, high, 5)
            color_opts = dict(ticks=ticks, format=formatter)
            lo, hi = np.nanmin(z) < low, np.nanmax(z) > high
            extend = "both" if lo and hi else "min" if lo else "max" if hi else "neither"
        cax = fig.add_subplot(grid[0, 2])
        fig.colorbar(im, cax=cax, orientation="vertical", extend=extend,
                     label=f"Relative height ({unit})", **color_opts)
        fig.suptitle(src.stem, fontsize=15)
        if not hide_footer:
            fig.supxlabel(note, fontsize=9)
        target.parent.mkdir(parents=True, exist_ok=True)
        with target.open("xb") as out:
            try:
                metadata = {"Description": note, "Palette": "Zygo reference: sampled blue-green-yellow-red; adaptive P98 transition; linear axis; unofficial",
                            "View": "Orthographic; elevation 34; azimuth -45; roll 0"}
                if auto_scale:
                    metadata["ColorScale"] = f"{mode}; {low*factor:g} to {high*factor:g} {unit}"
                fig.savefig(out, format="png", dpi=165, metadata=metadata)
            except Exception:
                out.close()
                target.unlink(missing_ok=True)
                raise
    finally:
        plt.close(fig)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("paths", type=Path, nargs="*")
    parser.add_argument("--out", type=Path)
    parser.add_argument("--fill-max", type=int, default=0, help="Also export a display copy filling interior holes up to this area in pixels")
    parser.add_argument("--mx-800um", action="store_true", help="Export a separate validated-against-examples 800 um approximation")
    parser.add_argument("--no-footer", action="store_true", help="Omit the processing note beneath the plots")
    scale = parser.add_mutually_exclusive_group()
    scale.add_argument("--limit", type=float, help="Override automatic scaling with symmetric colour limits, micrometres")
    scale.add_argument("--auto-scale", action="store_true", help="Choose symmetric colour limits from the measured heights of each field")
    scale.add_argument("--scale-mode", choices=("minmax","maxabs","p99"))
    scale.add_argument("--choose-scale", action="store_true", help="Prompt for scale and height unit once per batch")
    parser.add_argument("--height-unit", choices=("auto","nm","um"), default="auto")
    args = parser.parse_args()
    mode = args.scale_mode or ("p99" if args.auto_scale else "minmax")
    args.auto_scale = args.limit is None
    if not args.auto_scale and (not np.isfinite(args.limit) or args.limit <= 0):
        parser.error("--limit must be positive")
    if args.fill_max < 0:
        parser.error("--fill-max must not be negative")
    if not args.paths:
        from tkinter import Tk, filedialog
        win = Tk()
        win.withdraw()
        selected = filedialog.askdirectory(title="Select a folder containing DATX files")
        win.destroy()
        if not selected:
            return 0
        args.paths = [Path(selected)]
    if args.choose_scale:
        mode = ask_choice("色标范围（每张图单独计算）", [
            ("minmax","最低到最高：两端向外取整至 1 nm，不强制对称"),
            ("maxabs","最大绝对值：正负对称，保留全部峰谷"),
            ("p99","99% 细节：减少极端峰谷对颜色的影响")], 1)
        if mode is None:
            return 0
        args.height_unit = ask_choice("色标和三维 Z 轴的单位", [
            ("auto","自动"),("nm","纳米 nm"),("um","微米 µm")], 1)
        if args.height_unit is None:
            return 0
    failed = written = skipped = 0
    for item in args.paths:
        item = item.resolve()
        is_dir = item.is_dir()
        root = item if is_dir else item.parent
        files = sorted(root.rglob("*.datx")) if is_dir else [item]
        for src in files:
            try:
                if not src.is_file() or src.suffix.lower() != ".datx":
                    raise ValueError("Expected a DATX file or a directory")
                tag = {"minmax":"最低最高","maxabs":"最大绝对值","p99":"自适应色标"}[mode] if args.auto_scale else f"z{args.limit:g}um"
                if args.height_unit != "auto":
                    tag += "_" + args.height_unit
                tag += "_Zygo原色_正角"
                target = (args.out or root / "DATX_PNG") / src.relative_to(root).with_suffix(f".{tag}.png")
                versions = [(target, 0)]
                if args.mx_800um:
                    versions = [(target.with_suffix(".free800um.png"), 0)]
                if args.fill_max:
                    versions.append((target.with_suffix(f".fill{args.fill_max}.png"), args.fill_max))
                for dst, area in versions:
                    if args.no_footer:
                        dst = dst.with_name(dst.stem + "_无底部文字.png")
                    if dst.exists():
                        skipped += 1
                        continue
                    export(src, dst, args.limit, area, args.mx_800um and not area, args.no_footer, args.auto_scale, mode, args.height_unit)
                    print(f"OK: {dst}", flush=True)
                    written += 1
            except Exception as exc:
                print(f"ERROR: {src}: {exc}", file=sys.stderr)
                failed += 1
    print(f"Exported: {written}; already present: {skipped}; failed: {failed}")
    return int(failed > 0)


if __name__ == "__main__":
    raise SystemExit(main())
