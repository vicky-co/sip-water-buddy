"""Paints the bookcase's wood textures. Both repeat without a visible join.

    python3 tool/build_wood.py
"""
import numpy as np
from PIL import Image

rng = np.random.default_rng(7)


def noise(h, w, cells_y, cells_x):
    """Smooth noise in [-1, 1] that wraps at both edges."""
    grid = rng.uniform(-1, 1, (cells_y, cells_x))
    y = np.arange(h) * cells_y / h
    x = np.arange(w) * cells_x / w
    y0, x0 = y.astype(int), x.astype(int)
    fy, fx = y - y0, x - x0
    fy, fx = fy * fy * (3 - 2 * fy), fx * fx * (3 - 2 * fx)
    y1, x1 = (y0 + 1) % cells_y, (x0 + 1) % cells_x
    top = grid[y0][:, x0] * (1 - fx) + grid[y0][:, x1] * fx
    bottom = grid[y1][:, x0] * (1 - fx) + grid[y1][:, x1] * fx
    return top * (1 - fy[:, None]) + bottom * fy[:, None]


def plank(h, w):
    """Flowing grain running down one plank, with a knot or two."""
    x = np.tile(np.arange(w, dtype=float), (h, 1))
    y = np.tile(np.arange(h, dtype=float)[:, None], (1, w))
    # Slow sideways wander gives the arches and waves of the figure.
    warp = (noise(h, w, 4, 2) * 46 + noise(h, w, 9, 4) * 16
            + noise(h, w, 40, 14) * 3)
    knot_dark = np.zeros((h, w))
    for _ in range(rng.integers(1, 3)):
        kx, ky = rng.uniform(0.25, 0.75) * w, rng.uniform(0, h)
        r = rng.uniform(7, 13)
        dy = (y - ky + h / 2) % h - h / 2
        dx = x - kx
        d = np.hypot(dx, dy / 2.2)
        # Grain bends round a knot and tightens into rings inside it.
        warp += np.sign(dx) * r * 2.4 * np.exp(-((d / (r * 2.6)) ** 2))
        knot_dark = np.maximum(knot_dark, np.exp(-((d / r) ** 4)))
    rings = (x + warp) / rng.uniform(19, 27) + noise(h, w, 3, 5) * 1.6
    saw = rings % 1
    line = np.exp(-(((saw - 0.5) / 0.13) ** 2))          # the dark ring
    fine = np.exp(-((((rings * 3.7) % 1 - 0.5) / 0.16) ** 2))
    pores = noise(h, w, 90, w // 2)                      # short streaks
    tone = (0.56 + noise(h, w, 3, 3) * 0.16 + noise(h, w, 7, 12) * 0.09
            - line * (0.30 + noise(h, w, 6, 6) * 0.14)
            - fine * 0.08 + pores * 0.07 - knot_dark * 0.45)
    return np.clip(tone, 0, 1)


def colour(tone):
    stops = np.array([0.0, 0.22, 0.45, 0.66, 1.0])
    colours = np.array([[22, 9, 4], [50, 24, 11], [92, 48, 22],
                        [128, 72, 31], [176, 112, 55]])
    return np.stack([np.interp(tone, stops, colours[:, c]) for c in range(3)],
                    axis=-1)


def save(array, path):
    Image.fromarray(np.clip(array, 0, 255).astype(np.uint8)).save(
        path, quality=88)


# The back of the case: upright planks with dark seams.
H, W = 1024, 768
widths = [186, 204, 178, 200]
panel = []
for w in widths:
    image = colour(plank(H, w)) * rng.uniform(0.88, 1.08)
    image[:, :2] *= 0.22       # seam
    image[:, 2:4] *= 1.22      # light caught on the next plank's edge
    image[:, -2:] *= 0.45
    panel.append(image)
save(np.concatenate(panel, axis=1), 'assets/wood/panel.jpg')

# Shelves and uprights: one long board, grain running along it.
board = colour(plank(1024, 160)) * 1.08
save(np.rot90(board), 'assets/wood/board.jpg')
