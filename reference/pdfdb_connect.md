# Connect to a pdf.db.builder SQLite database

Opens a connection to the SQLite database produced by the Python
ingestion step (see [`build_database()`](build_database.md)). The caller
is responsible for disconnecting with
[`DBI::dbDisconnect()`](https://dbi.r-dbi.org/reference/dbDisconnect.html).

## Usage

``` r
pdfdb_connect(db_path)
```

## Arguments

- db_path:

  Path to the SQLite database file.

## Value

A DBI connection to the SQLite database.

## Examples

``` r
if (FALSE) { # \dontrun{
con <- pdfdb_connect("papers.db")
on.exit(DBI::dbDisconnect(con))
} # }
```
