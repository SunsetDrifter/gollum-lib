# Unreleased

Security fixes:

- Prevented symlinks committed into a wiki from being followed to files outside the repository working tree, which allowed arbitrary host file reads via `Gollum::File#raw_data` and the on-disk reference path (served by the frontend's file/`?raw` routes). Symlinks that resolve inside the repo (the supported use case) continue to work.
- Prevented `Gollum::Wiki#delete_file` from escaping the repository via directory traversal (`../`), which allowed deleting arbitrary files on the host. The path is now canonicalized like other write paths.
