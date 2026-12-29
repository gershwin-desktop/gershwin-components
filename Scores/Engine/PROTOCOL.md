# score-engine protocol, version 1

The engine reads one command per line on standard input and answers on
standard output. Text is UTF-8. It knows nothing about the program that runs
it, and a client needs none of its headers or code.

## Commands

    open <path>     load a score (.mscz or .mscx); the path is the rest of the line
    page <n>        send page n, counted from 0
    quit            exit (closing standard input does the same)

## Answers

    score <pages>               after open
    error <message>             a command failed
    page <n> <width> <height>   start of a page; size in points (1/72 inch)
    fill <r> <g> <b> <a> <evenodd|winding> <path>
    stroke <r> <g> <b> <a> <width> <flat|square|round> <miter|bevel|round> <n> <dash>*n <path>
    end                         end of the page

Colours are 0 to 255. Coordinates are in points, origin top left, y down.
A path is a list of `M x y`, `L x y`, `C x1 y1 x2 y2 x y` and `Z`.
Dash lengths are in multiples of the line width. Glyphs and text arrive as
filled paths, so a client needs no music fonts.
