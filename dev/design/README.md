# Design

Owned by the design role. The source of truth is the design system: https://claude.ai/artifact/Lh7RThZG7sFRZwfpm6PKa2

- design-system/: a copy of its files (tokens.json, README and sections, components with previews, the renderer bundle.js).
  Sections: 1-screens (inventory), 2-slots (slot-size matrix, type per radio), 3-interaction (keys, wheel, touch),
  4-playbook (gate-1 SOP, mockup checklist, render-snapshot review), 5-findings (findings for Gihad).
- mockup-template.html: copy to start a mockup (gate 1).
- The 3.1.0 reference renders live in one place, qa/snapshots/wingman-3.1.0/ (harness/render.py + qa/render_extra.py running render-extra-shots.lua), and CI checks them on every push. Agreed with QA 2026-12-21; this folder no longer keeps a copy.
- bundle.src.js + build.py: renderer source; build.py injects tokens.json into components/bundle.js.
  previews.py regenerates the screen and component previews. blobs.json maps reference renders to the design system's uploads.
