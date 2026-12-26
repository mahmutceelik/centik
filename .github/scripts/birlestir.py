"""Bütün kontrolleri geçen PR'ları birleştirir, sonra deploy'u başlatır.

Bir PR ancak şunların HEPSİ doğruysa birleşir:
  - depo sahibinin kendi dalından, taslak değil, "bekle" etiketi yok, çakışma yok,
    main'in gerisinde değil (kontroller güncel main ile çalışmış olmalı)
  - .github/ ya da .coderabbit.yaml'a dokunmuyor (denetim kurallarını değiştiren PR elle birleşir)
  - GEREKLI listesindeki kontroller son commit'te başarıyla bitti, başka kırmızı kontrol yok
  - CodeRabbit gerçekten inceledi (atlanan inceleme sayılmaz), "değişiklik iste" yok
  - çözülmemiş yorum yok
"""
import json
import os
import subprocess
import sys

REPO = os.environ["GITHUB_REPOSITORY"]
OWNER, NAME = REPO.split("/")
GEREKLI = {
    ("github-actions", "Mac uygulaması"),
    ("github-actions", "Site"),
    ("github-actions", "IronBee QA"),
    ("coderabbitai", "CodeRabbit"),
}
IYI = {"success", "neutral", "skipped"}
# CodeRabbit atladığı ya da sınıra takıldığı incelemeyi de "başarılı" bildirebilir; yalnızca
# gerçekten bitmiş incelemenin başlıkları kabul edilir, tanınmayan başlık birleşmeyi durdurur
INCELENDI = {"Finished", "Review completed", "Review approved"}

SORGU = """query($o:String!,$n:String!){repository(owner:$o,name:$n){pullRequests(states:OPEN,baseRefName:"main",first:50){nodes{
number isDraft isCrossRepository mergeable reviewDecision headRefOid author{login}
labels(first:100){totalCount nodes{name}} latestOpinionatedReviews(first:100){totalCount nodes{state}}
reviewThreads(first:100){totalCount nodes{isResolved}}}}}}"""


def gh(*a):
    return subprocess.run(["gh", *a], check=True, capture_output=True, text=True).stdout


def kontroller(sha):
    out = gh("api", "--paginate", f"repos/{REPO}/commits/{sha}/check-runs?filter=latest&per_page=100",
             "--jq", ".check_runs[] | {app: .app.slug, name, status, conclusion, title: .output.title}")
    return [json.loads(x) for x in out.splitlines()]


def dosyalar(n):
    """Değişen dosyalar; yeniden adlandırılanların eski yolu da dahil."""
    out = gh("api", "--paginate", f"repos/{REPO}/pulls/{n}/files?per_page=100",
             "--jq", ".[] | .filename, (.previous_filename // empty)")
    return out.splitlines()


def geride(sha):
    return int(gh("api", f"repos/{REPO}/compare/main...{sha}", "--jq", ".behind_by"))


def engel(pr, runs, files, behind):
    """Birleşmeyi engelleyen ilk nedeni, yoksa None döndürür."""
    if pr["isCrossRepository"] or (pr["author"] or {}).get("login") != OWNER:
        return "depo sahibinin dalı değil; elle incelenmeli"
    if pr["isDraft"]:
        return "taslak"
    if pr["labels"]["totalCount"] > len(pr["labels"]["nodes"]):
        return "etiket listesi eksik; elle birleştirilmeli"
    if any(x["name"] == "bekle" for x in pr["labels"]["nodes"]):
        return "'bekle' etiketi var"
    if not files or len(files) >= 3000:  # GitHub en fazla 3000 dosya listeler
        return "dosya listesi eksik; elle birleştirilmeli"
    if any(f.startswith(".github/") or f == ".coderabbit.yaml" for f in files):
        return "denetim kurallarını değiştiriyor; elle birleştirilmeli"
    if pr["mergeable"] != "MERGEABLE":
        return f"birleştirilebilir değil ({pr['mergeable']})"
    if behind:
        return f"main'in {behind} commit gerisinde; dalı güncelle"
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
            if app == "coderabbitai" and r["title"] not in INCELENDI:
                return f"CodeRabbit incelemedi ({r['title']})"
    for r in runs:
        if r["app"] == "github-actions" and r["name"] == "Hazır PR'ları birleştir":
            continue
        if r["status"] != "completed":
            return f"{r['name']}: sürüyor"
        if r["conclusion"] not in IYI:
            return f"{r['name']}: {r['conclusion']}"
    # reviewDecision, dal koruması yoksa boş kalır; incelemelere doğrudan da bak
    rev = pr["latestOpinionatedReviews"]
    if (pr["reviewDecision"] == "CHANGES_REQUESTED" or rev["totalCount"] > len(rev["nodes"])
            or any(x["state"] == "CHANGES_REQUESTED" for x in rev["nodes"])):
        return "incelemede değişiklik istendi"
    t = pr["reviewThreads"]
    if t["totalCount"] > len(t["nodes"]) or not all(x["isResolved"] for x in t["nodes"]):
        return "çözülmemiş yorum var"
    return None


def deploy_var():
    """main'in son commit'i için deploy.yml hiç çalıştı mı?"""
    sha = gh("api", f"repos/{REPO}/commits/main", "--jq", ".sha").strip()
    return int(gh("api", f"repos/{REPO}/actions/workflows/deploy.yml/runs?head_sha={sha}", "--jq", ".total_count")) > 0


def main():
    d = json.loads(gh("api", "graphql", "-f", f"query={SORGU}", "-f", f"o={OWNER}", "-f", f"n={NAME}"))
    birlesti = hata = False
    for pr in d["data"]["repository"]["pullRequests"]["nodes"]:
        n, sha = str(pr["number"]), pr["headRefOid"]
        try:
            neden = engel(pr, kontroller(sha), dosyalar(n), geride(sha))
            if neden:
                print(f"PR {n}: bekliyor — {neden}")
                continue
            # Kontrol edilen commit'ten sonra yeni bir push geldiyse GitHub reddeder
            gh("pr", "merge", n, "-R", REPO, "--squash", "--delete-branch", "--match-head-commit", sha)
        except subprocess.CalledProcessError as e:
            # Bir PR'daki hata diğerlerini bekletmesin; iş yine de sonunda kırmızı biter
            print(f"::error::PR {n}: {e.stderr.strip()}")
            hata = True
            continue
        print(f"PR {n}: birleştirildi")
        birlesti = True
        break  # diğerleri artık main'in gerisinde; güncellenip yeniden denetlenmeli
    # GITHUB_TOKEN ile yapılan birleştirme "push" olayını tetiklemez; deploy'u açıkça başlat.
    # Önceki çalışmada başlatılamadıysa bir sonraki çalışma bunu fark edip yeniden dener.
    if birlesti or not deploy_var():
        gh("workflow", "run", "deploy.yml", "-R", REPO, "--ref", "main")
    sys.exit(hata)


if __name__ == "__main__":
    main()
