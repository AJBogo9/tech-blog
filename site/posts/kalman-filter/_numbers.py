# every number the prose of index.tmd uses: ../../../.venv/bin/python _numbers.py
# runs the post's own model cell (label lst-kalman), so the numbers and the post cannot drift
import re
from pathlib import Path

import numpy as np

src = Path(__file__).with_name("index.tmd").read_text()
cell = re.search(r"```\{python\}\n#\| label: lst-kalman\n(.*?)```", src, re.S).group(1)
exec(cell)

DEFAULT = (2.0, 4.0)  # the demo's starting settings: speed change (m/s), GPS noise (m)
LOW, HIGH = 0.1, 20.0  # the speed changes the demo asks to try


def slider_steps(lo, hi):
    # the demo's slider values: 10^(k/10) to two significant figures
    return [float(f"{10 ** (k / 10):.2g}") for k in range(lo, hi + 1)]


def run(speed_change, gps_noise, fx=fixes):
    s, K, P = kalman(fx, speed_change, gps_noise)
    err = s[:, 0] - pos[1:]
    serr = s[:, 1] - speed[1:]
    return dict(s=s, K=K, P=P, err=err, serr=serr, rms=np.sqrt(np.mean(err**2)), srms=np.sqrt(np.mean(serr**2)))


def steady_gains(lam):
    # Kalata's closed form, lam = sigma_a T^2 / sigma_r, as in the post's figure cell
    root = np.sqrt(lam**2 + 8 * lam)
    return ((lam + 4) * root - lam**2 - 8 * lam) / 8, (lam**2 + 4 * lam - lam * root) / 4


def steady_by_iteration(sa, sr, n=2000):
    # the Riccati recursion run to its fixed point, as a check on the closed form
    F = np.array([[1, T], [0, 1]])
    g = np.array([T**2 / 2, T])
    P = np.eye(2) * 1e3
    for _ in range(n):
        P = F @ P @ F.T + sa**2 * np.outer(g, g)
        K = P[:, 0] / (P[0, 0] + sr**2)
        P = P - np.outer(K, P[0])
    return K


def p(label, value, fmt=".2f"):
    print(f"{label:<62} {value:{fmt}}")


print("== the job and the drive")
p("GPS sd along the road (m)", GPS_NOISE, ".1f")
p("mean distance of a 2-D fix with that sd per axis (m)", GPS_NOISE * np.sqrt(np.pi / 2))
p("cruise speed (m/s)", CRUISE)
p("braking starts (s)", 20, "d")
p("car stops (s)", 20 + CRUISE / BRAKE)
p("pulls away (s)", 40, "d")
p("back at cruise speed (s)", 40 + CRUISE / PULL)
p("seconds of braking + pulling away", CRUISE / BRAKE + CRUISE / PULL)
p("drive length (s)", t[-1], ".0f")
p("number of fixes", t.size, "d")
p("distance driven (m)", pos[-1], ".0f")
p("RMS error of the fixes (m)", np.sqrt(np.mean((fixes - pos) ** 2)))
p("largest error of a fix (m)", np.abs(fixes - pos).max())
p("RMS speed change per second over the drive (m/s)", np.sqrt(np.mean(np.diff(speed) ** 2)))
p("speed sd from two fixes, sqrt(2)*sd (m/s)", np.sqrt(2) * GPS_NOISE)

print("\n== the demo, default", DEFAULT)
d = run(*DEFAULT)
p("RMS position error of the estimate (m)", d["rms"])
p("RMS position error of the fixes from t=1 (m)", np.sqrt(np.mean((fixes[1:] - pos[1:]) ** 2)))
p("RMS speed error (m/s)", d["srms"])
p("gain at the end: position", d["K"][-1, 0])
p("gain at the end: speed (1/s)", d["K"][-1, 1])
p("filter's own position sd at the end (m)", np.sqrt(d["P"][-1, 0, 0]))
p("filter's own speed sd at the end (m/s)", np.sqrt(d["P"][-1, 1, 1]))

for sc in (LOW, HIGH):
    r = run(sc, 4.0)
    brake = (t[1:] >= 20) & (t[1:] < 40)
    print(f"\n== speed change {sc}")
    p("RMS position error (m)", r["rms"])
    p("largest distance ahead of the car while braking/stopped (m)", r["err"][brake].max())
    p("largest distance behind the car (m)", -r["err"].min())
    p("largest distance behind the car after 40 s (m)", -r["err"][t[1:] >= 40].min())
    stand = (t[1:] >= 20 + CRUISE / BRAKE) & (t[1:] <= 40)
    p("lowest speed estimate while the car stands (m/s)", r["s"][stand, 1].min())
    p("RMS speed error (m/s)", r["srms"])
    p("largest speed error (m/s)", np.abs(r["serr"]).max())
    p("largest speed error after 10 s (m/s)", np.abs(r["serr"][t[1:] >= 10]).max())
    p("gain at the end: position", r["K"][-1, 0])
    p("gain at the end: speed (1/s)", r["K"][-1, 1])
    p("filter's own position sd at the end (m)", np.sqrt(r["P"][-1, 0, 0]))
    slow = t[1:][(t[1:] >= 20) & (r["s"][:, 1] < 1.0)]
    p("first time the speed estimate is below 1 m/s (s)", slow[0] if slow.size else np.nan, ".0f")
    p("lowest speed estimate during the stop (m/s)", r["s"][(t[1:] >= 20) & (t[1:] <= 40), 1].min())

print("\n== only the ratio matters")
h = run(1.0, 2.0)
p("max |estimate(1.0, 2.0) - estimate(2.0, 4.0)| (m)", np.abs(h["s"][:, 0] - d["s"][:, 0]).max(), ".2e")
p("filter's own position sd at (1.0, 2.0) (m)", np.sqrt(h["P"][-1, 0, 0]))
p("RMS position error at (1.0, 2.0) (m)", h["rms"])
h5, h04 = run(2.0, 20.0), run(0.4, 4.0)
p("max |estimate(2.0, 20) - estimate(0.40, 4.0)| (m)", np.abs(h5["s"] - h04["s"]).max(), ".2e")

print("\n== the best setting for this drive (GPS noise 4.0 m)")
steps = slider_steps(-17, 15)
rp = [run(sc, 4.0)["rms"] for sc in steps]
rv = [run(sc, 4.0)["srms"] for sc in steps]
p("speed change with the smallest RMS position error (m/s)", steps[int(np.argmin(rp))], ".1f")
p("speed change with the smallest RMS speed error (m/s)", steps[int(np.argmin(rv))], ".1f")
best = []
for seed in range(200):
    fx = simulate_drive(seed=seed)[3]
    best.append(steps[int(np.argmin([run(sc, 4.0, fx)["rms"] for sc in steps]))])
p("median best over 200 seeds (m/s)", np.median(best), ".1f")
p("10th percentile of best over 200 seeds (m/s)", np.percentile(best, 10), ".1f")
p("90th percentile of best over 200 seeds (m/s)", np.percentile(best, 90), ".1f")

print("\n== theory: one update at t = 10 s, default")
k = int(np.where(t == 10)[0][0]) - 1  # row of the fix at 10 s
Pm = d["P"][k - 1]
F = np.array([[1, T], [0, 1]])
g = np.array([T**2 / 2, T])
Pp = F @ Pm @ F.T + DEFAULT[0] ** 2 * np.outer(g, g)
p("predicted position sd at 10 s (m)", np.sqrt(Pp[0, 0]))
p("weight on the fix at 10 s", Pp[0, 0] / (Pp[0, 0] + DEFAULT[1] ** 2))
p("speed gain at 10 s (1/s)", Pp[1, 0] / (Pp[0, 0] + DEFAULT[1] ** 2))
p("position sd after the update at 10 s (m)", np.sqrt(d["P"][k][0, 0]))

print("\n== theory: the gain settles")
lam = DEFAULT[0] * T / DEFAULT[1]
a, b = steady_gains(lam)
p("tracking index at the default", lam)
p("steady-state alpha (Kalata)", a, ".3f")
p("steady-state beta (Kalata)", b, ".3f")
gk = d["K"][1:, 0]
p("gain at the first update (t = 2 s)", gk[0])
settled = t[2:][np.abs(gk - a) < 0.01 * a]
p("first time the position gain is within 1 % of alpha (s)", settled[0], ".0f")
for sc in (LOW, HIGH):
    gl = run(sc, 4.0)["K"][1:, 0]
    al = steady_gains(sc * T / 4.0)[0]
    st = t[2:][np.abs(gl - al) < 0.01 * al]
    p(f"speed change {sc}: alpha", al, ".3f")
    p(f"speed change {sc}: first time within 1 % of alpha (s)", st[0], ".0f")


def alpha_beta(fx, alpha, beta):
    # fixed-weight tracker with the same start as the Kalman filter
    s = np.array([fx[1], (fx[1] - fx[0]) / T])
    out = [s]
    for z in fx[2:]:
        x_pred = s[0] + T * s[1]
        resid = z - x_pred
        s = np.array([x_pred + alpha * resid, s[1] + beta / T * resid])
        out.append(s)
    return np.array(out)


ab = alpha_beta(fixes, a, b)
late = t[1:] >= 20
p("max |Kalman - alpha-beta| position from 20 s (m)", np.abs(ab[late, 0] - d["s"][late, 0]).max(), ".2e")
p("max |Kalman - alpha-beta| speed from 20 s (m/s)", np.abs(ab[late, 1] - d["s"][late, 1]).max(), ".2e")
p("closed form vs Riccati iteration, worst gain difference", max(np.abs(np.array(steady_gains(sc * T**2 / sr)) - steady_by_iteration(sc, sr)).max() for sc in (0.1, 2.0, 20.0) for sr in (0.5, 4.0, 20.0)), ".1e")

print("\n== theory: the scalar random walk, step sd 2 m, GPS sd 4 m")
q, r = 2.0**2, 4.0**2
rho = q / r
K1 = (-rho + np.sqrt(rho**2 + 4 * rho)) / 2
p("q / r", rho)
p("steady-state gain", K1, ".3f")
pv = 10.0
for _ in range(1000):
    pm = pv + q
    Kit = pm / (pm + r)
    pv = (1 - Kit) * pm
p("steady-state gain by iterating", Kit, ".3f")

print("\n== failure modes: a 30 m multipath jump at the default")
jump = 30.0
p("position estimate moves by (m)", a * jump)
p("speed estimate moves by (m/s)", b / T * jump)
Pp_ss = F @ d["P"][-2] @ F.T + DEFAULT[0] ** 2 * np.outer(g, g)
S = Pp_ss[0, 0] + DEFAULT[1] ** 2
p("sd of the predicted surprise (m)", np.sqrt(S))
p("jump in those sd", jump / np.sqrt(S))
