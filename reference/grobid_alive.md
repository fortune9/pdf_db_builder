# Check whether a GROBID server is reachable

Calls the GROBID `/api/isalive` endpoint and reports whether it responds
affirmatively. Useful for failing early with a clear message before a
long ingestion run.

## Usage

``` r
grobid_alive(grobid_url = "http://localhost:8070")
```

## Arguments

- grobid_url:

  Base URL of the GROBID server.

## Value

`TRUE` if the server reports it is alive, otherwise `FALSE`.

## Examples

``` r
if (FALSE) { # \dontrun{
grobid_alive("http://localhost:8070")
} # }
```
