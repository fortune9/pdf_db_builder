# Build or update the paper metadata database

Convenience wrapper that runs the bundled Python ingestion script
(`inst/python/grobid_ingest.py`). The script converts PDFs to metadata
via a GROBID server and loads the results into a SQLite database with a
full-text index. You can equivalently run that script directly from the
shell.

## Usage

``` r
build_database(
  pdf_dir,
  db_path,
  grobid_url = "http://localhost:8070",
  python = "python3",
  out_dir = NULL,
  config = NULL,
  n = 10,
  reprocess = FALSE,
  skip_grobid = FALSE
)
```

## Arguments

- pdf_dir:

  Folder of PDFs to scan (searched recursively).

- db_path:

  Output SQLite database path.

- grobid_url:

  Base URL of the GROBID server.

- python:

  Python interpreter to invoke.

- out_dir:

  Optional GROBID output cache directory.

- config:

  Optional path to a grobid-client `config.json` (overrides
  `grobid_url`).

- n:

  GROBID concurrency level.

- reprocess:

  If `TRUE`, force re-conversion and re-parse of everything.

- skip_grobid:

  If `TRUE`, skip the GROBID step and only reload existing JSON output
  into the database.

## Value

Invisibly, the integer exit status of the Python process.

## Details

Requires a running GROBID server (see the package README) and the Python
dependencies in `inst/python/requirements.txt` (`grobid-client-python`).

## Examples

``` r
if (FALSE) { # \dontrun{
build_database("~/papers", "papers.db")
} # }
```
