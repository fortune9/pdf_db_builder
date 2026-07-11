# Build the OS-appropriate command + args to open a file with the default
# viewer. Returned as data (no side effect) so the mapping is unit-testable.
# `os` and `sysname` are parameters so tests can exercise every branch.
.open_command <- function(path,
                          os = .Platform$OS.type,
                          sysname = Sys.info()[["sysname"]]) {
  if (identical(os, "windows")) {
    list(command = "cmd", args = c("/c", "start", "\"\"", shQuote(path)))
  } else if (identical(sysname, "Darwin")) {
    list(command = "open", args = shQuote(path))
  } else {
    list(command = "xdg-open", args = shQuote(path))
  }
}

# Internal system2 wrapper (isolated so tests can mock it).
.run_open <- function(command, args) {
  system2(command, args = args, wait = FALSE)
}

#' Open a PDF with the operating system's default viewer
#'
#' Opens the file at `path` using the platform default application
#' (`open` on macOS, `xdg-open` on Linux, `start` on Windows).
#'
#' @param path Path to the PDF file.
#'
#' @return Invisibly `TRUE` on success; errors if the file does not exist.
#' @export
#'
#' @examples
#' \dontrun{
#' open_pdf("/path/to/paper.pdf")
#' }
open_pdf <- function(path) {
  if (!file.exists(path)) {
    stop("PDF not found: ", path, call. = FALSE)
  }
  cmd <- .open_command(normalizePath(path))
  .run_open(cmd$command, cmd$args)
  invisible(TRUE)
}
