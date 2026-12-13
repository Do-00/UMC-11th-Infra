import json, glob, os
print(f"{'설정':<8} {'보낸 양':>9} {'성공률':>8} {'실패':>7} {'p95':>8} {'p99':>8} {'dropped':>8}")
for name in ["before", "pool20", "query", "asg"]:
    path = f"results/{name}.json"
    if not os.path.exists(path):
        continue
    s = json.load(open(path))["summary"]
    t, p = s["totals"], s["percentiles"]
    dur = (s["finishedAt"] - s["startedAt"]) / 1000
    rate = t["success"] / t["sent"] * 100
    print(f"{name:<8} {t['sent']/dur:>7.1f}/s {rate:>7.2f}% {t['failure']:>7,} {p['p95']:>6,}ms {p['p99']:>6,}ms {t['dropped']:>8,}")
