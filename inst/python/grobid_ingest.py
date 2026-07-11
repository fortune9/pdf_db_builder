#!/usr/bin/env python3
"""Build/update a SQLite database of PDF paper metadata using GROBID.

Two-step pipeline:

  Step A  PDF -> JSON   using the official ``grobid-client-python`` client with
                        ``json_output=True`` (header service). GROBID + the
                        client's TEI->JSON converter emit a ``.json`` per PDF
                        whose ``biblio`` block holds the header metadata.
  Step B  JSON -> SQLite  we read each ``.json`` dict and upsert a record into a
                          ``papers`` table backed by an FTS5 full-text index.

The metadata-parsing helpers (``record_from_biblio`` etc.) and the DB helpers
(``init_db``, ``upsert_paper``) are importable and side-effect free so they can
be unit-tested without a running GROBID server.

Example
-------
    python3 grobid_ingest.py --pdf-dir ~/papers --db papers.db
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sqlite3
import sys
from datetime import datetime, timezone
from pathlib import Path

# --------------------------------------------------------------------------- #
# SQLite schema
# --------------------------------------------------------------------------- #

SCHEMA = """
CREATE TABLE IF NOT EXISTS papers (
  id            INTEGER PRIMARY KEY,
  filepath      TEXT UNIQUE NOT NULL,   -- absolute path, used to open the PDF
  filename      TEXT,
  title         TEXT,
  authors       TEXT,                   -- "Given Surname; Given Surname"
  year          INTEGER,
  abstract      TEXT,
  doi           TEXT,
  journal       TEXT,
  file_mtime    REAL,                   -- source PDF mtime, for incremental skip
  grobid_status TEXT,                   -- ok | no_pdf_match | parse_error
  ingested_at   TEXT
);

CREATE VIRTUAL TABLE IF NOT EXISTS papers_fts USING fts5(
  title, abstract, authors,
  content='papers', content_rowid='id'
);

-- Keep the FTS index in sync with the papers table.
CREATE TRIGGER IF NOT EXISTS papers_ai AFTER INSERT ON papers BEGIN
  INSERT INTO papers_fts(rowid, title, abstract, authors)
  VALUES (new.id, new.title, new.abstract, new.authors);
END;

CREATE TRIGGER IF NOT EXISTS papers_ad AFTER DELETE ON papers BEGIN
  INSERT INTO papers_fts(papers_fts, rowid, title, abstract, authors)
  VALUES ('delete', old.id, old.title, old.abstract, old.authors);
END;

CREATE TRIGGER IF NOT EXISTS papers_au AFTER UPDATE ON papers BEGIN
  INSERT INTO papers_fts(papers_fts, rowid, title, abstract, authors)
  VALUES ('delete', old.id, old.title, old.abstract, old.authors);
  INSERT INTO papers_fts(rowid, title, abstract, authors)
  VALUES (new.id, new.title, new.abstract, new.authors);
END;
"""


def init_db(conn: sqlite3.Connection) -> None:
    """Create the papers table, FTS index and sync triggers if absent."""
    conn.executescript(SCHEMA)
    conn.commit()


# --------------------------------------------------------------------------- #
# JSON -> record helpers (pure, unit-testable)
# --------------------------------------------------------------------------- #

def _normalize_ws(text: str) -> str:
    """Collapse runs of whitespace to single spaces and strip."""
    return re.sub(r"\s+", " ", text or "").strip()


def _first_str(value) -> str:
    """Return a plain string from a value that may be str, list or dict."""
    if value is None:
        return ""
    if isinstance(value, str):
        return value
    if isinstance(value, list):
        for item in value:
            s = _first_str(item)
            if s:
                return s
        return ""
    if isinstance(value, dict):
        return _first_str(value.get("text") or value.get("name"))
    return str(value)


def _as_text(value) -> str:
    """Flatten a field that may be a string, a list of passages, or a dict."""
    if value is None:
        return ""
    if isinstance(value, str):
        return _normalize_ws(value)
    if isinstance(value, list):
        parts = []
        for item in value:
            if isinstance(item, str):
                parts.append(item)
            elif isinstance(item, dict):
                parts.append(item.get("text") or item.get("passage") or "")
        return _normalize_ws(" ".join(p for p in parts if p))
    if isinstance(value, dict):
        return _normalize_ws(value.get("text", ""))
    return _normalize_ws(str(value))


def _authors_text(value) -> str:
    """Join GROBID authors into a '; '-separated 'Given Surname' string."""
    if not value:
        return ""
    if isinstance(value, str):
        return _normalize_ws(value)
    names = []
    for author in value:
        if isinstance(author, str):
            name = author.strip()
        elif isinstance(author, dict):
            name = (author.get("name") or "").strip()
            if not name:
                first = (author.get("first") or author.get("forename")
                         or author.get("given") or "")
                last = (author.get("last") or author.get("surname")
                        or author.get("family") or "")
                name = _normalize_ws(f"{first} {last}")
        else:
            name = ""
        if name:
            names.append(name)
    return "; ".join(names)


def _year(biblio: dict):
    """Best-effort publication year as an int, or None."""
    raw = biblio.get("publication_year") or biblio.get("year")
    if raw:
        m = re.search(r"(1[5-9]\d{2}|20\d{2})", str(raw))
        if m:
            return int(m.group(1))
    date = biblio.get("publication_date") or biblio.get("date") or ""
    m = re.search(r"(1[5-9]\d{2}|20\d{2})", str(date))
    return int(m.group(1)) if m else None


def record_from_biblio(biblio: dict, pdf_path: str) -> dict:
    """Map a GROBID ``biblio`` dict + source PDF path to a papers record."""
    biblio = biblio or {}
    p = Path(pdf_path)
    return {
        "filepath": str(p.resolve()),
        "filename": p.name,
        "title": _normalize_ws(_first_str(biblio.get("title"))),
        "authors": _authors_text(biblio.get("authors")),
        "year": _year(biblio),
        "abstract": _as_text(biblio.get("abstract")),
        "doi": _first_str(biblio.get("doi")).strip() or None,
        "journal": _normalize_ws(_first_str(biblio.get("journal"))) or None,
    }


def load_biblio(json_path) -> dict:
    """Load a GROBID JSON file and return its ``biblio`` block (or the doc)."""
    with open(json_path, encoding="utf-8") as fh:
        data = json.load(fh)
    if isinstance(data, dict):
        return data.get("biblio") or data
    return {}


# --------------------------------------------------------------------------- #
# DB upsert (pure, unit-testable)
# --------------------------------------------------------------------------- #

def upsert_paper(conn: sqlite3.Connection, record: dict,
                 status: str = "ok", mtime: float = None) -> None:
    """Insert or update a paper row keyed on ``filepath`` (FTS synced by triggers)."""
    row = dict(record)
    row["file_mtime"] = mtime
    row["grobid_status"] = status
    row["ingested_at"] = datetime.now(timezone.utc).isoformat(timespec="seconds")
    conn.execute(
        """
        INSERT INTO papers (filepath, filename, title, authors, year, abstract,
                            doi, journal, file_mtime, grobid_status, ingested_at)
        VALUES (:filepath, :filename, :title, :authors, :year, :abstract,
                :doi, :journal, :file_mtime, :grobid_status, :ingested_at)
        ON CONFLICT(filepath) DO UPDATE SET
            filename=excluded.filename, title=excluded.title,
            authors=excluded.authors, year=excluded.year,
            abstract=excluded.abstract, doi=excluded.doi,
            journal=excluded.journal, file_mtime=excluded.file_mtime,
            grobid_status=excluded.grobid_status, ingested_at=excluded.ingested_at
        """,
        row,
    )


# --------------------------------------------------------------------------- #
# Filesystem helpers
# --------------------------------------------------------------------------- #

def build_pdf_map(pdf_dir: str) -> dict:
    """Map each PDF's stem -> absolute path, for linking JSON back to its PDF."""
    mapping = {}
    for pdf in Path(pdf_dir).rglob("*.pdf"):
        mapping[pdf.stem] = str(pdf.resolve())
    return mapping


def json_stem(path) -> str:
    """Recover the original PDF stem from a GROBID output filename."""
    name = Path(path).name
    if name.endswith(".json"):
        name = name[: -len(".json")]
    for suffix in (".grobid.tei", ".tei", ".grobid"):
        if name.endswith(suffix):
            name = name[: -len(suffix)]
            break
    return name


# --------------------------------------------------------------------------- #
# Pipeline steps
# --------------------------------------------------------------------------- #

def run_grobid(pdf_dir, out_dir, grobid_url, config, n, force, verbose=False):
    """Step A: convert PDFs to JSON via grobid-client-python."""
    from grobid_client.grobid_client import GrobidClient  # imported lazily

    os.makedirs(out_dir, exist_ok=True)
    client = (GrobidClient(config_path=config) if config
              else GrobidClient(grobid_server=grobid_url))
    if verbose:
        print(f"[grobid] processing {pdf_dir} -> {out_dir} (n={n}, force={force})")
    client.process(
        "processHeaderDocument",
        input_path=pdf_dir,
        output=out_dir,
        n=n,
        consolidate_header=True,
        json_output=True,
        force=force,
    )


def load_into_db(conn, pdf_dir, out_dir, reprocess=False, verbose=False):
    """Step B: parse GROBID JSON files and upsert them into the DB."""
    pdf_map = build_pdf_map(pdf_dir)
    existing = {fp: mt for fp, mt in
                conn.execute("SELECT filepath, file_mtime FROM papers")}

    parsed = skipped = failed = 0
    for json_file in sorted(Path(out_dir).rglob("*.json")):
        stem = json_stem(json_file)
        pdf_path = pdf_map.get(stem)
        if not pdf_path:
            failed += 1
            if verbose:
                print(f"[skip]  no PDF for {json_file.name}")
            continue

        abspath = str(Path(pdf_path).resolve())
        mtime = os.path.getmtime(pdf_path)
        if not reprocess and existing.get(abspath) == mtime:
            skipped += 1
            if verbose:
                print(f"[skip]  unchanged {Path(pdf_path).name}")
            continue

        try:
            biblio = load_biblio(json_file)
            record = record_from_biblio(biblio, pdf_path)
            upsert_paper(conn, record, status="ok", mtime=mtime)
            parsed += 1
            if verbose:
                print(f"[ok]    {record['title'][:70] or Path(pdf_path).name}")
        except Exception as exc:  # noqa: BLE001 - one bad file must not abort
            failed += 1
            record = record_from_biblio({}, pdf_path)
            upsert_paper(conn, record, status="parse_error", mtime=mtime)
            print(f"[error] {Path(pdf_path).name}: {exc}", file=sys.stderr)

    conn.commit()
    return {"parsed": parsed, "skipped": skipped, "failed": failed}


# --------------------------------------------------------------------------- #
# CLI
# --------------------------------------------------------------------------- #

def parse_args(argv=None):
    p = argparse.ArgumentParser(description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--pdf-dir", required=True, help="Root folder of PDFs to scan")
    p.add_argument("--db", required=True, help="Output SQLite database path")
    p.add_argument("--out-dir", default=None,
                   help="GROBID output cache (default: <db_dir>/grobid_out)")
    p.add_argument("--grobid-url", default="http://localhost:8070",
                   help="GROBID server URL (default: %(default)s)")
    p.add_argument("--config", default=None,
                   help="Path to a grobid-client config.json (overrides --grobid-url)")
    p.add_argument("--n", type=int, default=10, help="GROBID concurrency (default: 10)")
    p.add_argument("--reprocess", action="store_true",
                   help="Force re-conversion and re-parse of everything")
    p.add_argument("--skip-grobid", action="store_true",
                   help="Skip step A; only (re)load existing JSON into the DB")
    p.add_argument("--verbose", action="store_true", help="Per-file logging")
    return p.parse_args(argv)


def main(argv=None):
    args = parse_args(argv)
    out_dir = args.out_dir or str(Path(args.db).resolve().parent / "grobid_out")

    if not args.skip_grobid:
        run_grobid(args.pdf_dir, out_dir, args.grobid_url, args.config,
                   args.n, args.reprocess, args.verbose)

    conn = sqlite3.connect(args.db)
    try:
        init_db(conn)
        stats = load_into_db(conn, args.pdf_dir, out_dir,
                             reprocess=args.reprocess, verbose=args.verbose)
    finally:
        conn.close()

    print(f"Done: {stats['parsed']} parsed, {stats['skipped']} skipped, "
          f"{stats['failed']} failed -> {args.db}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
