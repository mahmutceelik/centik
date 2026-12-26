"""Bütün kontrolleri geçen PR'ları birleştirir, sonra deploy'u başlatır.

Bir PR ancak şunların HEPSİ doğruysa birleşir:
  - depo sahibinin kendi dalından, taslak değil, "bekle" etiketi yok, çakışma yok
  - .github/ ya da .coderabbit.yaml'a dokunmuyor (denetim kurallarını değiştiren PR elle birleşir)
  - GEREKLI listesindeki kontroller son commit'te başarıyla bitti, başka kırmızı kontrol yok
  - CodeRabbit gerçekten inceledi (atlanan inceleme sayılmaz), "değişiklik iste" yok
  - çözülmemiş yorum yok
"""
import json
import os
import subprocess

REPO = os.environ["GITHUB_REPOSITORY"]
OWNER, NAME = REPO.split("/")
GEREKLI = {
    ("github-actions", "Mac uygulaması"),
    ("github-actions", "Site"),
    ("github-actions", "IronBee QA"),
    ("coderabbitai", "CodeRabbit"),
}
IYI = {"success", "neutral", "skipped"}

SORGU = """query($o:String!,$n:String!){repository(owner:$o,name:$n){pullRequests(states:OPEN,baseRefName:"main",first:50){nodes{
number isDraft isCrossRepository mergeable reviewDecision headRefOid author{login}
labels(first:50){nodes{name}} files(first:100){totalCount nodes{path}}
reviewThreads(first:100){totalCount nodes{isResolved}}}}}}"""


def gh(*a):
    return subprocess.run(["gh", *a], check=True, capture_output=True, text=True).stdout


def kontroller(sha):
    out = gh("api", "--paginate", f"repos/{REPO}/commits/{sha}/check-runs?filter=latest&per_page=100",
             "--jq", ".check_runs[] | {app: .app.slug, name, status, conclusion, title: .output.title}")
    return [json.loads(x) for x in out.splitlines()]


def engel(pr, runs):
    """Birleşmeyi engelleyen ilk nedeni, yoksa None döndürür."""
    if pr["isCrossRepository"] or (pr["author"] or {}).get("login") != OWNER:
        return "depo sahibinin dalı değil; elle incelenmeli"
    if pr["isDraft"]:
        return "taslak"
    if any(x["name"] == "bekle" for x in pr["labels"]["nodes"]):
        return "'bekle' etiketi var"
    files = [f["path"] for f in pr["files"]["nodes"]]
    if pr["files"]["totalCount"] > len(files):
        return "100'den fazla dosya; elle birleştirilmeli"
    if any(f.startswith(".github/") or f == ".coderabbit.yaml" for f in files):
        return "denetim kurallarını değiştiriyor; elle birleştirilmeli"
    if pr["mergeable"] != "MERGEABLE":
        return f"birleştirilebilir değil ({pr['mergeable']})"
    # Aynı adla birden çok koşu varsa hepsi başarılı olmalı
    for app, name in sorted(GEREKLI):
        mine = [r for r in runs if (r["app"], r["name"]) == (app, name)]
        if not mine:
            return f"{name}: henüz çalışmadı"
        for r in mine:
            if r["status"] != "completed":
                return f"{name}: sürüyor"
            if r["conclusion"] != "success":
                return f"{name}: {r['conclusion']} ({r['title']})"
    for r in runs:
        if r["app"] == "github-actions" and r["name"] == "Hazır PR'ları birleştir":
            continue
        if r["status"] != "completed":
            return f"{r['name']}: sürüyor"
        if r["conclusion"] not in IYI:
            return f"{r['name']}: {r['conclusion']}"
    if pr["reviewDecision"] == "CHANGES_REQUESTED":
        return "incelemede değişiklik istendi"
    t = pr["reviewThreads"]
    if t["totalCount"] > len(t["nodes"]) or not all(x["isResolved"] for x in t["nodes"]):
        return "çözülmemiş yorum var"
    return None


def main():
    d = json.loads(gh("api", "graphql", "-f", f"query={SORGU}", "-f", f"o={OWNER}", "-f", f"n={NAME}"))
    birlesti = False
    for pr in d["data"]["repository"]["pullRequests"]["nodes"]:
        n, sha = str(pr["number"]), pr["headRefOid"]
        neden = engel(pr, kontroller(sha))
        if neden:
            print(f"PR {n}: bekliyor — {neden}")
            continue
        # Kontrol edilen commit'ten sonra yeni bir push geldiyse GitHub reddeder
        gh("pr", "merge", n, "-R", REPO, "--squash", "--delete-branch", "--match-head-commit", sha)
        print(f"PR {n}: birleştirildi")
        birlesti = True
        break  # diğerleri yeni main'e göre yeniden değerlendirilsin
    if birlesti:
        # GITHUB_TOKEN ile yapılan birleştirme "push" olayını tetiklemez; deploy'u açıkça başlat
        gh("workflow", "run", "deploy.yml", "-R", REPO, "--ref", "main")


if __name__ == "__main__":
    main()
