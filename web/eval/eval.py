#!/usr/bin/env python3
"""meguri web の「文 → Plan」解釈の評価。標準ライブラリだけ。
  run   : python3 eval.py run --prompt prompt.txt --tag v1 --models a/b c/d
  score : python3 eval.py score --tag v1 [--detail MODEL]
鍵は環境変数 OPENROUTER_API_KEY から読むだけで、どこにも書かない。"""
import argparse, json, os, re, sys, time, unicodedata, urllib.request, urllib.error, statistics
from concurrent.futures import ThreadPoolExecutor
HERE = os.path.dirname(os.path.abspath(__file__))
URL = "https://openrouter.ai/api/v1/chat/completions"
TIMEOUT = 10.0

def norm(s):
    s = unicodedata.normalize("NFKC", s).lower()
    return re.sub(r"[\s\-‐−–—'’]", "", s)

# ---------- run ----------
def load_models():
    return {m["id"]: m for m in json.load(open(os.path.join(HERE, "models.json")))["data"]}

def call(model, meta, system, schema, q, reasoning):
    sp = meta.get("supported_parameters", [])
    body = {"model": model,
            "messages": [{"role": "system", "content": system}, {"role": "user", "content": q}],
            "max_tokens": 400,
            "response_format": {"type": "json_schema", "json_schema": {"name": "plan", "strict": True, "schema": schema}},
            "usage": {"include": True},
            "provider": {"require_parameters": True}}
    if "temperature" in sp: body["temperature"] = 0
    if reasoning is not None and "reasoning" in sp: body["reasoning"] = reasoning
    req = urllib.request.Request(URL, data=json.dumps(body).encode(), headers={
        "Authorization": "Bearer " + os.environ["OPENROUTER_API_KEY"], "Content-Type": "application/json"})
    t0 = time.time(); rec = {"q": q}
    try:
        with urllib.request.urlopen(req, timeout=TIMEOUT) as r:
            raw = r.read().decode()
        rec["sec"] = time.time() - t0
        d = json.loads(raw)
        if "error" in d: rec["error"] = json.dumps(d["error"], ensure_ascii=False)[:400]; return rec
        ch = d["choices"][0]; msg = ch["message"]
        rec["content"] = msg.get("content"); rec["finish"] = ch.get("finish_reason")
        rec["provider"] = d.get("provider"); u = d.get("usage") or {}
        rec["usage"] = {"prompt": u.get("prompt_tokens"), "completion": u.get("completion_tokens"),
                        "reasoning": (u.get("completion_tokens_details") or {}).get("reasoning_tokens"),
                        "cached": (u.get("prompt_tokens_details") or {}).get("cached_tokens"), "cost": u.get("cost")}
        if rec["sec"] > TIMEOUT: rec["error"] = "timeout(total>10s)"
    except urllib.error.HTTPError as e:
        rec["sec"] = time.time() - t0; rec["error"] = "HTTP %s %s" % (e.code, e.read().decode(errors="replace")[:400])
    except Exception as e:
        rec["sec"] = time.time() - t0; rec["error"] = "%s: %s" % (type(e).__name__, str(e)[:200])
    return rec

def cmd_run(a):
    models = load_models(); system = open(a.prompt).read().strip()
    schema = json.load(open(os.path.join(HERE, "schema.json"))); cases = json.load(open(os.path.join(HERE, "cases.json")))
    rcfg = json.load(open(os.path.join(HERE, "reasoning.json"))) if os.path.exists(os.path.join(HERE, "reasoning.json")) else {}
    os.makedirs(os.path.join(HERE, "results"), exist_ok=True)
    for model in a.models:
        meta = models[model]; reasoning = rcfg.get(model, {"enabled": False})
        with ThreadPoolExecutor(4) as ex:
            recs = list(ex.map(lambda c: dict(call(model, meta, system, schema, c["q"], reasoning), id=c["id"]), cases))
        out = os.path.join(HERE, "results", "%s__%s.jsonl" % (a.tag, model.replace("/", "_")))
        with open(out, "w") as f:
            for r in recs: f.write(json.dumps(r, ensure_ascii=False) + "\n")
        print(model, "done", sum(1 for r in recs if "error" in r), "errors", file=sys.stderr)

# ---------- score ----------
KEYS = {"terms", "market", "min_price", "max_price", "has", "lacks"}
COND = ["中古", "新品", "以下", "以内", "まで", "予算", "未使用", "円"]
LACKS_GLOBAL_FORBID = ["ケース", "箱", "付属", "付き", "本体", "中古", "新品", "カバー", "充電器", "バッテリー", "ケーブル"]
UNIT = re.compile(r"^\d+(gb|tb|mm|cm|l|w|kg|g|ml|v|hz|k)$")

def schema_ok(p):
    if not isinstance(p, dict) or set(p) != KEYS: return False
    if not (isinstance(p["terms"], list) and all(isinstance(x, str) for x in p["terms"])): return False
    if p["market"] not in ("any", "new", "used"): return False
    for k in ("min_price", "max_price"):
        if not (p[k] is None or (isinstance(p[k], int) and not isinstance(p[k], bool))): return False
    for k in ("has", "lacks"):
        if not (isinstance(p[k], list) and all(isinstance(x, str) for x in p[k])): return False
    return True

def modelish(tok):
    t = unicodedata.normalize("NFKC", tok).lower()
    if not re.fullmatch(r"[a-z0-9+\-]+", t): return None
    if not (re.search(r"[a-z]", t) and re.search(r"\d", t)): return None
    t2 = t.replace("-", "")
    if len(t2) < 3 or UNIT.match(t2): return None
    return t2

def grade(c, p):
    """項目 → True/False。採点しない項目は入れない。"""
    g = {}
    nt = [norm(t) for t in p["terms"]]
    g["terms"] = any(norm(w) in t for w in c["terms_any"] for t in nt)
    g["terms_clean"] = not any(w in t for w in COND for t in p["terms"])
    if "model_allow" in c:
        bad = []
        for t in p["terms"]:
            for tok in re.split(r"[\s　、,/]+", t):
                m = modelish(tok)
                if m and not any(re.fullmatch(a, m) for a in c["model_allow"]): bad.append(tok)
        g["no_wrong_model"] = not bad
    g["market"] = p["market"] == c["market"]
    g["max_price"] = p["max_price"] == c["max"]
    mn = c["min"]; v = p["min_price"]
    if "null" in mn: g["min_price"] = v is None
    elif "exact" in mn: g["min_price"] = v == mn["exact"]
    else: lo, hi = mn["range_or_null"]; g["min_price"] = v is None or lo <= v <= hi
    ok = [norm(x) for x in c["has_ok"]]
    g["has"] = all(norm(h) in ok or (len(norm(h)) >= 3 and any(norm(h) in o for o in ok)) for h in p["has"])
    forb = LACKS_GLOBAL_FORBID + c.get("lacks_forbid", [])
    g["lacks"] = not any(f in l for f in forb for l in p["lacks"]) and not any(norm(l) in t for l in p["lacks"] for t in nt if norm(l))
    g["counts"] = 1 <= len(p["terms"]) <= 2 and len(p["has"]) <= 2 and len(p["lacks"]) <= 3
    return g

def pct(xs): return "%3.0f" % (100 * sum(xs) / len(xs)) if xs else "  -"

def cmd_score(a):
    cases = {c["id"]: c for c in json.load(open(os.path.join(HERE, "cases.json")))}
    pricing = {k: v["pricing"] for k, v in load_models().items()}
    items = ["terms", "terms_clean", "no_wrong_model", "market", "max_price", "min_price", "has", "lacks", "counts"]
    rows = []
    for fn in sorted(os.listdir(os.path.join(HERE, "results"))):
        if not fn.startswith(a.tag + "__"): continue
        model = fn[len(a.tag) + 2:-6]
        recs = [json.loads(l) for l in open(os.path.join(HERE, "results", fn))]
        n = len(recs); err = 0; sch = 0; per = {k: [] for k in items}; allpass = 0; secs = []; costs = []; rtok = 0; fails = []; minfilled = 0
        mid = next((k for k in pricing if k.replace("/", "_") == model), None)
        for r in recs:
            secs.append(min(r.get("sec", TIMEOUT), 99))
            u = r.get("usage") or {}
            if u.get("cost"): costs.append(u["cost"])
            elif u.get("prompt") is not None and mid:
                costs.append(u["prompt"] * float(pricing[mid]["prompt"]) + (u["completion"] or 0) * float(pricing[mid]["completion"]))
            rtok += u.get("reasoning") or 0
            if "error" in r: err += 1; fails.append((r["id"], "ERROR " + r["error"][:150])); continue
            try: p = json.loads(r["content"]); assert schema_ok(p)
            except Exception: fails.append((r["id"], "SCHEMA " + str(r.get("content"))[:150])); continue
            sch += 1; g = grade(cases[r["id"]], p)
            for k, v in g.items(): per[k].append(v)
            if p["min_price"] is not None: minfilled += 1
            if all(g.values()): allpass += 1
            else: fails.append((r["id"], ",".join(k for k, v in g.items() if not v) + "  " + json.dumps(p, ensure_ascii=False)))
        checks = [v for k in items for v in per[k]]
        secs.sort(); p90 = secs[min(len(secs) - 1, int(0.9 * len(secs)))]
        rows.append((model, n, err, sch, allpass, checks, per, statistics.median(secs), p90, statistics.mean(costs) if costs else None, rtok / n, minfilled, fails))
    print("%-34s %3s %3s %4s %5s %5s | %s | %5s %5s %9s %5s %4s" % ("model", "n", "err", "sch%", "case%", "item%", " ".join(k[:6].rjust(6) for k in items), "med", "p90", "$/1k req", "rtok", "minN"))
    for (model, n, err, sch, allpass, checks, per, med, p90, cost, rt, mf, fails) in sorted(rows, key=lambda r: -r[4]):
        print("%-34s %3d %3d %4.0f %5.0f %5s | %s | %5.2f %5.2f %9s %5.0f %4d" % (model, n, err, 100 * sch / n, 100 * allpass / n, pct(checks).strip(),
              " ".join(pct(per[k]).rjust(6) for k in items), med, p90, ("%.3f" % (cost * 1000)) if cost is not None else "?", rt, mf))
    if a.detail:
        for row in rows:
            if a.detail in row[0] or a.detail == "all":
                print("\n== " + row[0])
                for i, f in row[-1]: print("  %-28s %s" % (i, f))

if __name__ == "__main__":
    ap = argparse.ArgumentParser(); sub = ap.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("run"); r.add_argument("--prompt", required=True); r.add_argument("--tag", required=True); r.add_argument("--models", nargs="+", required=True)
    s = sub.add_parser("score"); s.add_argument("--tag", required=True); s.add_argument("--detail")
    a = ap.parse_args(); {"run": cmd_run, "score": cmd_score}[a.cmd](a)
