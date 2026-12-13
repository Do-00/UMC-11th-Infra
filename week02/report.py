import base64, json, os, re, sys, urllib.parse, urllib.request

LAB = "http://localhost:9376"
PROM = os.environ["GC_PROM_QUERY_URL"].rstrip("/")
USER = os.environ["GC_PROM_USER"]
TOKEN = os.environ["GC_READ_TOKEN"]
AUTH = "Basic " + base64.b64encode(f"{USER}:{TOKEN}".encode()).decode()


def get(url, headers=None):
    req = urllib.request.Request(url, headers=headers or {})
    with urllib.request.urlopen(req, timeout=30) as res:
        return json.load(res)


def prom(expr, at):
    q = urllib.parse.urlencode({"query": expr, "time": at})
    data = get(f"{PROM}/api/v1/query?{q}", {"Authorization": AUTH})
    result = data["data"]["result"]
    if not result:
        return None
    return max(float(r["value"][1]) for r in result)


runs = {}
for r in get(f"{LAB}/api/runs"):
    m = re.match(r"한계 측정 (\d+)rps", r["name"])
    if not m or r["status"] != "finished":
        continue
    s = get(f"{LAB}/api/runs/{r['runId']}")
    rps = int(m.group(1))
    if rps not in runs or s["totals"]["success"] > runs[rps]["totals"]["success"]:
        runs[rps] = s

if not runs:
    sys.exit("랩에 끝난 측정이 없습니다. npm start 를 껐다 켰다면 기록이 사라졌을 수 있습니다.")

print("| 목표 RPS | 시간 | 처리량 | p95 랩 | p95 서버 | 실패(유형) | dropped | CPU 최고 | threads_connected | threads_running |")
print("| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |")
for rps in sorted(runs):
    s = runs[rps]
    t = s["totals"]
    start, end = s["startedAt"] / 1000, s["finishedAt"] / 1000
    win = int(end - start) + 30
    at = end + 30
    cpu = prom(f'max_over_time((1 - avg by (instance) (rate(node_cpu_seconds_total{{mode="idle"}}[30s])))[{win}s:15s])', at)
    p95 = prom(f'max_over_time(histogram_quantile(0.95, sum by (le) (rate(http_server_requests_seconds_bucket{{uri="/movie-records"}}[30s])))[{win}s:15s])', at)
    conn = prom(f"max_over_time(max(mysql_global_status_threads_connected)[{win}s:15s])", at)
    run = prom(f"max_over_time(max(mysql_global_status_threads_running)[{win}s:15s])", at)
    fails = {k: v for k, v in t["byType"].items() if v}
    hhmm = __import__("datetime").datetime.fromtimestamp(start).strftime("%H:%M:%S")
    fmt = lambda v, f: "-" if v is None else f(v)
    print(f"| {rps} | {hhmm} | {t['success'] / 40:.1f}/s | {s['percentiles']['p95']}ms | "
          f"{fmt(p95, lambda v: f'{v * 1000:.0f}ms')} | {t['failure']} {fails or ''} | {t.get('dropped')} | "
          f"{fmt(cpu, lambda v: f'{v * 100:.0f}%')} | {fmt(conn, lambda v: f'{v:.0f}')} | {fmt(run, lambda v: f'{v:.0f}')} |")
