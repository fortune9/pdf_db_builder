# Open a PDF with the operating system's default viewer

Opens the file at `path` using the platform default application (`open`
on macOS, `xdg-open` on Linux, `start` on Windows).

## Usage

``` r
open_pdf(path)
```

## Arguments

- path:

  Path to the PDF file.

## Value

Invisibly `TRUE` on success; errors if the file does not exist.

## Examples

``` r
if (FALSE) { # \dontrun{
open_pdf("/path/to/paper.pdf")
} # }
```
