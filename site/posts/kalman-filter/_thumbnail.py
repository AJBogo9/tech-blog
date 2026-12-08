# the listing thumbnail, drawn from the post's own drive and filter: ../../../.venv/bin/python _thumbnail.py
# speed from pairs of GPS fixes (dots), the true speed (grey) and the Kalman estimate (blue), dark like the other thumbnails
import io
import re
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402
from PIL import Image  # noqa: E402

here = Path(__file__).parent
cell = re.search(r"```\{python\}\n#\| label: lst-kalman\n(.*?)```", (here / "index.tmd").read_text(), re.S).group(1)
exec(cell)

states = kalman(fixes, 2.0, GPS_NOISE)[0]  # the demo's default settings
naive = np.diff(fixes) / T  # speed from each pair of fixes

bg = "#111727"  # the background of the KL and PCA thumbnails
fig, ax = plt.subplots(figsize=(12, 6.75), dpi=100)
fig.patch.set_facecolor(bg)
ax.set_facecolor(bg)
ax.plot(t, speed, color="#9aa3b5", lw=9, alpha=0.55, solid_capstyle="round", label="true speed")
ax.plot(t[1:], naive, "o", color="#f28e2b", ms=8, alpha=0.9, label="speed from two GPS fixes")
ax.plot(t[1:], states[:, 1], color="#6fa8dc", lw=4.5, label="Kalman filter")
ax.set_xlim(0, 80)
lo, hi = naive.min(), naive.max()
ax.set_ylim(lo - 1.5, hi + 0.45 * (hi - lo))  # every dot inside, headroom for the legend
for s in ax.spines.values():
    s.set_visible(False)
ax.set_xticks([])
ax.set_yticks([])
leg = ax.legend(loc="upper right", frameon=False, fontsize=19, labelcolor="#d7dce5", handlelength=1.6)
fig.subplots_adjust(left=0.03, right=0.97, top=0.97, bottom=0.04)

buf = io.BytesIO()
fig.savefig(buf, format="png", facecolor=bg)
img = Image.open(buf).convert("RGB")
img.save(here / "thumbnail.webp", "WEBP", quality=82, method=6)
print("thumbnail.webp", img.size, (here / "thumbnail.webp").stat().st_size, "bytes")
