# Outside checks

Used only on GitHub, never shipped. Exported files are judged by programs that share no code with this package.

- `Schema` opens each file with Microsoft's Open XML SDK (MIT licence) and runs its validator, which knows the schema of the format and the rules Word applies beyond it.
- `compare.py` has LibreOffice read each file and checks that every paragraph is there, in order, and every footnote.
