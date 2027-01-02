#!/usr/bin/env python3
"""Fetch Amazon.com page-1 search results for a keyword via SerpApi.

Keeps only ORGANIC results (sponsored removed), downloads each main image,
and writes a results.json the agent uses to judge which listings show the
exact product (= competitors).

Usage (run from your research folder):
    python3 <skill>/scripts/fetch_page1.py "bamboo bath mat"
    python3 <skill>/scripts/fetch_page1.py --left     # searches left this month (free)
    (Windows: use "python" instead of "python3")

Needs SERPAPI_KEY in a .env file in your research folder (or in the
environment). Results go to ./runs/<keyword>/ in that folder.
Standard library only; Pillow (optional) builds the image sheet.
"""
import json
import os
import re
import sys
import urllib.parse
import urllib.request
from pathlib import Path

WORK = Path.cwd()
OUT_DIR = WORK / "runs"
DEFAULT_ZIP = "10001"  # New York; override with AMAZON_ZIP


def load_key():
    key = os.environ.get("SERPAPI_KEY")
    # Windows Notepad often saves ".env" as ".env.txt" and adds a BOM: accept both.
    env = next((f for f in (WORK / ".env", WORK / ".env.txt") if f.exists()), None)
    if not key and env:
        for line in env.read_text(encoding="utf-8-sig").splitlines():
            if line.strip().startswith("SERPAPI_KEY="):
                key = line.split("=", 1)[1].strip().strip('"').strip("'")
    if not key:
        sys.exit("Missing SERPAPI_KEY. Create a file named .env in " + str(WORK) + " with one line: SERPAPI_KEY=your_key")
    return key


def is_sponsored(item):
    if item.get("sponsored") is True:
        return True
    text = json.dumps(item.get("badges", [])) + str(item.get("tag", ""))
    return "sponsored" in text.lower()


def slug(s):
    return re.sub(r"[^a-z0-9]+", "-", s.lower()).strip("-")


def make_sheet(organic, out, tile=220, cols=8, label=26):
    """One labeled grid of all organic main images, for judging in one look."""
    try:
        from PIL import Image, ImageDraw
    except ImportError:
        print("Pillow not installed: skipping sheet.jpg", file=sys.stderr)
        return
    rows = (len(organic) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * tile, max(rows, 1) * (tile + label)), "white")
    draw = ImageDraw.Draw(sheet)
    for i, p in enumerate(organic):
        x, y = (i % cols) * tile, (i // cols) * (tile + label)
        if p["image"]:
            try:
                img = Image.open(p["image"]).convert("RGB")
                img.thumbnail((tile - 10, tile - 10))
                sheet.paste(img, (x + (tile - img.width) // 2, y + label + (tile - img.height) // 2))
            except Exception:
                pass
        draw.rectangle([x, y, x + tile - 1, y + label - 2], fill="black")
        draw.text((x + 6, y + 6), f"#{p['n']}  {p['asin']}", fill="white")
    sheet.save(out, quality=85)


def main():
    if len(sys.argv) < 2:
        sys.exit('Usage: fetch_page1.py "keyword"   or   fetch_page1.py --left')
    if sys.argv[1] == "--left":
        url = "https://serpapi.com/account.json?" + urllib.parse.urlencode({"api_key": load_key()})
        with urllib.request.urlopen(url, timeout=30) as r:
            acc = json.load(r)
        print(json.dumps({k: acc.get(k) for k in ("plan_name", "searches_per_month", "this_month_usage", "total_searches_left")}, indent=2))
        return
    keyword = sys.argv[1]
    params = {
        "engine": "amazon",
        "amazon_domain": "amazon.com",
        "k": keyword,
        # Fixed US delivery location so results are consistent (always 10001).
        "delivery_zip": os.environ.get("AMAZON_ZIP", DEFAULT_ZIP),
        "api_key": load_key(),
    }
    url = "https://serpapi.com/search.json?" + urllib.parse.urlencode(params)
    with urllib.request.urlopen(url, timeout=60) as r:
        data = json.load(r)
    if "error" in data:
        sys.exit("SerpApi error: " + data["error"])

    run = OUT_DIR / slug(keyword)
    (run / "images").mkdir(parents=True, exist_ok=True)
    (run / "raw.json").write_text(json.dumps(data, indent=2), encoding="utf-8")

    raw = data.get("organic_results", [])
    organic, sponsored = [], 0
    for item in raw:
        if is_sponsored(item):
            sponsored += 1
            continue
        n = len(organic) + 1
        img_path = None
        thumb = item.get("thumbnail")
        if thumb:
            img_path = run / "images" / f"{n:02d}.jpg"
            for attempt in range(3):
                try:
                    with urllib.request.urlopen(thumb, timeout=20) as r:
                        img_path.write_bytes(r.read())
                    break
                except Exception as e:  # retry, then judge by title
                    if attempt == 2:
                        print(f"image {n} failed: {e}", file=sys.stderr)
                        img_path = None
        organic.append({
            "n": n,
            "position": item.get("position"),
            "asin": item.get("asin"),
            "title": item.get("title"),
            "price": item.get("extracted_price"),
            "rating": item.get("rating"),
            "reviews": item.get("reviews"),
            "image": str(img_path) if img_path else None,
            "link": item.get("link"),
        })

    result = {
        "keyword": keyword,
        "sponsored_removed": sponsored,
        "organic_count": len(organic),
        "organic": organic,
    }
    (run / "results.json").write_text(json.dumps(result, indent=2), encoding="utf-8")
    make_sheet(organic, run / "sheet.jpg")
    print(json.dumps({k: v for k, v in result.items() if k != "organic"}, indent=2))
    print(f"Saved to {run / 'results.json'}")


if __name__ == "__main__":
    main()
