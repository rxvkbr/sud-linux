#!/usr/bin/env python3
"""Верховний суд Мінвайбвету: база постанов.

Постанови живуть як markdown-файли в ~/sud-minvaibvet/postanovy (git).
Пошук іде через SQLite FTS5 у ~/sud-minvaibvet/indeks.db.
Лише стандартна бібліотека Python, без інтернету (крім імпорту з Новинарні).
"""
import argparse, datetime, os, re, shutil, signal, sqlite3, subprocess, sys
from pathlib import Path

signal.signal(signal.SIGPIPE, signal.SIG_DFL)  # тихо працювати з | head

DIM = Path(os.environ.get("SUD_DIM", Path.home() / "sud-minvaibvet"))
POSTANOVY = DIM / "postanovy"
NOVYNARNIA = DIM / "dzherela" / "novynarnia"
DB = DIM / "indeks.db"
SHABLON = DIM / "shablon" / "postanova.md"
NOVYNARNIA_URL = "https://github.com/rxvkbr/novynarnia.git"

APOSTROFY = str.maketrans({"’": "'", "ʼ": "'", "`": "'", "‘": "'"})


def norm(t):
    return t.translate(APOSTROFY)


def rozibraty(tekst):
    """Повертає (поля frontmatter, заголовок, тіло)."""
    polia, tilo = {}, tekst
    m = re.match(r"^---\n(.*?)\n---\n", tekst, re.S)
    if m:
        for riadok in m.group(1).splitlines():
            if ":" in riadok:
                k, v = riadok.split(":", 1)
                polia[k.strip()] = v.strip()
        tilo = tekst[m.end():]
    h = re.search(r"^#\s+(.+)$", tilo, re.M)
    zaholovok = h.group(1).strip() if h else polia.get("назва", "")
    return polia, zaholovok, tilo


def baza():
    DIM.mkdir(parents=True, exist_ok=True)
    c = sqlite3.connect(DB)
    c.execute("""CREATE VIRTUAL TABLE IF NOT EXISTS akty USING fts5(
        shliakh UNINDEXED, dzherelo UNINDEXED, nomer UNINDEXED, data UNINDEXED,
        status UNINDEXED, mova UNINDEXED, zaholovok, tekst,
        tokenize='unicode61 remove_diacritics 2')""")
    return c


def zibraty_faily(vsi_movy=False):
    """(шлях, джерело, мова) для всіх файлів, які треба проіндексувати."""
    for f in sorted(POSTANOVY.rglob("*.md")):
        if f.name.lower() != "readme.md":
            yield f, "sud", "uk"
    for teka, dzh in (("visnyk", "nakaz"), ("publikatsii", "publikatsiia")):
        for f in sorted((NOVYNARNIA / teka).glob("*/*.md")):
            mova = f.stem
            if mova == "uk" or (vsi_movy and mova != "ru"):
                yield f, dzh, mova


def indeksuvaty(vsi_movy=False, tyho=False):
    c = baza()
    c.execute("DELETE FROM akty")
    n = 0
    for f, dzh, mova in zibraty_faily(vsi_movy):
        polia, zah, tilo = rozibraty(f.read_text(encoding="utf-8"))
        c.execute("INSERT INTO akty VALUES (?,?,?,?,?,?,?,?)", (
            str(f.relative_to(DIM)), dzh, polia.get("номер", ""),
            polia.get("дата") or polia.get("дата_показу", ""),
            polia.get("статус", "чинний" if dzh != "sud" else "чернетка"),
            mova, norm(zah), norm(tilo)))
        n += 1
    c.commit()
    if not tyho:
        print(f"Проіндексовано актів: {n}")


def git(*args, check=True):
    """git у реєстрі постанов; підпис діє лише тут і не чіпає твій git."""
    pidpys = ["-c", "user.name=Суддя Мінвайбвету", "-c", "user.email=sud@localhost"]
    return subprocess.run(["git", *pidpys, *args], cwd=POSTANOVY, check=check)


def kom_init(a):
    POSTANOVY.mkdir(parents=True, exist_ok=True)
    if not (POSTANOVY / ".git").exists():
        git("init", "-q", "-b", "main")
        chytaty = POSTANOVY / "README.md"
        if not chytaty.exists():
            chytaty.write_text(
                "# Постанови Верховного суду Мінвайбвету\n\n"
                "Кожна постанова має окремий файл `НННН-коротка-назва.md`.\n"
                "Рукописні нотатки судді мають силу над будь-якою ШІ-розшифровкою.\n",
                encoding="utf-8")
        git("add", ".")
        git("commit", "-q", "-m", "Відкриття реєстру постанов")
    indeksuvaty()
    print(f"Реєстр готовий: {POSTANOVY}")


def kom_import(a):
    NOVYNARNIA.parent.mkdir(parents=True, exist_ok=True)
    if (NOVYNARNIA / ".git").exists():
        subprocess.run(["git", "pull", "-q", "--ff-only"], cwd=NOVYNARNIA, check=True)
    else:
        subprocess.run(["git", "clone", "-q", "--depth", "1", NOVYNARNIA_URL,
                        str(NOVYNARNIA)], check=True)
    indeksuvaty(vsi_movy=a.vsi_movy)
    print("Новинарня підтягнута: накази (visnyk) і публікації.")


def nastupnyi_nomer():
    nomery = [int(m.group(1)) for f in POSTANOVY.glob("*.md")
              if (m := re.match(r"(\d{4})-", f.name))]
    return max(nomery, default=0) + 1


def transliteraciia(t):
    tabl = dict(zip("абвгґдеєжзиіїйклмнопрстуфхцчшщьюя",
                    ["a", "b", "v", "h", "g", "d", "e", "ie", "zh", "z", "y", "i", "i", "i",
                     "k", "l", "m", "n", "o", "p", "r", "s", "t", "u", "f", "kh", "ts", "ch",
                     "sh", "shch", "", "iu", "ia"]))
    s = "".join(tabl.get(ch, ch) for ch in t.lower())
    return re.sub(r"[^a-z0-9]+", "-", s).strip("-")[:40] or "postanova"


def kom_nova(a):
    POSTANOVY.mkdir(parents=True, exist_ok=True)
    nomer = nastupnyi_nomer()
    f = POSTANOVY / f"{nomer:04d}-{transliteraciia(a.nazva)}.md"
    shablon = (SHABLON.read_text(encoding="utf-8") if SHABLON.exists()
               else "---\nномер: {nomer}\n---\n\n# {nazva}\n")
    for kliuch, znachennia in (("{nomer}", f"{nomer:04d}"), ("{nazva}", a.nazva),
                               ("{data}", datetime.date.today().isoformat())):
        shablon = shablon.replace(kliuch, znachennia)
    f.write_text(shablon, encoding="utf-8")
    print(f"Створено: {f}")
    if not a.bez_redaktora:
        redaktor = os.environ.get("EDITOR") or next(
            (r for r in ("xed", "gnome-text-editor", "nano") if shutil.which(r)), None)
        if redaktor:
            subprocess.run([*redaktor.split(), str(f)])


def kom_zberehty(a):
    git("add", "-A")
    zminy = git("diff", "--cached", "--quiet", check=False).returncode != 0
    if zminy:
        git("commit", "-q", "-m", a.povidomlennia)
    indeksuvaty(tyho=True)
    print("Збережено в історії реєстру." if zminy else "Змін немає.")


def kom_shukaty(a):
    indeksuvaty(vsi_movy=a.vsi_movy, tyho=True)
    zapyt = norm(" ".join(a.slova))
    # кожне слово шукаємо з усіма закінченнями: «суд» знайде «суду», «судді»
    fts = " ".join('"' + w.replace('"', '') + '"*' for w in zapyt.split())
    c = baza()
    riadky = c.execute("""SELECT dzherelo, nomer, data, status, mova, zaholovok, shliakh,
        snippet(akty, 7, '[', ']', ' … ', 12) FROM akty WHERE akty MATCH ?
        ORDER BY rank LIMIT ?""", (fts, a.limit)).fetchall()
    if not riadky:
        print("Нічого не знайдено.")
    nazvy = {"sud": "Постанова суду", "nakaz": "Наказ", "publikatsiia": "Публікація"}
    for dzh, nom, data, st, mova, zah, sh, fr in riadky:
        print(f"\n{nazvy.get(dzh, dzh)} № {nom or '—'} · {data or '—'} · {st} · {mova}")
        print(f"  {zah}")
        print("  " + " ".join(fr.replace("#", "").split()))
        print(f"  {DIM / sh}")


def kom_spysok(a):
    indeksuvaty(tyho=True)
    for dzh, nom, data, st, zah in baza().execute(
            "SELECT dzherelo, nomer, data, status, zaholovok FROM akty WHERE mova='uk' "
            "ORDER BY dzherelo, nomer DESC"):
        print(f"{dzh:13} {nom or '—':>5}  {data or '—':10}  {st:9}  {zah}")


def main():
    p = argparse.ArgumentParser(prog="sud", description="База постанов Верховного суду Мінвайбвету")
    s = p.add_subparsers(dest="kom", required=True)
    s.add_parser("init", help="створити реєстр постанов").set_defaults(f=kom_init)
    i = s.add_parser("import", help="підтягнути накази й публікації Новинарні")
    i.add_argument("--vsi-movy", action="store_true", help="індексувати й переклади (крім ru)")
    i.set_defaults(f=kom_import)
    n = s.add_parser("nova", help="нова постанова з шаблону")
    n.add_argument("nazva")
    n.add_argument("--bez-redaktora", action="store_true")
    n.set_defaults(f=kom_nova)
    z = s.add_parser("zberehty", help="зберегти зміни в історії (git)")
    z.add_argument("povidomlennia", nargs="?", default="Оновлення реєстру")
    z.set_defaults(f=kom_zberehty)
    q = s.add_parser("shukaty", help="повнотекстовий пошук")
    q.add_argument("slova", nargs="+")
    q.add_argument("--limit", type=int, default=10)
    q.add_argument("--vsi-movy", action="store_true")
    q.set_defaults(f=kom_shukaty)
    s.add_parser("spysok", help="усі акти українською").set_defaults(f=kom_spysok)
    a = p.parse_args()
    try:
        a.f(a)
    except subprocess.CalledProcessError as e:
        sys.exit(f"Не вийшло виконати «{' '.join(map(str, e.cmd[:2]))}» (код {e.returncode}).")


if __name__ == "__main__":
    main()
