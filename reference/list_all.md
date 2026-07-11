# List the most recently ingested papers

Returns papers ordered by ingestion time, used as the default browse
view when no search query is supplied.

## Usage

``` r
list_all(con, limit = 100)
```

## Arguments

- con:

  A DBI connection from [`pdfdb_connect()`](pdfdb_connect.md).

- limit:

  Maximum number of rows to return.

## Value

A data frame with the same columns as
[`search_papers()`](search_papers.md).
