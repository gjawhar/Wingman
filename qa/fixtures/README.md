# Test fixtures (never shipped)

`FlightCount-4.0.0/` is Flight Count 4.0.0 exactly as released: built from tag
`flightcount-v4.0.0` (b5b6156) of github.com/gjawhar/FlightCount with
`python3 tools/build.py flightcount`. It is the other side of the FlightCountData contract
(`FLIGHTCOUNTDATA_SPEC.md`). Wingman's compatibility tests run it beside this repo's
Wingman build on one card: `qa/contract/run.py` (the counter cores on a fake card, the
mirror of FlightCount's `harness/fc_family.lua`) and `qa/sim/run_sim_fc.sh` with
`FC_SRC=qa/fixtures/FlightCount-4.0.0 WM_SRC=dist/Wingman` (both apps on real firmware).
Do not edit these files; replace the folder only when a new Flight Count release changes
the data.
