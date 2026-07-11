# Internal HTTP GET wrapper (isolated so tests can mock it).
.http_get <- function(url) {
  con <- url(url)
  on.exit(close(con))
  paste(readLines(con, warn = FALSE), collapse = "\n")
}

# Internal system2 wrapper (isolated so tests can mock it).
.run_python <- function(python, args) {
  system2(python, args = args)
}

#' Check whether a GROBID server is reachable
#'
#' Calls the GROBID `/api/isalive` endpoint and reports whether it responds
#' affirmatively. Useful for failing early with a clear message before a long
#' ingestion run.
#'
#' @param grobid_url Base URL of the GROBID server.
#'
#' @return `TRUE` if the server reports it is alive, otherwise `FALSE`.
#' @export
#'
#' @examples
#' \dontrun{
#' grobid_alive("http://localhost:8070")
#' }
grobid_alive <- function(grobid_url = "http://localhost:8070") {
  endpoint <- paste0(sub("/$", "", grobid_url), "/api/isalive")
  response <- tryCatch(.http_get(endpoint), error = function(e) NULL)
  isTRUE(!is.null(response) && grepl("true", tolower(response), fixed = TRUE))
}

#' Build or update the paper metadata database
#'
#' Convenience wrapper that runs the bundled Python ingestion script
#' (`inst/python/grobid_ingest.py`). The script converts PDFs to metadata via a
#' GROBID server and loads the results into a SQLite database with a full-text
#' index. You can equivalently run that script directly from the shell.
#'
#' Requires a running GROBID server (see the package README) and the Python
#' dependencies in `inst/python/requirements.txt` (`grobid-client-python`).
#'
#' @param pdf_dir Folder of PDFs to scan (searched recursively).
#' @param db_path Output SQLite database path.
#' @param grobid_url Base URL of the GROBID server.
#' @param python Python interpreter to invoke.
#' @param out_dir Optional GROBID output cache directory.
#' @param config Optional path to a grobid-client `config.json`
#'   (overrides `grobid_url`).
#' @param n GROBID concurrency level.
#' @param reprocess If `TRUE`, force re-conversion and re-parse of everything.
#' @param skip_grobid If `TRUE`, skip the GROBID step and only reload existing
#'   JSON output into the database.
#'
#' @return Invisibly, the integer exit status of the Python process.
#' @export
#'
#' @examples
#' \dontrun{
#' build_database("~/papers", "papers.db")
#' }
build_database <- function(pdf_dir, db_path,
                           grobid_url = "http://localhost:8070",
                           python = "python3",
                           out_dir = NULL, config = NULL, n = 10,
                           reprocess = FALSE, skip_grobid = FALSE) {
  script <- system.file("python", "grobid_ingest.py", package = "pdf.db.builder")
  if (!nzchar(script)) {
    stop("Could not locate grobid_ingest.py in the installed package.", call. = FALSE)
  }
  args <- c(
    shQuote(script),
    "--pdf-dir", shQuote(normalizePath(pdf_dir, mustWork = FALSE)),
    "--db", shQuote(db_path),
    "--grobid-url", shQuote(grobid_url),
    "--n", as.character(n)
  )
  if (!is.null(out_dir)) args <- c(args, "--out-dir", shQuote(out_dir))
  if (!is.null(config)) args <- c(args, "--config", shQuote(config))
  if (isTRUE(reprocess)) args <- c(args, "--reprocess")
  if (isTRUE(skip_grobid)) args <- c(args, "--skip-grobid")

  status <- .run_python(python, args)
  invisible(status)
}
