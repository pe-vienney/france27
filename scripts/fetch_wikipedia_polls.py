#!/usr/bin/env python3
"""Build Shared/polls.json from the French Wikipedia list of 2027 polls.

Source: https://fr.wikipedia.org/wiki/Liste_de_sondages_sur_l%27%C3%A9lection_pr%C3%A9sidentielle_fran%C3%A7aise_de_2027
(text under CC BY-SA 4.0 — the app shows attribution).

Only the first-round tables are parsed for now. Each table row is one *scenario* (candidate
line-up) of a survey; the pollster/date/sample cells span every scenario of the same survey.
For each survey, the scenario that tests the most candidates is flagged `isPrimaryScenario` and
is the only one used in the polling average.

Usage:
    python3 scripts/fetch_wikipedia_polls.py                      # fetch + write Shared/polls.json
    python3 scripts/fetch_wikipedia_polls.py --input page.html    # parse a saved copy of the page HTML
    python3 scripts/fetch_wikipedia_polls.py --output -           # print to stdout

Standard library only.
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import re
import ssl
import subprocess
import sys
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from html.parser import HTMLParser
from pathlib import Path

PAGE_TITLE = "Liste de sondages sur l'élection présidentielle française de 2027"
API_URL = "https://fr.wikipedia.org/w/api.php"
PAGE_URL = "https://fr.wikipedia.org/wiki/" + urllib.parse.quote(PAGE_TITLE.replace(" ", "_"))
USER_AGENT = "Sondages2027/0.1 (iOS poll tracker prototype; python-urllib)"
DEFAULT_OUTPUT = Path(__file__).resolve().parent.parent / "Shared" / "polls.json"

FIRST_ROUND_HEADING = "sondages concernant le premier tour"
SECOND_ROUND_HEADING = "sondages concernant le second tour"

MONTHS = {
    "janvier": 1, "février": 2, "fevrier": 2, "mars": 3, "avril": 4, "mai": 5, "juin": 6,
    "juillet": 7, "août": 8, "aout": 8, "septembre": 9, "octobre": 10, "novembre": 11,
    "décembre": 12, "decembre": 12,
}

# Distinct, readable colors for the main candidates (party colors on Wikipedia often clash
# or are too pale for chart lines). Anyone else gets their party color or a fallback.
CANDIDATE_COLORS = {
    "marine-le-pen": "#2C3E9E",
    "jordan-bardella": "#4A5FC1",
    "jean-luc-melenchon": "#C62828",
    "edouard-philippe": "#2FA4E7",
    "raphael-glucksmann": "#E91E8C",
    "gabriel-attal": "#F2A900",
    "bruno-retailleau": "#7E57C2",
    "david-lisnard": "#00897B",
    "eric-zemmour": "#6D4C41",
    "marine-tondelier": "#2E7D32",
    "fabien-roussel": "#8E0000",
    "nicolas-dupont-aignan": "#546E7A",
    "nathalie-arthaud": "#F4511E",
    "philippe-poutou": "#FFB300",
    "dominique-de-villepin": "#78909C",
    "francois-ruffin": "#D84315",
    "francois-hollande": "#F06292",
    "teddy-riner": "#26A69A",
}
# Party labels for people who only appear inside other columns or under "Autres".
KNOWN_PARTIES = {
    "jordan-bardella": "RN",
    "francois-hollande": "PS",
    "olivier-faure": "PS",
    "segolene-royal": "PS",
    "carole-delga": "PS",
    "karim-bouamrane": "PS",
    "bruno-le-maire": "RE",
    "gerald-darmanin": "RE",
    "sebastien-lecornu": "RE",
    "elisabeth-borne": "RE",
    "yael-braun-pivet": "RE",
    "michel-barnier": "LR",
    "laurent-wauquiez": "LR",
    "sarah-knafo": "REC",
    "francois-bayrou": "MoDem",
    "yannick-jadot": "LE",
    "sandrine-rousseau": "LE",
    "francois-ruffin": "Debout !",
    "francois-asselineau": "UPR",
}
# People who have dropped out of the race. The app keeps their past polls and chart line but no
# longer ranks them, even when pollsters still test them.
WITHDRAWN = {
    "karim-bouamrane",
}
FALLBACK_COLORS = ["#8D6E63", "#5C6BC0", "#AB47BC", "#29B6F6", "#9CCC65", "#FF7043", "#BDBDBD"]


# --------------------------------------------------------------------------------------
# HTML → headings + tables
# --------------------------------------------------------------------------------------

class PageParser(HTMLParser):
    """Collects top-level headings and wikitables in document order."""

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.events: list[tuple[str, object]] = []
        self.heading: dict | None = None
        self.table_depth = 0
        self.table: dict | None = None
        self.row: list | None = None
        self.cell: dict | None = None
        self.link: dict | None = None
        self.skip_depth = 0  # inside <sup>, <style>, <script>

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag in ("sup", "style", "script"):
            self.skip_depth += 1
            return
        if tag in ("h2", "h3", "h4", "h5") and self.table_depth == 0:
            self.heading = {"level": int(tag[1]), "text": ""}
        elif tag == "table":
            self.table_depth += 1
            if self.table_depth == 1:
                self.table = {"class": a.get("class") or "", "rows": []}
        elif self.table_depth != 1 or self.table is None:
            return
        elif tag == "tr":
            self.row = []
            self.table["rows"].append(self.row)
        elif tag in ("td", "th") and self.row is not None:
            self.cell = {
                "tag": tag,
                "rowspan": _int(a.get("rowspan")),
                "colspan": _int(a.get("colspan")),
                "bgcolor": a.get("bgcolor"),
                "segments": [_segment()],
                "external": [],
            }
            self.row.append(self.cell)
        elif self.cell is not None and self.skip_depth == 0:
            segment = self.cell["segments"][-1]
            if tag == "br":
                segment["text"] += "\n"
            elif tag == "hr":
                self.cell["segments"].append(_segment())
            elif tag == "a":
                href = a.get("href") or ""
                if href.startswith("/wiki/") and not href.startswith("/wiki/Fichier:"):
                    self.link = {"title": a.get("title") or "", "text": ""}
                    segment["links"].append(self.link)
                elif href.startswith("http"):
                    self.cell["external"].append(href)

    def handle_endtag(self, tag):
        if tag in ("sup", "style", "script"):
            self.skip_depth = max(0, self.skip_depth - 1)
        elif tag in ("h2", "h3", "h4", "h5") and self.heading is not None:
            self.events.append(("heading", {**self.heading, "text": " ".join(self.heading["text"].split())}))
            self.heading = None
        elif tag == "table":
            if self.table_depth == 1 and self.table is not None:
                self.events.append(("table", self.table))
                self.table = None
            self.table_depth = max(0, self.table_depth - 1)
        elif tag in ("td", "th"):
            self.cell = None
            self.link = None
        elif tag == "a":
            self.link = None

    def handle_data(self, data):
        if self.skip_depth:
            return
        if self.heading is not None:
            self.heading["text"] += data
        elif self.cell is not None:
            self.cell["segments"][-1]["text"] += data
            if self.link is not None:
                self.link["text"] += data


def _segment() -> dict:
    return {"text": "", "links": []}


def _int(value: str | None) -> int:
    digits = re.sub(r"\D", "", value or "")
    return int(digits) if digits else 1


def cell_text(cell: dict) -> str:
    return " ".join("\n".join(s["text"] for s in cell["segments"]).split())


def expand_grid(rows: list[list[dict]]) -> list[list[dict]]:
    """Resolves rowspan/colspan so each row lists one cell per column."""
    grid: list[list[dict]] = []
    pending: dict[int, list] = {}  # column → [cell, rows remaining]
    for row in rows:
        out: list[dict] = []
        col = 0
        cells = list(row)
        while cells or any(c >= col for c in pending):
            if col in pending:
                cell, remaining = pending[col]
                out.append(cell)
                if remaining <= 1:
                    del pending[col]
                else:
                    pending[col][1] -= 1
                col += 1
                continue
            if not cells:
                col += 1
                continue
            cell = cells.pop(0)
            for _ in range(cell["colspan"]):
                out.append(cell)
                if cell["rowspan"] > 1:
                    pending[col] = [cell, cell["rowspan"] - 1]
                col += 1
        grid.append(out)
    return grid


# --------------------------------------------------------------------------------------
# Values
# --------------------------------------------------------------------------------------

def clean_title(title: str) -> str:
    """'Olivier Faure (homme politique)' → 'Olivier Faure'."""
    return re.sub(r"\s*\([^)]*\)\s*$", "", title).strip()


def slugify(name: str) -> str:
    ascii_name = unicodedata.normalize("NFKD", name).encode("ascii", "ignore").decode()
    return re.sub(r"[^a-z0-9]+", "-", ascii_name.lower()).strip("-")


def parse_percent(text: str) -> float | None:
    """'17,5' → 17.5, '<1' → 0.5, '—' → None."""
    t = text.replace("\xa0", " ").replace("%", "").strip()
    if not t or t in {"—", "–", "-", "?", "nc", "NC"}:
        return None
    match = re.search(r"(<|&lt;)?\s*(\d+(?:[.,]\d+)?)", t)
    if not match:
        return None
    value = float(match.group(2).replace(",", "."))
    return round(value / 2, 2) if match.group(1) else value


def parse_sample(text: str) -> int | None:
    digits = re.sub(r"\D", "", text.split("(")[0])
    return int(digits) if digits else None


DATE_TOKEN = re.compile(
    r"(\d{1,2})(?:er)?\s*(" + "|".join(sorted(MONTHS, key=len, reverse=True)) + r")?\s*(\d{4})?",
    re.IGNORECASE,
)


def parse_dates(text: str, section_year: int | None) -> tuple[dt.date, dt.date] | None:
    """'27-30 novembre', '30 novembre-2 décembre', '28 novembre - 1er décembre 2026'."""
    tokens = [
        (int(d), MONTHS.get(m.lower()) if m else None, int(y) if y else None)
        for d, m, y in DATE_TOKEN.findall(text.lower())
        if 1 <= int(d) <= 31
    ]
    if not tokens or tokens[-1][1] is None:
        return None
    (start_day, start_month, start_year), (end_day, end_month, end_year) = tokens[0], tokens[-1]
    end_year = end_year or section_year
    if end_year is None:
        return None
    start_month = start_month or end_month
    if start_year is None:
        start_year = end_year - 1 if start_month > end_month else end_year
    try:
        return dt.date(start_year, start_month, start_day), dt.date(end_year, end_month, end_day)
    except ValueError:
        return None


# --------------------------------------------------------------------------------------
# Sanity checks (anyone can edit Wikipedia, and whatever passes here reaches every app)
# Keep in sync with `PollFeed.validate` and `TrustedLinks` in the app.
# --------------------------------------------------------------------------------------

# Poll links shown in the app may only point to these sites (or their subdomains).
TRUSTED_LINK_DOMAINS = (
    "commission-des-sondages.fr",
    "cluster17.com", "elabe.fr", "harris-interactive.fr", "ifop.com", "ifopgroup.com", "ipsos.com",
    "odoxa.fr", "opinion-way.com", "veriangroup.com", "yougov.com",
)
MAX_SHARE = 100.0               # no candidate can score above 100 %
LINE_UP_TOTAL = (85.0, 115.0)   # a line-up's scores add up to about 100 % (rounding, "<1" = 0.5)
SAMPLE_RANGE = (100, 50_000)    # outside this, the sample size is a typo or vandalism
DEFAULT_SAMPLE = 1000


def trusted_link(url: str | None) -> str | None:
    """Returns the link over https if it points to a trusted site, otherwise None."""
    if not url:
        return None
    parts = urllib.parse.urlsplit(url.strip())
    host = (parts.hostname or "").lower()
    if parts.scheme not in ("http", "https") or parts.username or parts.password or parts.port:
        return None
    if not any(host == d or host.endswith("." + d) for d in TRUSTED_LINK_DOMAINS):
        return None
    return urllib.parse.urlunsplit(("https", host, parts.path, parts.query, parts.fragment))


def line_up_problem(results: dict[str, float]) -> str | None:
    """Why a line-up's scores can't be real, or None if they look fine."""
    if any(not 0 <= v <= MAX_SHARE for v in results.values()):
        return "score hors de 0–100 %"
    total = sum(results.values())
    if not LINE_UP_TOTAL[0] <= total <= LINE_UP_TOTAL[1]:
        return f"total de {total:g} %"
    return None


def dates_problem(start: dt.date, end: dt.date, today: dt.date) -> str | None:
    """Why fieldwork dates can't be real, or None if they look fine."""
    if start > end:
        return "début après la fin"
    if end > today + dt.timedelta(days=1):
        return "date dans le futur"
    return None


# --------------------------------------------------------------------------------------
# Tables → dataset
# --------------------------------------------------------------------------------------

class Builder:
    def __init__(self, today: dt.date | None = None) -> None:
        self.today = today or dt.date.today()
        self.candidates: dict[str, dict] = {}
        self.polls: list[dict] = []
        self.used_ids: set[str] = set()
        self.events: list[dict] = []
        self.pollster_names: dict[str, str] = {}
        self.warnings: list[str] = []

    def candidate(self, title: str, short: str, party: str | None, color: str | None) -> str:
        title = clean_title(title)
        cid = slugify(title)
        party = party or KNOWN_PARTIES.get(cid)
        if short == title and len(title.split()) > 1:
            short = title.split(" ", 1)[1]
        if cid not in self.candidates:
            self.candidates[cid] = {
                "id": cid,
                "name": title,
                "shortName": short or title.split()[-1],
                "party": party or "Divers",
                "colorHex": CANDIDATE_COLORS.get(cid) or _usable_color(color)
                or FALLBACK_COLORS[len(self.candidates) % len(FALLBACK_COLORS)],
            }
        elif party and self.candidates[cid]["party"] == "Divers":
            self.candidates[cid]["party"] = party
        return cid

    def add_event(self, text: str, section_year: int | None) -> None:
        dates = parse_dates(text, section_year)
        if dates is None:
            self.warnings.append(f"événement sans date : {text}")
            return
        # Drop the trailing date, which the app shows separately:
        # "X retire sa candidature (21 novembre 2026)." → "X retire sa candidature."
        label = re.sub(r"[\s,–—:-]*\(?\s*\d{1,2}(?:er)?\s+\w+\s+\d{4}\s*\)?\s*\.?\s*$", "", text).strip()
        label = label if label.endswith((".", "!", "?")) else label + "."
        self.events.append({"date": dates[1].isoformat(), "text": label})

    def pollster_name(self, raw: str) -> str:
        """Uses one spelling per institute ("Cluster 17" and "Cluster17" → the first one seen)."""
        key = re.sub(r"[^a-z0-9]", "", slugify(raw))
        return self.pollster_names.setdefault(key, raw)

    def split_pollster(self, raw: str) -> tuple[str, str | None]:
        """'Ifop pour LCI et Sud Radio' → ('Ifop', 'LCI et Sud Radio'): the institute alone names
        the poll and its filter; the commissioning media only show on the poll's page."""
        institute, _, sponsor = raw.partition(" pour ")
        return self.pollster_name(institute.strip()), sponsor.strip() or None

    def unique_id(self, base: str) -> str:
        candidate, n = base, 2
        while candidate in self.used_ids:
            candidate, n = f"{base}-{n}", n + 1
        self.used_ids.add(candidate)
        return candidate

    def add_table(self, table: dict, section_year: int | None, section: str) -> None:
        grid = expand_grid(table["rows"])
        if len(grid) < 3:
            return
        header = grid[0]
        roles: list[tuple[str, object]] = []
        for cell in header:
            text = cell_text(cell).lower()
            links = [l for s in cell["segments"] for l in s["links"] if l["title"]]
            if "sondeur" in text or "institut" in text:
                roles.append(("pollster", None))
            elif text.startswith("date"):
                roles.append(("date", None))
            elif "chantillon" in text:
                roles.append(("sample", None))
            elif text.startswith("autres") or text.startswith("autre"):
                roles.append(("others", None))
            elif text.startswith("candidat"):
                # "Candidat RN": the person is named in each cell, or not chosen yet.
                label = cell_text(cell)[len("candidat"):].lstrip("e ").strip() or "?"
                roles.append(("candidate", {"title": f"Candidat {label}", "short": f"Cand. {label}",
                                            "party": label, "generic": True}))
            elif links:
                party_match = re.search(r"\(([^)]+)\)", cell_text(cell))
                roles.append(("candidate", {
                    "title": links[0]["title"],
                    "short": links[0]["text"].strip(),
                    "party": party_match.group(1).strip() if party_match else None,
                    "generic": False,
                }))
            else:
                roles.append(("ignore", text))

        kinds = [r[0] for r in roles]
        if not {"pollster", "date"} <= set(kinds) or "candidate" not in kinds:
            return

        # Optional color band right under the header.
        body_start = 1
        colors: dict[int, str] = {}
        band = [c for i, c in enumerate(grid[1]) if i < len(roles) and roles[i][0] == "candidate"]
        if band and all(not cell_text(c) for c in band) and any(c.get("bgcolor") for c in band):
            colors = {i: c.get("bgcolor") for i, c in enumerate(grid[1]) if c.get("bgcolor")}
            body_start = 2

        column_candidates: dict[int, dict] = {
            i: {**info, "color": colors.get(i)} for i, (kind, info) in enumerate(roles) if kind == "candidate"
        }
        first_candidate_column = min(column_candidates)

        surveys: dict[tuple, list[dict]] = {}
        order: list[tuple] = []
        for row in grid[body_start:]:
            if len(row) < len(roles):
                continue
            cells = {kind: row[i] for i, (kind, _) in enumerate(roles) if kind in ("pollster", "date", "sample")}
            pollster = cell_text(cells["pollster"])
            if not pollster or pollster.lower().startswith("sondeur"):
                continue
            if row[first_candidate_column] is cells["pollster"]:
                # Full-width row: a campaign event ("X officialise sa candidature – 7 juillet 2026").
                self.add_event(pollster, section_year)
                continue
            key = (id(cells["pollster"]), id(cells["date"]))

            results: dict[str, float] = {}
            seen_cells: set[int] = set()
            for i, column in column_candidates.items():
                cell = row[i]
                if id(cell) in seen_cells:  # joint candidacy spanning several columns
                    continue
                seen_cells.add(id(cell))
                value = parse_percent(cell_text(cell))
                if value is None:
                    continue
                named = next((l for seg in cell["segments"] for l in seg["links"] if l["title"]), None)
                if named:
                    # The column's party only applies to the person the column is about.
                    same_person = slugify(clean_title(named["title"])) == slugify(clean_title(column["title"]))
                    party = column["party"] if column["generic"] or same_person else None
                    cid = self.candidate(named["title"], named["text"].strip(), party, None)
                else:
                    cid = self.candidate(column["title"], column["short"], column["party"], column["color"])
                results.setdefault(cid, value)
            for i, (kind, _) in enumerate(roles):
                if kind == "others":
                    for seg in row[i]["segments"]:
                        value = parse_percent(seg["text"])
                        name_link = next((l for l in seg["links"] if l["title"]), None)
                        if value is None or name_link is None:
                            continue
                        cid = self.candidate(name_link["title"], name_link["text"].strip(), None, None)
                        results[cid] = value
            if len(results) < 3:
                continue

            if key not in surveys:
                order.append(key)
                dates = parse_dates(cell_text(cells["date"]), section_year)
                if dates is None:
                    self.warnings.append(f"[{section}] date illisible « {cell_text(cells['date'])} » ({pollster})")
                institute, sponsor = self.split_pollster(pollster)
                surveys[key] = []
                surveys[key].append({"_meta": {
                    "pollster": institute,
                    "sponsor": sponsor,
                    "dates": dates,
                    "sample": parse_sample(cell_text(cells["sample"])) if "sample" in cells else None,
                    "url": next(iter(cells["pollster"]["external"]), None),
                }})
            surveys[key].append(results)

        for key in order:
            meta, *scenarios = surveys[key]
            meta = meta["_meta"]
            if meta["dates"] is None or not scenarios:
                continue
            start, end = meta["dates"]
            label = f"[{section}] {meta['pollster']} {end.isoformat()}"
            if problem := dates_problem(start, end, self.today):
                self.warnings.append(f"{label} ignoré : {problem}")
                continue
            sample = meta["sample"]
            if sample is not None and not SAMPLE_RANGE[0] <= sample <= SAMPLE_RANGE[1]:
                self.warnings.append(f"{label} : échantillon de {sample} ignoré")
                sample = None
            url = trusted_link(meta["url"])
            if meta["url"] and url is None:
                self.warnings.append(f"{label} : lien non reconnu retiré ({meta['url']})")
            # Line-ups keep their position, so dropping one doesn't renumber (and re-id) the others.
            valid = []
            for k, results in enumerate(scenarios):
                if problem := line_up_problem(results):
                    self.warnings.append(f"{label} hypothèse {k + 1} ignorée : {problem}")
                else:
                    valid.append(k)
            if not valid:
                continue
            primary = max(valid, key=lambda k: (len(scenarios[k]), -k))
            survey_id = self.unique_id(f"{slugify(meta['pollster'])}-{end.isoformat()}")
            for k in valid:
                self.polls.append({
                    "id": f"{survey_id}-h{k + 1}",
                    "surveyID": survey_id,
                    "pollster": meta["pollster"],
                    "sponsor": meta["sponsor"],
                    "fieldworkStart": start.isoformat(),
                    "fieldworkEnd": end.isoformat(),
                    "sampleSize": sample or DEFAULT_SAMPLE,
                    "scenario": f"Hypothèse {k + 1}" if len(scenarios) > 1 else None,
                    "scenarioIndex": k,
                    "isPrimaryScenario": k == primary,
                    "sourceURL": url,
                    "results": scenarios[k],
                })


def _usable_color(color: str | None) -> str | None:
    """Keeps a party color only if it is dark enough to draw a line with."""
    if not color or not re.fullmatch(r"#?[0-9a-fA-F]{6}", color):
        return None
    hex_value = color.lstrip("#")
    r, g, b = (int(hex_value[i:i + 2], 16) for i in (0, 2, 4))
    luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
    return f"#{hex_value.upper()}" if luminance < 200 else None


def build_dataset(html: str, revision_id: int | None) -> tuple[dict, list[str]]:
    parser = PageParser()
    parser.feed(html)
    builder = Builder()

    in_first_round = False
    section_year: int | None = None
    section = ""
    for kind, payload in parser.events:
        if kind == "heading":
            text = payload["text"]
            lowered = text.lower()
            if lowered.startswith(FIRST_ROUND_HEADING):
                in_first_round = True
            elif lowered.startswith(SECOND_ROUND_HEADING) or (payload["level"] == 2 and in_first_round):
                in_first_round = False
            if in_first_round:
                section = text
                years = re.findall(r"\b(20\d\d)\b", text)
                if years:
                    section_year = int(years[-1])
        elif kind == "table" and in_first_round and "wikitable" in payload["class"]:
            builder.add_table(payload, section_year, section)

    polls = sorted(builder.polls, key=lambda p: (p["fieldworkEnd"], p["id"]), reverse=True)
    used = {cid for p in polls for cid in p["results"]}
    candidates = [
        {**c, "withdrawn": True} if cid in WITHDRAWN else c
        for cid, c in builder.candidates.items() if cid in used
    ]
    dataset = {
        "isSample": False,
        "notice": None,
        "source": {
            "name": "Wikipédia",
            "url": PAGE_URL,
            "license": "CC BY-SA 4.0",
            "revisionID": revision_id,
        },
        "updatedAt": dt.date.today().isoformat(),
        "candidates": candidates,
        "polls": polls,
        "events": sorted(builder.events, key=lambda e: e["date"], reverse=True),
    }
    return dataset, builder.warnings


def fetch_html() -> tuple[str, int | None]:
    query = urllib.parse.urlencode({
        "action": "parse", "page": PAGE_TITLE, "prop": "text|revid", "format": "json",
        "formatversion": "2", "disableeditsection": "1", "disabletoc": "1",
    })
    url = f"{API_URL}?{query}"
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            payload = json.load(response)
    except urllib.error.URLError as error:
        if not isinstance(error.reason, ssl.SSLCertVerificationError):
            raise
        # python.org builds on macOS ship without root certificates; the system curl has them.
        output = subprocess.run(
            ["curl", "--fail", "--silent", "--show-error", "--max-time", "30", "-A", USER_AGENT, url],
            check=True, capture_output=True,
        ).stdout
        payload = json.loads(output)
    return payload["parse"]["text"], payload["parse"].get("revid")


def same_content(old: dict, new: dict) -> bool:
    """Compares two datasets, ignoring when they were generated and from which page revision."""
    def strip(dataset: dict) -> dict:
        source = {k: v for k, v in (dataset.get("source") or {}).items() if k != "revisionID"}
        return {**{k: v for k, v in dataset.items() if k != "updatedAt"}, "source": source}
    return strip(old) == strip(new)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--input", type=Path, help="Saved page HTML (or API JSON) instead of fetching")
    parser.add_argument("--output", default=str(DEFAULT_OUTPUT), help="Output path, or - for stdout")
    parser.add_argument(
        "--min-ratio", type=float, default=0.9,
        help="Refuse to overwrite the output if it would keep fewer than this share of its polls (default 0.9)",
    )
    args = parser.parse_args()

    if args.input:
        raw = args.input.read_text(encoding="utf-8")
        if raw.lstrip().startswith("{"):
            parsed = json.loads(raw)["parse"]
            html, revision = parsed["text"], parsed.get("revid")
        else:
            html, revision = raw, None
    else:
        html, revision = fetch_html()

    dataset, warnings = build_dataset(html, revision)
    for warning in warnings:
        print(f"warning: {warning}", file=sys.stderr)
    if not dataset["polls"]:
        print("error: no polls parsed — the page layout may have changed", file=sys.stderr)
        return 1

    if args.output == "-":
        sys.stdout.write(json.dumps(dataset, ensure_ascii=False, indent=2) + "\n")
        return 0

    output = Path(args.output)
    previous = json.loads(output.read_text(encoding="utf-8")) if output.exists() else None
    if previous is not None:
        # Safety net for the scheduled job: a big drop in polls almost certainly means Wikipedia
        # changed its layout, so keep the last good file rather than publishing a broken one.
        old_count = len({p.get("surveyID", p["id"]) for p in previous.get("polls", [])})
        new_count = len({p["surveyID"] for p in dataset["polls"]})
        if old_count and new_count < old_count * args.min_ratio:
            print(f"error: {new_count} polls parsed vs {old_count} before — not overwriting {output}", file=sys.stderr)
            return 1
        # Only rewrite the file when the polls, candidates or events changed, so the scheduled job
        # doesn't commit for every unrelated Wikipedia edit or every new day.
        if same_content(previous, dataset):
            print(f"no change → {output} left as is", file=sys.stderr)
            return 0

    output.write_text(json.dumps(dataset, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    surveys = len({p["surveyID"] for p in dataset["polls"]})
    print(
        f"{surveys} sondages ({len(dataset['polls'])} hypothèses), {len(dataset['candidates'])} candidats"
        f" → {args.output}",
        file=sys.stderr,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
