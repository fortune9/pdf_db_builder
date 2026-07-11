# Search papers in the database

Runs a full-text search over paper titles, abstracts and authors using
the SQLite FTS5 index, ranked by relevance (bm25). An empty or
whitespace-only query returns the most recently ingested papers via
[`list_all()`](list_all.md).

## Usage

``` r
search_papers(con, query, limit = 100)
```

## Arguments

- con:

  A DBI connection from [`pdfdb_connect()`](pdfdb_connect.md).

- query:

  Free-text search string.

- limit:

  Maximum number of rows to return.

## Value

A data frame with columns `id`, `title`, `authors`, `year`, `journal`,
`filepath` and `snippet` (a highlighted abstract excerpt).
