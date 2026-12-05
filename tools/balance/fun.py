#!/usr/bin/env python3
"""재미 곡선 점검: AI 플레이 결과(sim.py)에서 플레이어가 느낄 긴장과 난이도의 흐름을 봅니다.

사용:
  python3 tools/balance/fun.py <sim.json>[,<sim2.json>...] [--png 그림.png] [--waves 웨이브그림.png] [--md]
      [--before 전.json[,...]]   # --png에 조정 전을 점선으로 겹침

sim.json은 sim.py --out 결과입니다. test_runner가 웨이브마다 찍는 PRESSURE 줄(sim.py가 "pressure"로
모음)을 씁니다: 그 웨이브 동안 가장 앞선 적이 길의 어디까지 왔는지(1.0 = 성문), 동시에 있던 적 수, 걸린
시간.

보는 값(docs/BALANCE.md "재미 곡선"):
  - 첫 시도 승률과 기대 시도 횟수(1/승률). 몇 번째 판에서 깨는지가 좌절과 성취의 경계입니다.
  - 아슬아슬한 웨이브 비율: 적이 길의 85% 넘게(성문 바로 앞까지) 온 웨이브. 생명을 잃지 않아도 손에 땀을
    쥐는 순간입니다. 너무 적으면 지루하고(전부 길 초입에서 끝남), 너무 많으면 내내 밀립니다.
  - 한가한 웨이브 비율: 가장 앞선 적이 길의 40%도 못 온 웨이브.
  - 고비 집중도: 잃은 생명 중 설계한 고비(4웨이브 톱니의 셋째 웨이브)와 마지막 웨이브에서 잃은 비율.
    긴장이 의도한 곳에서 오는지 봅니다.
"""
import json, math, sys, statistics as st

PERSONAS = [("expert", 0, "보통 · 숙련"), ("casual", 0, "보통 · 처음"), ("casual", 2, "쉬움 · 처음"), ("expert", 1, "영웅 · 숙련")]
CLOSE = 0.85
CALM = 0.40


def load(paths):
    runs = []
    for p in paths.split(","):
        runs += json.load(open(p))["runs"]
    return runs


def designed_peak(w, n):
    """docs/BALANCE.md의 톱니: 4웨이브 주기에서 셋째(인덱스 2)가 고비, 마지막 웨이브가 절정."""
    return (w - 1) % 4 == 2 or w == n


def level_stats(rs):
    n = len(rs)
    nw = max(r.get("nwaves", 0) for r in rs) or max((p["w"] for r in rs for p in r.get("pressure", [])), default=0)
    won = [r for r in rs if r["result"] == "won"]
    peaks = [[] for _ in range(nw)]
    loss = [0.0] * nw
    for r in rs:
        prev = r["max_lives"] if r.get("max_lives") else None
        for p in r.get("pressure", []):
            if 1 <= p["w"] <= nw:
                peaks[p["w"] - 1].append(p["peak"])
                if prev is not None:
                    loss[p["w"] - 1] += max(prev - p["lives"], 0) / n
                prev = p["lives"]
    allp = [x for ps in peaks for x in ps]
    lost = sum(loss)
    key_lost = sum(l for i, l in enumerate(loss) if designed_peak(i + 1, nw))
    win = len(won) / n
    return {
        "n": n, "nwaves": nw, "win": win,
        "attempts": (1.0 / win) if win > 0 else float("inf"),
        "lives": st.mean([r["lives"] if r["result"] == "won" else 0 for r in rs]),
        "max_lives": rs[0].get("max_lives", 20) or 20,
        # (the game's rule, level.gd: 3 with at most 2 lives lost, 2 with at most half lost)
        "stars": st.mean([(3 if r["lives"] >= r["max_lives"] - 2 else 2 if r["lives"] >= r["max_lives"] // 2 else 1)
                          if r["result"] == "won" else 0 for r in rs]),
        "close": sum(1 for x in allp if x >= CLOSE) / max(len(allp), 1),
        "calm": sum(1 for x in allp if x < CALM) / max(len(allp), 1),
        "peak_by_wave": [st.mean(p) if p else float("nan") for p in peaks],
        "loss_by_wave": loss,
        "lost": lost,
        "key_share": key_lost / lost if lost > 0.05 else float("nan"),
        "reached": st.mean([r.get("wave", 0) for r in rs]),
    }


def table(runs):
    out = {}
    for sk, df, name in PERSONAS:
        for lv in sorted({r["level"] for r in runs}):
            rs = [r for r in runs if r["skill"] == sk and r["diff"] == df and r["level"] == lv and r["result"] != "none"]
            if rs:
                out[(sk, df, lv)] = level_stats(rs)
    return out


def print_table(t, nlev):
    for sk, df, name in PERSONAS:
        if not any((sk, df, lv) in t for lv in range(nlev)):
            continue
        print("== %s" % name)
        print("레벨  승률  시도  생명   별   아슬  한가  고비집중  웨이브별 앞선 적(%)")
        for lv in range(nlev):
            s = t.get((sk, df, lv))
            if not s:
                continue
            att = "%.1f" % s["attempts"] if s["attempts"] != float("inf") else " ∞ "
            ks = "%3.0f%%" % (s["key_share"] * 100) if not math.isnan(s["key_share"]) else "  - "
            print("%3d  %4.0f%%  %4s  %4.1f  %3.1f  %3.0f%%  %3.0f%%   %s     %s" % (
                lv + 1, s["win"] * 100, att, s["lives"], s["stars"], s["close"] * 100, s["calm"] * 100, ks,
                " ".join("%2.0f" % (p * 100) if not math.isnan(p) else " -" for p in s["peak_by_wave"])))


def md(t, nlev):
    head = "| 레벨 | " + " | ".join(n for _, _, n in PERSONAS) + " |"
    rows = [head, "|---|" + "---|" * len(PERSONAS)]
    for lv in range(nlev):
        cells = []
        for sk, df, _ in PERSONAS:
            s = t.get((sk, df, lv))
            cells.append("%d%% · %.1f · %d%%" % (round(s["win"] * 100), s["lives"], round(s["close"] * 100)) if s else "-")
        rows.append("| %d | %s |" % (lv + 1, " | ".join(cells)))
    return "\n".join(rows)


def _font():
    import matplotlib
    from matplotlib import font_manager
    for f in font_manager.findSystemFonts():
        if "NotoSansCJK-Regular" in f or "NotoSansCJKkr" in f:
            font_manager.fontManager.addfont(f)
            matplotlib.rcParams["font.family"] = font_manager.FontProperties(fname=f).get_name()
            break
    matplotlib.rcParams["axes.unicode_minus"] = False


COLORS = {("expert", 0): "#2f6fd0", ("casual", 0): "#e07b39", ("casual", 2): "#3a9d5d", ("expert", 1): "#8a4fc8"}


def plot_campaign(t, nlev, path, names=None, bosses=(), before=None):
    """레벨별 세 패널. before(조정 전 표)가 있으면 같은 색 점선으로 겹쳐 그립니다."""
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    _font()
    xs = list(range(1, nlev + 1))
    fig, axs = plt.subplots(3, 1, figsize=(9.5, 9.6), sharex=True)
    panels = [("첫 시도 승률 (%)", lambda s: s["win"] * 100, (-5, 105)),
              ("남은 생명 (최대 대비 %, 진 판은 0)", lambda s: s["lives"] / s["max_lives"] * 100, (-5, 105)),
              ("아슬아슬한 웨이브 비율 (%): 적이 길의 85% 넘게(성문 앞까지) 온 웨이브", lambda s: s["close"] * 100, (-3, 80))]
    for ax, (label, f, yl) in zip(axs, panels):
        for sk, df, name in PERSONAS:
            ys = [f(t[(sk, df, lv)]) if (sk, df, lv) in t else float("nan") for lv in range(nlev)]
            ax.plot(xs, ys, marker="o", ms=4.5, lw=2.0, color=COLORS[(sk, df)], label=name)
            if before:
                yb = [f(before[(sk, df, lv)]) if (sk, df, lv) in before else float("nan") for lv in range(nlev)]
                ax.plot(xs, yb, lw=1.2, ls="--", color=COLORS[(sk, df)], alpha=0.55)
        for b in bosses:
            ax.axvspan(b + 0.6, b + 1.4, color="#f2c84b", alpha=0.18, lw=0)
        ax.set_ylim(*yl)
        ax.set_title(label, loc="left", fontsize=11)
        ax.grid(alpha=0.25)
        ax.spines[["top", "right"]].set_visible(False)
    axs[0].legend(frameon=False, ncol=4, fontsize=9, loc="lower left")
    axs[-1].set_xticks(xs)
    if names:
        axs[-1].set_xticklabels(["%d\n%s" % (i + 1, n) for i, n in enumerate(names[:nlev])], fontsize=8)
    fig.text(0.99, 0.005, "노란 띠: 보스 레벨" + ("  ·  점선: 조정 전" if before else ""), ha="right", fontsize=8, color="#806010")
    fig.tight_layout()
    fig.savefig(path, dpi=110)


def plot_waves(t, nlev, path, persona=("casual", 0), ref=("expert", 0)):
    """레벨마다 웨이브별: 가장 앞선 적의 위치(선)와 잃은 생명(막대), 설계한 고비(세로 띠)."""
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    _font()
    cols = 4
    rows = (nlev + cols - 1) // cols
    fig, axs = plt.subplots(rows, cols, figsize=(14, 3.1 * rows), squeeze=False)
    for lv in range(rows * cols):
        ax = axs[lv // cols][lv % cols]
        s = t.get((persona[0], persona[1], lv))
        if lv >= nlev or not s:
            ax.axis("off")
            continue
        nw = s["nwaves"]
        xs = list(range(1, nw + 1))
        for w in xs:
            if designed_peak(w, nw):
                ax.axvspan(w - 0.45, w + 0.45, color="#f2c84b", alpha=0.25, lw=0)
        ax.bar(xs, s["loss_by_wave"], color="#d24b4b", alpha=0.75, width=0.6, label="잃은 생명(처음)")
        ax2 = ax.twinx()
        r = t.get((ref[0], ref[1], lv))
        if r:
            ax2.plot(xs, [p * 100 for p in r["peak_by_wave"]], color=COLORS[ref], lw=1.4, marker=".", label="앞선 적(숙련)")
        ax2.plot(xs, [p * 100 for p in s["peak_by_wave"]], color=COLORS[persona], lw=2.0, marker="o", ms=3.5, label="앞선 적(처음)")
        ax2.axhline(CLOSE * 100, color="#999", lw=0.8, ls="--")
        ax2.set_ylim(0, 105)
        ax.set_ylim(0, max(6, max(s["loss_by_wave"]) * 1.15))
        ax.set_xticks(xs)
        ax.tick_params(labelsize=7)
        ax2.tick_params(labelsize=7)
        ax.set_title("레벨 %d  (처음 승률 %d%%)" % (lv + 1, round(s["win"] * 100)), fontsize=10, loc="left")
        ax.spines[["top"]].set_visible(False)
        if lv == 0:
            h1, l1 = ax.get_legend_handles_labels()
            h2, l2 = ax2.get_legend_handles_labels()
            ax.legend(h1 + h2, l1 + l2, fontsize=7, frameon=False, loc="upper left")
    fig.text(0.01, 0.005, "선: 웨이브 동안 가장 앞선 적이 온 위치(%, 100 = 성문), 점선 85%  ·  막대: 그 웨이브에서 잃은 생명(판 평균)  ·  노란 띠: 설계한 고비와 마지막 웨이브",
             fontsize=8, color="#444")
    fig.tight_layout(rect=(0, 0.02, 1, 1))
    fig.savefig(path, dpi=100)


if __name__ == "__main__":
    a = sys.argv[1:]
    runs = load(a[0])
    t = table(runs)
    nlev = 1 + max(k[2] for k in t)
    print_table(t, nlev)
    names = None
    if "--names" in a:
        names = a[a.index("--names") + 1].split(",")
    bosses = [int(x) - 1 for x in a[a.index("--bosses") + 1].split(",")] if "--bosses" in a else []
    before = table(load(a[a.index("--before") + 1])) if "--before" in a else None
    if "--png" in a:
        plot_campaign(t, nlev, a[a.index("--png") + 1], names, bosses, before)
    if "--waves" in a:
        plot_waves(t, nlev, a[a.index("--waves") + 1])
    if "--md" in a:
        print(md(t, nlev))
