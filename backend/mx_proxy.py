"""Offline comparative model, not ZYGO Mx. Heights in nm, lateral units in um."""
import numpy as np
from scipy import ndimage, sparse
from scipy.linalg import solveh_banded
from scipy.sparse.linalg import spsolve


def harmonic_fill(z):
    """Fill missing cells from their measured neighbours."""
    good = np.isfinite(z)
    y, x = np.where(~good)
    if not len(x):
        return z
    h, w = z.shape
    idx = np.full(z.shape, -1)
    idx[y, x] = np.arange(len(x))
    degree = np.zeros(len(x))
    rhs = degree.copy()
    rr, cc = [], []
    for sy, sx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
        v = np.flatnonzero((x + sx >= 0) & (y + sy >= 0) & (x + sx < w) & (y + sy < h))
        yy, xx = y[v] + sy, x[v] + sx
        j = idx[yy, xx]
        degree[v] += 1
        rhs[v[j < 0]] += z[yy[j < 0], xx[j < 0]]
        rr.extend(v[j >= 0])
        cc.extend(j[j >= 0])
    op = sparse.diags(degree, format="csr") - sparse.csr_matrix(
        (np.ones(len(rr)), (rr, cc)), shape=(len(x), len(x))
    )
    out = z.copy()
    out[y, x] = spsolve(op, rhs)
    return out


def highpass_fill(z, dx, dy, period, fill_missing=True):
    if not np.isclose(dx, dy):
        raise ValueError("This preset was checked only with square pixels")
    good = np.isfinite(z)
    h, w = z.shape
    support = z[tuple(ndimage.distance_transform_edt(~good, return_distances=False, return_indices=True))]
    if min(h,w)<3 or period<=2*dx:
        raise ValueError("Grid too small or cutoff not resolved")
    # Free-end second-difference penalty (beta=0), applied to columns then rows.
    alpha = 1/(2*np.sin(np.pi*dx/period))
    low = support
    for axis, n in enumerate((h,w)):
        d2 = sparse.diags([1.,-2.,1.], [0,1,2], shape=(n-2,n))
        matrix = sparse.eye(n) + alpha**4*(d2.T@d2)
        ab = np.zeros((3,n))
        for j in range(3):
            ab[j,:n-j] = matrix.diagonal(-j)
        solved = solveh_banded(ab, low if axis==0 else low.T, lower=True, check_finite=False)
        low = solved if axis==0 else solved.T
    result = z-low
    return harmonic_fill(result) if fill_missing else result
