# pdf.db.builder

Build a searchable local database of your research-paper PDFs.

`pdf.db.builder` extracts bibliographic metadata — **title, authors,
year, abstract, journal, DOI** — from a folder of PDFs using a local
[GROBID](https://github.com/grobidOrg/grobid) service, stores it in a
**SQLite** database with a **full-text (FTS5)** index, and ships a
**Shiny app** to search the papers and open the underlying PDF in your
default viewer.

    PDFs ──► GROBID (grobid-client-python, JSON output) ──► SQLite + FTS5 ──► Shiny search app
            └────────────── Python (inst/python) ──────────┘   └──────── R package ────────┘

## Requirements

- **R** with `DBI`, `RSQLite`, `shiny`, `DT`
- **Python 3** with `grobid-client-python` (see
  `inst/python/requirements.txt`)
- A **running GROBID server** (Docker is easiest)

## 1. Start GROBID

``` bash
docker run --rm -p 8070:8070 grobid/grobid:0.9.0-crf
# or docker run --rm -p 8070:8070 grobid/grobid:0.9.0-full for full model (slower, more accurate)
```

Check dockerhub for the latest GROBID images:
<https://hub.docker.com/r/grobid/grobid/tags>.

Check it from R:

``` r

pdf.db.builder::grobid_alive("http://localhost:8070")  # TRUE when ready
```

## 2. Install the package and Python deps

``` r

install.packages(c("DBI", "RSQLite", "shiny", "DT"))
install.packages("devtools")
devtools::install_github("fortune9/pdf.db.builder")
# get the python deps (grobid-client-python) for the bundled script
system.file("python/requirements.txt", package="pdf.db.builder")
```

``` bash
# then install the python deps in your environment
pip install -r /path/to/R/library/pdf.db.builder/inst/python/requirements.txt
```

## 3. Build the database

From R (wraps the bundled Python script):

``` r

library(pdf.db.builder)
build_database(
  pdf_dir = "~/papers",     # scanned recursively for *.pdf
  db_path = "papers.db"
)
```

…or run the Python script directly:

``` bash
python3 inst/python/grobid_ingest.py --pdf-dir ~/papers --db papers.db
```

Re-running is **incremental** — already-processed, unchanged PDFs are
skipped. Use `--reprocess` (or `reprocess = TRUE`) to force a full
rebuild.

## 4. Search

``` r

con <- pdfdb_connect("papers.db")
search_papers(con, "methylation")   # ranked full-text results
DBI::dbDisconnect(con)
```

## 5. Launch the search app

``` r

run_app("papers.db")
```

Type a query, select a paper, and click **Open selected PDF** to open it
in your system’s default viewer.

## How it works

- **`inst/python/grobid_ingest.py`** — Step A converts PDFs to JSON with
  `grobid-client-python` (`processHeaderDocument`, `json_output=True`);
  Step B parses each JSON `biblio` block and upserts a row into the
  `papers` table. The FTS5 index `papers_fts` is kept in sync by
  triggers.
- **R package** — [`pdfdb_connect()`](reference/pdfdb_connect.md),
  [`search_papers()`](reference/search_papers.md) /
  [`list_all()`](reference/list_all.md),
  [`open_pdf()`](reference/open_pdf.md),
  [`build_database()`](reference/build_database.md) /
  [`grobid_alive()`](reference/grobid_alive.md), and
  [`run_app()`](reference/run_app.md). Check the reference
  [here](https://fortune9.github.io/pdf_db_builder/reference/index.html)
  for details.

## Documentation

One can read the full documentation at
<https://fortune9.github.io/pdf_db_builder/>.

## Development

``` r

devtools::document()   # regenerate man/ and NAMESPACE
devtools::test()       # run the testthat suite
devtools::check()      # R CMD check
```

## Authors

- Zhenguo Zhang <zhangz.sci@gmail.com>: creator, maintainer

## License

MIT © 2026 Zhenguo Zhang
