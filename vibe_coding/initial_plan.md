# Plan: `pdf.db.builder` — search local PDF papers via GROBID + SQLite + Shiny

## Context

You have hundreds of research-paper PDFs on your computer and want to search them by
title / year / abstract, then open the underlying file. The chosen architecture (from our
discussion) is a **two-part R package** in `pdf.db.builder/`:

1. **Python preprocessing** (shipped in `inst/python/`) — uses a local **GROBID** service to
   extract metadata (title, year, abstract, authors, DOI, journal) from each PDF and writes
   it, together with the absolute file path, into a **SQLite** database with an **FTS5**
   full-text index.
2. **R Shiny app** (shipped in `inst/shiny/`, launched by an exported R function) — searches
   the database, shows results, and opens the selected PDF with the OS default viewer.

The current `pdf.db.builder/` is an untouched RStudio package skeleton (stock `DESCRIPTION`,
empty `R/`, `NAMESPACE`). Everything below is new. The sibling `pdf_db_builder/` (underscore)
is left untouched.

---

## Part 1 — Python ingestion (`inst/python/`)

Uses the official **`grobid-client-python`** library
(https://github.com/grobidOrg/grobid-client-python). That client is **batch- and
directory-oriented**: `GrobidClient.process(service, input_path, output_path, n=...)`
concurrently converts an entire folder of PDFs into per-PDF `.tei.xml` files. So ingestion
is a two-step pipeline: **(A) PDFs → TEI XML** (the client), then **(B) TEI XML → SQLite**
(our parser).

### `inst/python/grobid_ingest.py`
Standalone CLI script (no R dependency) that builds/updates the SQLite DB.

- **Args:** `--pdf-dir` (root to scan), `--db` (output sqlite path),
  `--out-dir` (persistent cache of `.json`/`.tei.xml`, default `<db_dir>/grobid_out`),
  `--grobid-url` (default `http://localhost:8070`), `--config` (optional path to a
  grobid client `config.json`), `--n` (concurrency, default 10), `--reprocess`
  (force re-conversion + re-parse even if unchanged).
- **Step A — PDF → JSON (grobid-client-python):**
  ```python
  from grobid_client.grobid_client import GrobidClient
  client = GrobidClient(grobid_server=grobid_url)        # or GrobidClient(config_path=cfg)
  client.process("processHeaderDocument",
                 input_path=pdf_dir, output_path=out_dir,
                 n=n, consolidate_header=True,
                 json_output=True, force=reprocess)
  ```
  Header service is used (not full-text) — faster and sufficient for
  title/year/abstract. `json_output=True` makes the client also emit a `.json` per PDF
  (via its `TEI2LossyJSONConverter`); the `biblio` block of that JSON carries all header
  metadata, so **we parse the JSON dict, not the TEI XML** — simpler and stdlib-only.
  (A `.tei.xml` is still written alongside as a harmless cache.) With `force=False` the
  client **skips PDFs already converted**, giving cheap incremental re-runs; `--reprocess`
  sets `force=True`.
- **Step B — JSON → SQLite (our code, stdlib `json`):**
  1. Walk `--pdf-dir` for `*.pdf` to build a `basename → absolute pdf path` map (so each
     JSON file can be linked back to the PDF the app must open).
  2. For each `*.json` in `--out-dir`, load it and read the `biblio` block:
     - title → `biblio["title"]`
     - authors → `biblio["authors"]` (structured forename/surname → join "Given Surname",
       `; `-separated)
     - year → `biblio["publication_year"]` (int; fall back to parsing `publication_date`)
     - abstract → `biblio["abstract"]` (passage segments → concatenate + whitespace-normalize)
     - doi → `biblio["doi"]`
     - journal → `biblio["journal"]`
  3. Upsert into `papers` keyed on `filepath` (idempotent); FTS index synced by triggers.
  4. Record `grobid_status` (`ok` / `no_pdf_match` / `parse_error`) so failures are
     visible and re-runnable.
- **Robustness:** per-file try/except in step B (one bad JSON never aborts the batch); a
  summary printed at the end (N parsed / N failed); `--verbose` for per-file logging.
- **Structure:** parsing/normalization split into small **importable, pure helpers**
  (e.g. `record_from_biblio(biblio, pdf_path) -> dict`, `upsert_paper(conn, rec)`) so they
  can be unit-tested against a checked-in sample JSON without a running GROBID server.

### `inst/python/config.json` (optional, sample)
A sample grobid client config the user can point `--config` at:
```json
{ "grobid_server": "http://localhost:8070", "batch_size": 1000,
  "sleep_time": 5, "timeout": 60, "coordinates": ["persName", "figure", "ref"] }
```

### `inst/python/requirements.txt`
`grobid-client-python` only (it pulls in `requests` + `dateparser`, and provides the
TEI→JSON converter). We read the JSON with stdlib `json`; `sqlite3`, `argparse`, `pathlib`
are stdlib — so **no `lxml` needed**.

### SQLite schema (created by the script if absent)
```sql
CREATE TABLE papers (
  id INTEGER PRIMARY KEY,
  filepath   TEXT UNIQUE NOT NULL,   -- absolute path, used to open the PDF
  filename   TEXT,
  title      TEXT,
  authors    TEXT,                    -- "A; B; C"
  year       INTEGER,
  abstract   TEXT,
  doi        TEXT,
  journal    TEXT,
  file_mtime REAL,                    -- for incremental skip
  grobid_status TEXT,
  ingested_at   TEXT
);
-- Full-text index over the searchable columns
CREATE VIRTUAL TABLE papers_fts USING fts5(
  title, abstract, authors,
  content='papers', content_rowid='id'
);
-- triggers: papers_ai / papers_ad / papers_au keep papers_fts in sync
```

---

## Part 2 — R package

### `DESCRIPTION`
Fill in real Title/Description/Author, set **MIT license**, and declare:
- **Imports:** `DBI`, `RSQLite`, `shiny`, `DT`
- **Suggests:** `testthat (>= 3.0.0)`
- **`Config/testthat/edition: 3`** (use testthat 3rd edition + `local_mocked_bindings`)

**Testability note:** every exported R function is written so it can be unit-tested without
a live GROBID server, a real Python install, or actually launching a PDF viewer. Side-effecting
calls (`system2`, HTTP) are isolated into small internal helpers that tests mock via
`testthat::local_mocked_bindings()`; DB functions are tested against a temp SQLite fixture.

### `R/db.R`
- `pdfdb_connect(db_path)` → returns an RSQLite connection (validates file exists).
- `search_papers(con, query, limit = 100)` → runs an FTS5 `MATCH` query joined back to
  `papers`, ordered by `bm25(papers_fts)`, returning a data.frame with
  `id, title, authors, year, journal, filepath` plus a `snippet()` of the abstract for
  match context. Empty query returns most-recent rows so the app isn't blank on load.
- `list_all(con, limit)` helper for the empty-query / browse case.

### `R/ingest.R`
- `build_database(pdf_dir, db_path, grobid_url = "http://localhost:8070", python = "python3", ...)`
  — locates the bundled script with
  `system.file("python/grobid_ingest.py", package = "pdf.db.builder")` and runs it via
  `system2(python, ...)`, streaming output. This is a convenience wrapper; users can also
  run the Python script directly.
- `grobid_alive(grobid_url)` — GETs `/api/isalive`, returns TRUE/FALSE so callers can fail
  early with a clear message.

### `R/open_pdf.R`
- `open_pdf(path)` — cross-platform open with the OS default viewer:
  macOS `open`, Windows `shell.exec`, Linux `xdg-open`. Guards against missing files.
- Internal `.open_command(path, os)` returns the command + args as data (pure, no side
  effect) so the mapping is unit-testable; `open_pdf` just executes it via `system2`.

### `R/app.R`
- `run_app(db_path)` — sets the DB path (via `options()`/env var) and launches
  `shiny::runApp(system.file("shiny", package = "pdf.db.builder"))`.

### `inst/shiny/app.R`
Single-file Shiny app:
- **UI:** a search `textInput`, a `DT::DTOutput` results table (Title, Year, Authors,
  Journal), an abstract panel for the selected row, and an **"Open selected PDF"**
  `actionButton`.
- **Server:** reactive that calls `search_papers()` on query change; row selection fills the
  abstract panel; the button calls `open_pdf()` on the selected row's `filepath`.
- Reads the DB path from the option set by `run_app()` (falls back to an env var so the app
  can also be launched directly during development).

### Unit tests (testthat) — `tests/testthat/`
Every R function gets a test file. `tests/testthat.R` is the standard runner.
- **`test-db.R`** — build a temp SQLite DB with the schema + a few fixture rows (pure R via
  RSQLite, no GROBID needed); assert `pdfdb_connect()` connects, `search_papers()` returns
  the expected rows for a matching query / empty result for a non-match / falls back to
  `list_all()` on empty query, and that bm25 ordering + abstract snippet come back.
- **`test-open_pdf.R`** — assert `.open_command()` yields the right command per OS
  (`open` / `shell.exec` / `xdg-open`); assert `open_pdf()` errors on a missing file; use
  `local_mocked_bindings()` to stub `system2` and confirm `open_pdf()` calls it with the
  resolved command instead of actually opening a viewer.
- **`test-ingest.R`** — `local_mocked_bindings()` to stub `system2`/HTTP: assert
  `build_database()` assembles the correct `python3 <script> --pdf-dir … --db …` invocation,
  and that `grobid_alive()` returns TRUE/FALSE from a mocked `/api/isalive` response.
- **`test-app.R`** — assert `run_app()` sets the DB-path option/env and calls the (mocked)
  `shiny::runApp` with the packaged app dir; the app's reactive logic is exercised indirectly
  through `search_papers()` tests.

(Optional, if you want it: a small Python test for `record_from_biblio()` against a
checked-in sample `.json` fixture. Say the word and I'll add `inst/python/tests/`.)

### Docs & metadata
- Roxygen comments on every exported function → generate `man/*.Rd` and `NAMESPACE`
  with `devtools::document()`.
- `README.md` at package root: the end-to-end workflow (start GROBID → build DB → run app).
- Update `.gitignore` to exclude `*.db`, `__pycache__/`, Python venvs.

---

## GROBID runtime (documented, not code)
GROBID runs as a local Docker service; the pipeline talks to it over HTTP:
```bash
docker run --rm -p 8070:8070 lfoppiano/grobid:0.8.1
```
This will be captured in the README as step 1.

---

## Files to create/modify
- **Modify:** `pdf.db.builder/DESCRIPTION`, `pdf.db.builder/NAMESPACE` (via roxygen),
  `pdf.db.builder/.gitignore`
- **Create:** `R/db.R`, `R/ingest.R`, `R/open_pdf.R`, `R/app.R`
- **Create:** `inst/python/grobid_ingest.py`, `inst/python/requirements.txt`,
  `inst/python/config.json`
- **Create:** `inst/shiny/app.R`
- **Create:** `tests/testthat.R`, `tests/testthat/test-db.R`,
  `tests/testthat/test-open_pdf.R`, `tests/testthat/test-ingest.R`,
  `tests/testthat/test-app.R`
- **Create:** `README.md`, and `man/*.Rd` (generated)

---

## Verification (end-to-end)
1. **GROBID up:** `docker run --rm -p 8070:8070 lfoppiano/grobid:0.8.1`, then in R
   `grobid_alive()` returns TRUE.
2. **Ingest a small sample:** point `build_database()` (or the Python script directly) at a
   folder with ~5 PDFs; confirm rows land in the DB:
   `sqlite3 papers.db "SELECT title, year FROM papers;"`.
3. **Incremental re-run:** run again unchanged → all files reported "skipped".
4. **Search:** in R, `con <- pdfdb_connect("papers.db"); search_papers(con, "methylation")`
   returns ranked rows.
5. **App:** `run_app("papers.db")` → search, select a row, click "Open selected PDF" and
   confirm the PDF opens in the default viewer.
6. **Unit tests:** `devtools::test()` — all testthat tests pass (they run without GROBID,
   Python, or a viewer thanks to mocking + a temp SQLite fixture).
7. **Package check:** `devtools::document()` then `R CMD check` (or `devtools::check()`)
   passes without errors.

## Open considerations (defaults chosen; tell me to change any)
- **Header-only GROBID** extraction (fast, gives title/year/abstract/authors/doi/journal).
  Switch to full-text later if you also want to search body content.
- **`system2` (not `reticulate`)** to invoke Python — simplest, no Python-env coupling.
- **MIT license** for the package.
