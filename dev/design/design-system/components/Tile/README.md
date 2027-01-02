# Tile

A rounded tile with a small upper-case label on top and one number centred in the space below, with an optional note line.

- Radius `radius-tile` (8), fill `tile`, padding 10. Label `xs` upper case in `sub` at y+6.
- The number tries its size list, largest first: Today `{xxl, xl, lb}` drawn bold (twice, 1 px apart) in `acc` when above 0, else `text`; other tiles `{lb, b, std}`.
- Note (`xs`, `sub`) at the bottom, for example "incl. 250 earlier".
- Unreadable log: `--`, never 0.
- Used by: counter page (four tiles), wide and half slots (Today).
