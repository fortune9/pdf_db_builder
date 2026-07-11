# Internal shiny::runApp wrapper (isolated so tests can mock it).
.run_shiny <- function(app_dir, ...) {
  shiny::runApp(app_dir, ...)
}

#' Launch the paper search Shiny app
#'
#' Starts a Shiny application for searching the paper database, previewing
#' abstracts, and opening the underlying PDF in the system viewer. The database
#' path is passed to the app via an R option and an environment variable so the
#' app can also be launched directly during development.
#'
#' @param db_path Path to the SQLite database built by [build_database()].
#' @param ... Additional arguments forwarded to [shiny::runApp()].
#'
#' @return The value returned by [shiny::runApp()] (invisibly).
#' @export
#' @importFrom DT renderDT
#' @importFrom shiny runApp
#'
#' @examples
#' \dontrun{
#' run_app("papers.db")
#' }
run_app <- function(db_path, ...) {
  if (!file.exists(db_path)) {
    stop("Database not found: ", db_path, call. = FALSE)
  }
  resolved <- normalizePath(db_path)

  old_opt <- options(pdf.db.builder.db = resolved)
  old_env <- Sys.getenv("PDF_DB_BUILDER_DB", unset = NA)
  Sys.setenv(PDF_DB_BUILDER_DB = resolved)
  on.exit({
    options(old_opt)
    if (is.na(old_env)) Sys.unsetenv("PDF_DB_BUILDER_DB") else Sys.setenv(PDF_DB_BUILDER_DB = old_env)
  }, add = TRUE)

  app_dir <- system.file("shiny", package = "pdf.db.builder")
  if (!nzchar(app_dir)) {
    stop("Shiny app directory not found in package.", call. = FALSE)
  }
  invisible(.run_shiny(app_dir, ...))
}
