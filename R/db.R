#' Connect to a pdf.db.builder SQLite database
#'
#' Opens a connection to the SQLite database produced by the Python ingestion
#' step (see [build_database()]). The caller is responsible for disconnecting
#' with [DBI::dbDisconnect()].
#'
#' @param db_path Path to the SQLite database file.
#'
#' @return A DBI connection to the SQLite database.
#' @export
#'
#' @examples
#' \dontrun{
#' con <- pdfdb_connect("papers.db")
#' on.exit(DBI::dbDisconnect(con))
#' }
pdfdb_connect <- function(db_path) {
  if (!file.exists(db_path)) {
    stop("Database not found: ", db_path, call. = FALSE)
  }
  DBI::dbConnect(RSQLite::SQLite(), db_path)
}

# Build a safe FTS5 MATCH expression from free-text user input.
# Tokenises on non-alphanumeric characters and quotes each token so that
# punctuation in the query can never break FTS5 MATCH syntax. Tokens are
# implicitly AND-ed by FTS5.
.fts_query <- function(query) {
  if (is.null(query)) {
    return("")
  }
  tokens <- unlist(strsplit(as.character(query), "[^[:alnum:]]+"))
  tokens <- tokens[nzchar(tokens)]
  if (length(tokens) == 0) {
    return("")
  }
  paste0('"', tokens, '"', collapse = " ")
}

#' Search papers in the database
#'
#' Runs a full-text search over paper titles, abstracts and authors using the
#' SQLite FTS5 index, ranked by relevance (bm25). An empty or whitespace-only
#' query returns the most recently ingested papers via [list_all()].
#'
#' @param con A DBI connection from [pdfdb_connect()].
#' @param query Free-text search string.
#' @param limit Maximum number of rows to return.
#'
#' @return A data frame with columns `id`, `title`, `authors`, `year`,
#'   `journal`, `filepath` and `snippet` (a highlighted abstract excerpt).
#' @export
search_papers <- function(con, query, limit = 100) {
  match_expr <- .fts_query(query)
  if (!nzchar(match_expr)) {
    return(list_all(con, limit))
  }
  sql <- paste(
    "SELECT p.id, p.title, p.authors, p.year, p.journal, p.filepath,",
    "       snippet(papers_fts, 1, '[', ']', ' \u2026 ', 12) AS snippet",
    "FROM papers_fts f JOIN papers p ON p.id = f.rowid",
    "WHERE papers_fts MATCH ?",
    "ORDER BY bm25(papers_fts) LIMIT ?"
  )
  DBI::dbGetQuery(con, sql, params = list(match_expr, limit))
}

#' List the most recently ingested papers
#'
#' Returns papers ordered by ingestion time, used as the default browse view
#' when no search query is supplied.
#'
#' @param con A DBI connection from [pdfdb_connect()].
#' @param limit Maximum number of rows to return.
#'
#' @return A data frame with the same columns as [search_papers()].
#' @export
list_all <- function(con, limit = 100) {
  sql <- paste(
    "SELECT id, title, authors, year, journal, filepath,",
    "       substr(abstract, 1, 300) AS snippet",
    "FROM papers",
    "ORDER BY ingested_at DESC, id DESC LIMIT ?"
  )
  DBI::dbGetQuery(con, sql, params = list(limit))
}
