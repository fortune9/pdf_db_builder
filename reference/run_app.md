# Launch the paper search Shiny app

Starts a Shiny application for searching the paper database, previewing
abstracts, and opening the underlying PDF in the system viewer. The
database path is passed to the app via an R option and an environment
variable so the app can also be launched directly during development.

## Usage

``` r
run_app(db_path, ...)
```

## Arguments

- db_path:

  Path to the SQLite database built by
  [`build_database()`](build_database.md).

- ...:

  Additional arguments forwarded to
  [`shiny::runApp()`](https://rdrr.io/pkg/shiny/man/runApp.html).

## Value

The value returned by
[`shiny::runApp()`](https://rdrr.io/pkg/shiny/man/runApp.html)
(invisibly).

## Examples

``` r
if (FALSE) { # \dontrun{
run_app("papers.db")
} # }
```
