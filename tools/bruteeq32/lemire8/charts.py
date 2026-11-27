# AI-assisted (Claude), human review required. Static charts for the lemire8 blog post (data: job 3167, run 1).
import matplotlib
matplotlib.use("svg")
import matplotlib.pyplot as plt
plt.rcParams.update({"font.family": "DejaVu Sans", "font.size": 10, "svg.fonttype": "none"})
GREY, BLUE, TXT, SUB = "#b8b6ae", "#2a6fdb", "#222222", "#666666"

# 1. single call: all valid vs half invalid
rows = [("naive", 3.861, 4.355), ("multiply-first", 1.891, 3.271), ("Bob, length test first", 1.689, 3.135),
        ("fastswar", 1.545, 3.030), ("Bob (masked shift)", 1.686, 1.667), ("new mask test (so32)", 1.601, 1.630),
        ("fastswar, branch-free", 1.643, 1.599), ("Koekkoek (no validation)", 1.177, 1.198)]
fig, ax = plt.subplots(figsize=(7.6, 3.9))
for i, (name, v, m) in enumerate(rows):
    y = len(rows) - 1 - i
    ax.plot([v, m], [y, y], color=GREY, lw=2, zorder=1)
    ax.scatter([v], [y], color=GREY, s=36, zorder=2)
    ax.scatter([m], [y], color=BLUE, s=36, zorder=3)
    d = m - v
    ax.text(4.95, y, f"{'+' if d >= 0 else '−'}{abs(d):.2f}", va="center", ha="right",
            color=TXT if abs(d) > 0.5 else SUB)
ax.set_yticks(range(len(rows))); ax.set_yticklabels([r[0] for r in reversed(rows)])
ax.set_xlim(0, 5); ax.set_xticks([0, 1, 2, 3, 4]); ax.set_xlabel("ns per string (one call per string)", color=SUB)
for s in ("top", "right", "left"): ax.spines[s].set_visible(False)
ax.grid(axis="x", color="#e6e6e6"); ax.set_axisbelow(True); ax.tick_params(axis="y", length=0)
ax.scatter([], [], color=GREY, s=36, label="all valid"); ax.scatter([], [], color=BLUE, s=36, label="50% invalid, random lengths")
ax.legend(loc="lower right", bbox_to_anchor=(0.86, 0.0), frameon=False, fontsize=9)
ax.set_title("Branchy parsers lose ~1.5 ns when half the strings are invalid", loc="left", fontsize=12, color=TXT)
ax.set_ylim(-0.6, len(rows) - 0.2); ax.text(4.95, len(rows) - 0.55, "change", ha="right", color=SUB, fontsize=9)
fig.text(0.01, 0.01, "M2 Ultra, Apple clang -O3, 20M strings, best of 5", color=SUB, fontsize=8)
fig.tight_layout(rect=(0, 0.03, 1, 1)); fig.savefig("lemire8_mispredict.svg")

# 2. batch loop, half invalid
rows = [("naive", 4.752, 0), ("multiply-first", 2.419, 0), ("fastswar", 2.290, 0), ("Bob, length test first", 2.247, 0),
        ("Bob (masked shift)", 0.537, 1), ("fastswar, branch-free", 0.496, 1), ("new mask test, 64-bit product", 0.442, 1),
        ("new mask test, 32-bit (so32)", 0.364, 1), ("hand-written NEON UDOT", 0.316, 1)]
fig, ax = plt.subplots(figsize=(7.6, 3.9))
for i, (name, ns, vec) in enumerate(rows):
    y = len(rows) - 1 - i
    c = BLUE if "so32" in name else GREY
    ax.barh(y, ns, height=0.6, color=c, alpha=1.0 if vec else 0.45)
    ax.text(ns + 0.06, y, f"{ns:.2f}", va="center", color=TXT if "so32" in name else SUB)
ax.set_yticks(range(len(rows))); ax.set_yticklabels([r[0] for r in reversed(rows)])
ax.set_xlim(0, 5.3); ax.set_xticks([])
for s in ("top", "right", "bottom", "left"): ax.spines[s].set_visible(False)
ax.tick_params(axis="y", length=0)
ax.set_title("In a loop, the new mask test parses a string in 0.36 ns", loc="left", fontsize=12, color=TXT)
ax.text(5.3, 0.2, "ns per string, half invalid\nfaded: clang did not vectorize (branches)", ha="right", va="bottom", color=SUB, fontsize=8.5)
fig.text(0.01, 0.01, "M2 Ultra, clang -O3 -mcpu=native, batches of 4096, 20M strings, best of 5", color=SUB, fontsize=8)
fig.tight_layout(rect=(0, 0.03, 1, 1)); fig.savefig("lemire8_loop.svg")
