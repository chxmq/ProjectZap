#!/usr/bin/env python3
"""Cost and accuracy tables for Zap, as markdown.

  python3 scripts/zap_report.py                       # live use: ~/Library/Logs/Zap/events.jsonl
  python3 scripts/zap_report.py --runs /tmp/zap-eval/runs   # plus eval runs (EvalTests)
  python3 scripts/zap_report.py --selftest

Standard library only. Prices are USD per 1M tokens, standard tier, checked 2026-12-04 on the
providers' pricing pages; local models cost nothing per call.
"""
import argparse
import glob
import json
import os
import statistics
from collections import defaultdict

PRICES = {  # model: (input, output) USD per 1M tokens
    "claude-opus-5-5": (4.00, 20.00),
    "claude-sonnet-5-5": (2.00, 10.00),
    "claude-haiku-5-5": (0.10, 0.50),
    "gemini-4-hydrogen": (1.50, 7.50),
    "gemini-3.5-flash-lite": (0.30, 2.50),
    "gemini-3.8-flash": (0.75, 3.75),  # $1.50 / $7.50 from 2027-01-01
    "gpt-6.1-terra": (1.00, 5.00),
    "gpt-6-luna": (0.10, 0.50),
    "qwen/qwen3.8-27b": (0.80, 4.00),  # Groq preview
}
LOCAL = {"ollama", "customLocal"}
CLICK_LAYERS_EXCLUDED = {"key", "type", "info", "url", "launch", "choice"}


def cost(provider, model, tokens_in, tokens_out):
    """USD for one call; None when the model has no known price."""
    if provider in LOCAL:
        return 0.0
    price = PRICES.get(model)
    if price is None:
        return None
    return (tokens_in or 0) / 1e6 * price[0] + (tokens_out or 0) / 1e6 * price[1]


def read_jsonl(path):
    rows = []
    if os.path.exists(path):
        with open(path) as f:
            for line in f:
                line = line.strip()
                if line:
                    try:
                        rows.append(json.loads(line))
                    except json.JSONDecodeError:
                        pass
    return rows


def pct(values, q):
    values = sorted(v for v in values if v is not None)
    if not values:
        return None
    return values[min(len(values) - 1, int(round(q * (len(values) - 1))))]


def fmt(v, kind="n"):
    if v is None:
        return "–"
    if kind == "$":
        return "free" if v == 0 else f"${v:.4f}" if v < 1 else f"${v:,.2f}"
    if kind == "%":
        return f"{v * 100:.0f}%"
    if kind == "s":
        return f"{v / 1000:.1f}s"
    return f"{v:,.0f}" if isinstance(v, (int, float)) else str(v)


def table(headers, rows):
    out = ["| " + " | ".join(headers) + " |", "|" + "|".join(["---"] * len(headers)) + "|"]
    out += ["| " + " | ".join(str(c) for c in r) + " |" for r in rows]
    return "\n".join(out)


def mean(values):
    values = [v for v in values if v is not None]
    return statistics.mean(values) if values else None


def eval_section(runs_dir):
    files = [f for f in sorted(glob.glob(os.path.join(runs_dir, "*.jsonl"))) if not f.endswith(".usage.jsonl")]
    ground_rows, plan_rows = [], []
    for path in files:
        rows = read_jsonl(path)
        if not rows:
            continue
        provider = rows[0].get("provider", "?")
        model = rows[0].get("chosenModel", "?")
        name = f"{provider}/{model}"

        def call_cost(r):
            return cost(r.get("provider"), r.get("model") or r.get("chosenModel"), r.get("in"), r.get("out"))

        g = [r for r in rows if r.get("kind") == "ground"]
        if g:
            hits = [r for r in g if r.get("hit")]
            pointed = [r for r in g if r.get("pointed")]
            wrong = [r for r in pointed if not r.get("hit")]
            text = [r for r in g if r.get("targetType") == "text"]
            icon = [r for r in g if r.get("targetType") == "icon"]
            costs = [call_cost(r) for r in g]
            total = sum(c for c in costs if c is not None) if any(c is not None for c in costs) else None
            ground_rows.append([
                name, len(g),
                fmt(len(hits) / len(g), "%"),
                fmt(len([r for r in text if r.get("hit")]) / len(text), "%") if text else "–",
                fmt(len([r for r in icon if r.get("hit")]) / len(icon), "%") if icon else "–",
                fmt(len(wrong) / len(g), "%"),
                fmt(len([r for r in pointed if r.get("hit")]) / len(pointed), "%") if pointed else "–",
                fmt(len([r for r in g if "confidence" not in r and not r.get("error")]) / len(g), "%"),
                fmt(pct([r.get("distPt") for r in g], 0.5)),
                fmt(pct([r.get("ms") for r in g], 0.5), "s"), fmt(pct([r.get("ms") for r in g], 0.9), "s"),
                fmt(mean([r.get("in") for r in g])), fmt(mean([r.get("out") for r in g])),
                fmt(total / len(g) if total is not None else None, "$"),
                fmt(total / len(hits) if total is not None and hits else None, "$"),
                len([r for r in g if r.get("error")]),
            ])
        p = [r for r in rows if r.get("kind") == "plan"]
        if p:
            costs = [call_cost(r) for r in p]
            total = sum(c for c in costs if c is not None) if any(c is not None for c in costs) else None
            plan_rows.append([
                name, len(p), fmt(mean([r.get("recall") for r in p]), "%"),
                len([r for r in p if r.get("clarify")]), fmt(mean([r.get("steps") for r in p])),
                fmt(pct([r.get("ms") for r in p], 0.5), "s"),
                fmt(mean([r.get("in") for r in p])), fmt(mean([r.get("out") for r in p])),
                fmt(total / len(p) if total is not None else None, "$"),
                len([r for r in p if r.get("error")]),
            ])
    out = []
    if ground_rows:
        out.append("### Eval: finding the target (ground)\n")
        out.append("*Wrong box* = the app would have pointed (confidence ≥ 0.55) at the wrong place: the hallucination rate. "
                   "*Right when pointed* = of the boxes it would show, how many were right.\n")
        out.append(table(["Model", "Cases", "Hit", "Hit (text)", "Hit (icon)", "Wrong box", "Right when pointed",
                          "No confidence", "Median miss (pt)", "p50", "p90", "Avg in", "Avg out", "$/call",
                          "$/correct hit", "Errors"], ground_rows))
    if plan_rows:
        out.append("\n### Eval: planning\n")
        out.append("*Label recall* = share of the labels a finished run clicked that the new plan names, in order.\n")
        out.append(table(["Model", "Cases", "Label recall", "Asked to clarify", "Avg steps", "p50", "Avg in", "Avg out",
                          "$/call", "Errors"], plan_rows))
    return "\n".join(out)


def live_section(events_path):
    events = read_jsonl(events_path)
    usage = [e for e in events if e.get("type") == "usage"]
    steps = [e for e in events if e.get("type") == "step"]
    tasks = [e for e in events if e.get("type") == "task"]
    if not events:
        return f"No live events yet in {events_path}."
    out = [f"### Live use ({len(tasks)} guided tasks, {len(usage)} model calls)\n"]

    by = defaultdict(list)
    for u in usage:
        by[(u.get("job"), u.get("provider"), u.get("model"))].append(u)
    rows = []
    for (job, provider, model), us in sorted(by.items(), key=lambda kv: str(kv[0])):
        costs = [cost(provider, model, u.get("in"), u.get("out")) for u in us]
        known = [c for c in costs if c is not None]
        rows.append([job, f"{provider}/{model}", len(us), fmt(mean([u.get("in") for u in us])),
                     fmt(mean([u.get("out") for u in us])), fmt(pct([u.get("ms") for u in us], 0.5), "s"),
                     fmt(mean(known) if known else None, "$"), fmt(sum(known) if known else None, "$")])
    if rows:
        out.append(table(["Job", "Model", "Calls", "Avg in", "Avg out", "p50", "$/call", "Total"], rows))

    run_cost = defaultdict(float)
    for u in usage:
        c = cost(u.get("provider"), u.get("model"), u.get("in"), u.get("out"))
        if u.get("run") and c is not None:
            run_cost[u["run"]] += c
    if tasks:
        finished = [t for t in tasks if t.get("outcome") == "finished"]
        per_task = [run_cost.get(t.get("run"), 0.0) for t in tasks if t.get("run")]
        click_steps = [s for s in steps if s.get("layer") not in CLICK_LAYERS_EXCLUDED]
        layers = defaultdict(int)
        for s in click_steps:
            layers[s.get("layer")] += 1
        out.append("")
        out.append(table(["Tasks", "Finished", "First-click right (click steps)", "Recoveries / task",
                          "$ / task (p50)", "$ / task (p90)", "$ / 100 tasks (mean)"], [[
            len(tasks), fmt(len(finished) / len(tasks), "%"),
            fmt(len([s for s in click_steps if s.get("firstClick")]) / len(click_steps), "%") if click_steps else "–",
            f"{mean([t.get('recoveries', 0) for t in tasks]):.2f}",
            fmt(pct(per_task, 0.5), "$"), fmt(pct(per_task, 0.9), "$"),
            fmt(mean(per_task) * 100 if per_task else None, "$"),
        ]]))
        if layers:
            out.append("\nHow click targets were found: " + ", ".join(
                f"{k} {v / len(click_steps) * 100:.0f}%" for k, v in sorted(layers.items(), key=lambda kv: -kv[1])))
    return "\n".join(out)


def _selftest():
    assert cost("anthropic", "claude-opus-5-5", 1_000_000, 0) == 4.0
    assert abs(cost("anthropic", "claude-opus-5-5", 9000, 1500) - (0.036 + 0.03)) < 1e-9
    assert cost("ollama", "qwen3-vl:8b", 10**9, 10**9) == 0.0
    assert cost("gemini", "unknown-model", 1, 1) is None
    assert pct([3, 1, 2], 0.5) == 2 and pct([], 0.5) is None
    assert fmt(0.25, "%") == "25%" and fmt(1500, "s") == "1.5s"
    print("selftest ok")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--events", default=os.path.expanduser("~/Library/Logs/Zap/events.jsonl"))
    ap.add_argument("--runs", help="EvalTests runs folder ($ZAP_EVAL_DIR/runs)")
    ap.add_argument("--selftest", action="store_true")
    args = ap.parse_args()
    if args.selftest:
        _selftest()
    else:
        parts = [eval_section(args.runs)] if args.runs else []
        parts.append(live_section(args.events))
        print("\n\n".join(p for p in parts if p))
