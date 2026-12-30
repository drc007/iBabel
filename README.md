# iBabel 6

A macOS GUI for [Open Babel](https://openbabel.org) — file conversion, searching, tools,
a molecule viewer and online look-ups (PubChem, CIR, ChEMBL, UniChem, RCSB PDB).

**New in 6.2:** multi-structure similarity and multi-substructure searches — search with every
molecule of an SD, SMILES or CSV file, or every SMARTS pattern of a list, at once, with the matching
query names and scores, or the matched pattern descriptions, added to the results — and a filter
annotation tool that marks every record of a file with the filters it contains.

**New in 6.2.2:** ready-made PAINS and Dundee filter lists in `Filters/`, filter files read
whichever way round their columns are written, and a SMARTS pattern Open Babel cannot read is
named instead of quietly matching nothing.

**New in 6.2.1:** a saved hits file is named after the format it is written in, and an existing
fastsearch index can be chosen to search instead of building one.

See the [full guide](https://drc007.github.io/iBabel/), [CHANGES.md](CHANGES.md) and the
[PDF manual](docs/iBabel-6.2.2.pdf).

## Download

The built app is on the [latest release page](https://github.com/drc007/iBabel/releases/latest),
under **Assets**, as `iBabel-<version>.zip`. That link always points at the newest release, and
[this one](https://github.com/drc007/iBabel/releases/latest/download/iBabel-6.2.1.zip) downloads
6.2.1 directly. Unzip it and move `iBabel.app` to your Applications folder, replacing any older
copy. The app is signed and notarised by Apple, so it opens without a Gatekeeper warning.

Releases are not in the file list above — that shows only what is committed to `main`. On the
repository's front page they are in the **Releases** panel of the right-hand sidebar, below About;
in a narrow window that sidebar moves below the README.

## Requirements

- macOS 13 Ventura or later; Xcode 16+ to build (tested with Xcode 26.3).
- Open Babel 3.x command-line tools (tested with 3.2.1). `conda install -c conda-forge openbabel=3.2.1` or
  `brew install open-babel`. iBabel finds `obabel` in conda, Homebrew and `/usr/local`
  automatically; otherwise set the path in **iBabel ▸ Settings**.

## Tabs

| Tab | What it does |
|---|---|
| **Convert** | Any obabel conversion. Formats come from the Open Babel 3 format list (alphabetical, with descriptions, including 3.2's new `cjson` and `ket`); per-format read/write options are read live from `obabel -H<format>`. Options are grouped as General, Titles & properties, and Structure processing. The exact command line is shown and can be edited and re-run. |
| **Search** | Substructure, exact and similarity searches, with a choice of fingerprint (ECFP2 by default for similarity, FP2 for substructure; FP3, FP4, MACCS and ECFP0–10 also available). **Multi-structure similarity** searches with every molecule of a query file (SD, SMILES or CSV) at once, natively and on all cores, writing each hit once with the query it matched best, that score, and every match it made (see the timings below). **Multi-substructure** does the same with a file of SMARTS patterns and their descriptions, writing each hit once with the descriptions of every pattern it contains. Fastsearch indexes are built per fingerprint (`<file>.<FP>.fs`) and reused. *Names only* returns just the molecule names. Queries can be drawn in **Ketcher**, which opens in a sheet only while drawing. *Browse file* lists the whole file (up to 100,000 records) in the results table before a search. |
| **Tools** | obabel operations replacing the old standalone programs: `--gen3d`, `--conformer`, `--confab`, `--minimize`, `--energy`, `--align`. Also obprop, obrms, obrotate, obspectrophore (with similarity ranking), obsym, obtautomer, obthermo and obprobe, plus fast native file utilities (count, head, list and rename SD fields, split) and random selection of N molecules, optionally within an MW and logP range (file fields or values calculated by Open Babel), with an estimated time left and Cancel, and duplicate checking by InChIKey (from a field or calculated in parallel), marking each record and optionally removing repeats, and stripping salts and solvents to the parent molecule (ChEMBL Structure Pipeline lists, exact whole-fragment matches, then neutralising; the lists are editable files in ~/Library/Application Support/iBabel), and validating and standardising structures as the ChEMBL Structure Pipeline (MolVS's successor) does: penalty scores, a rejects file, the ChEMBL normalisation and uncharging rules and an optional parent, written natively without RDKit, and adding a filter annotation: every record is written out with a field naming the SMARTS filters it matches (descriptions from the filter file, comma separated, empty where nothing matched). |
| **Viewer** | Browse records with a live count (“Showing N of M records”) that updates after filter and remove. 2D/3D display, SMARTS and property filters, SD data fields as movable, sortable columns, export, and editing in Ketcher. |
| **Seeker** | PubChem, CIR, ChEMBL, UniChem (v1 API) and RCSB PDB (Search API v2 + Data API), with an in-app 3D viewer, plus 2D ligands and binding-site close-ups for PDB entries. |

## Filter files

The `Filters/` directory holds tab-separated SMARTS filter files ready for **Add filter annotation**
(Tools ▸ Utilities), which writes every record of a file out again with a field naming the filters
it matches, and for **Multi-substructure search** (Search tab), which keeps only the records that
match. Point either one at a file from this directory, or at one of your own.

| File | What it holds |
|---|---|
| [`Filters/PAINSfilter.txt`](Filters/PAINSfilter.txt) | 539 pan-assay interference patterns: the Baell and Holloway PAINS A, B and C sets, with additions from [Brenke *et al.*](https://doi.org/10.1177/1087057116639992) and [Schorpp *et al.*](https://dx.doi.org/10.1177/1087057113516861) |
| [`Filters/DundeeFilter.txt`](Filters/DundeeFilter.txt) | 102 unwanted functional groups — reactive, unstable or toxic — from the Dundee list of [Brenk *et al.*](https://doi.org/10.1002/cmdc.200700139) |

A filter file is one pattern per line: a SMARTS and, after a tab (or a comma), its description.
Fields may be quoted. A header row naming the columns is optional, and when it names the second
column as the SMARTS — as the PAINS list does, which is written `Description<tab>SMARTS` — the file
is read that way round. Lines beginning with `#` are comments. Descriptions are what you see in the
annotation field, so they are worth keeping short and distinct.

A pattern Open Babel cannot read is left out of the search and named in the log and the summary,
rather than quietly matching nothing — worth watching for when you add a list of your own, since
one damaged pattern used to leave a whole file looking clean. Patterns in two parts, such as
`OO.CC`, are reported the same way: Open Babel's own `-s` will not take them.

Two more lists come with the source in `examples/`:
[`SMARTSfilter.txt`](examples/SMARTSfilter.txt) (1,790 unwanted substructures and reactive groups)
and [`multiSMARTS.txt`](examples/multiSMARTS.txt) (25 reactive groups, a quicker list to start with).

## Multi-structure searches: timings

### Multi-substructure

Measured on an M-series Mac (24 cores, 192 GB) with Open Babel 3.2.1, with the 25 reactive-group
SMARTS of [examples/multiSMARTS.txt](examples/multiSMARTS.txt). No index is involved: the database
is parsed once, in parallel batches, with all the patterns combined into one recursive SMARTS, and only the molecules that pass
that screen are tested against each pattern to say which ones they contain.

| Database | Records | Patterns | Hits | Search | Write | Launch → results |
|---|---:|---:|---:|---:|---:|---:|
| ZINC sample | 149,396 | 25 | 9,261 | 26 s | <0.05 s | 29 s |
| Supplier screening catalogue | 4,824,879 | 25 | 87,380 | 8 min 31 s | 0.9 s | — |

One `obabel -s` run over the 149,396-molecule file takes 26 seconds, so searching the 25 patterns
one at a time would take about 11 minutes there, and some six hours over the 4.8 million-molecule
catalogue. The hits are identical to `obabel`'s, checked pattern by pattern on both files.

### Filter annotation (Tools)

Every record is written out with a field naming the filters it matches, using the 1,790-pattern
SMARTS filter list in [examples/SMARTSfilter.txt](examples/SMARTSfilter.txt), packed into 43
combined screens.

| File | Records | Filters | Matched | Screening | Identifying | Write |
|---|---:|---:|---:|---:|---:|---:|
| ZINC subset | 20,022 | 1,790 | 16,748 | 37 s | 65 s | 0.1 s |
| ZINC sample | 149,396 | 1,790 | 125,034 | 218 s | 374 s | 0.7 s |
| Supplier catalogue (13.8 GB) | 4,824,879 | 1,790 | 2,719,154 | 7,683 s | 9,457 s | 174 s |

Searching those 1,790 filters one at a time with `obabel` would mean 1,790 passes over the file,
about 13 hours for the 149,396-molecule file. The 4.8 million-molecule catalogue took 4 h 46 m in
all and produced a 14.0 GB annotated file with every one of its 4,824,879 records, 2,105,725 of them
carrying an empty field.

### Multi-structure similarity

Measured on the same machine, searching with the same 100 query structures each time. "Launch → results" is the whole run: starting the app, reading the
index, fingerprinting the queries, comparing and writing the hits.

| Database | Records | File | Threshold | Hits | Compare | Write | Launch → results |
|---|---:|---:|---:|---:|---:|---:|---:|
| ZINC subset | 20,000 | 76 MB | 0.6 | 160 | <0.05 s | <0.05 s | — |
| ZINC sample | 149,396 | 565 MB | 0.7 | 664 | 0.1 s | <0.05 s | 3.3 s |
| ZINC sample | 149,396 | 565 MB | 0.5 | 10,032 | 0.1 s | 0.3 s | — |
| ZINC sample, max 3 per query | 149,396 | 565 MB | 0.5 | 300 | 0.1 s | <0.05 s | — |
| SMILES file | 5,000 | 1 MB | 0.6 | 42 | <0.05 s | <0.05 s | — |
| Supplier screening catalogue | 4,824,879 | 13.8 GB | 0.7 | 1,872 | 2.1 s | 0.1 s | 7.8 s |

The threshold hardly changes the comparison time; it only changes how many hits are written.

A fastsearch index is built once per file and fingerprint and reused until the file changes:

| Database | Records | Index build | Index size | Peak memory (obabel) |
|---|---:|---:|---:|---:|
| ZINC sample | 149,396 | 31 s | 78 MB | ~0.1 GB |
| Supplier screening catalogue | 4,824,879 | 13 min 32 s | 2.5 GB | 2.5 GB |

Reading the fingerprints out of the index and comparing them in iBabel, rather than running
`obabel` once per query, is what makes a whole query file practical:

| Database | `obabel`, one query | × 100 queries | iBabel, 100 queries at once |
|---|---:|---:|---:|
| 149,396 molecules | 0.18 s | ~18 s | 0.1 s |
| 4,824,879 molecules | 0.92 s | ~92 s | 2.1 s |

Both sets of figures were taken with the index already in the file cache; the first search after a
restart also has to read the index from disk (up to a minute for a 2.5 GB index). Times are from a
Release build — the comparison loop is hundreds of times slower in a Debug build.

Every hit above the threshold is identical to Open Babel's own `-at` fastsearch, checked query by
query on both the 149,396- and the 4,824,879-molecule file. A molecule whose score is exactly the
threshold is kept by iBabel, where `-at` drops it.

## Project layout

```
iBabel/
  Core/      ProcessRunner (async Process, argument arrays — no shell), OpenBabel (tool
             discovery and queries), FormatCatalog, FileScanner, UI helpers
  Shared/    SwiftUI building blocks, Ketcher host (WKWebView + ibabel:// scheme handler),
             3D/2D molecule views, WebService/PubChem clients
  Convert/ Search/ Tools/ Viewer/ Seeker/   one SwiftUI view + view model per tab
  Web/       bundled Ketcher 3.21.0 standalone (Apache-2.0) and 3Dmol.js 3.0.0 (BSD-3)
  Debug/     DEBUG-only snapshot hook (IBABEL_SNAPSHOT_DIR) used for layout checks
iBabelTests/ unit, obabel integration and live web-service tests
docs/        site/ (web guide and what's new pages), PDF manual, benchmark-counts.md
Filters/     SMARTS filter files for Add filter annotation and Multi-substructure
             search: PAINSfilter.txt, DundeeFilter.txt, and any others you add
examples/    SMARTSfilter.txt, a 1,790-pattern unwanted-substructure list for
             Add filter annotation and Multi-substructure search, and
             multiSMARTS.txt, a 25-pattern reactive-group list (quoted SMARTS
             and CRLF line ends, both of which are read as they are)
```

The storyboard now holds only the menu, the main window and the tab bar; each tab's
content is SwiftUI (`*TabController` classes host the views).

Run the tests with:

```bash
xcodebuild -project iBabel.xcodeproj -scheme iBabel CODE_SIGN_IDENTITY=- test -only-testing:iBabelTests
```

Set `IBABEL_SKIP_NETWORK=1` to skip the live web-service tests.

## Open Babel options not (yet) in the Convert tab

From the obabel 3.x option list, these groups were left out for now:

- **Selection & ordering:** `--sort <desc>`, `--largest` / `--smallest N <desc>`,
  `--unique` with an InChI layer (`/nostereo`, `/formula`…), `-C` (combine by name).
- **Depiction & input:** `--highlight` on the Convert tab (the Viewer and Search use it),
  `--genalias`, several `-a`/`-x` format options at once (one per direction at the moment;
  the command field can be edited for more), `-:` SMILES input, `--errorlevel`.

Everything else in the obabel option list is available on the Convert tab, or on the
Tools tab for the force-field and conformer operations.

## Known Open Babel issues seen during testing (conda-forge 3.2.1)

- **The genetic-algorithm conformer search (`--conformer` without a method, obabel's
  default) aborts every time in 3.2.1 and writes nothing.** It worked in 3.1.1. The
  force-field methods (`--random`, `--weighted`, `--systematic`, `--fast`) work, so the Tools
  tab now defaults to Random and explains the crash if GA is chosen. Confab is unaffected.
- `obsym` crashed on every molecule in 3.1.x; fixed in 3.2.1. It prints the point group on
  stderr, which the Tools tab shows in the results.
- `--partialcharge gasteiger` writing SDF silently drops some charged salts
  (e.g. sodium salicylate): watch the “molecules converted” count.
- `obabel` stops reading a SMILES file at the first blank line. The Viewer works around
  this itself, but conversions of such files stop early.
- `obrotate` exits with an error when any molecule lacks the SMARTS match, though it still
  writes the others. iBabel keeps the output and logs a warning.

`mae`/`maegz` and `xtc` are listed in the 3.2 documentation but are not built into the
conda-forge package; iBabel marks them as not available in the installed obabel.

## Licence

iBabel is free software: you can redistribute it and/or modify it under the terms of the
GNU General Public License as published by the Free Software Foundation, either version 3
of the License, or (at your option) any later version. It is distributed in the hope that
it will be useful, but WITHOUT ANY WARRANTY; see [LICENSE](LICENSE) for details.

Bundled third-party code keeps its own licence:
- [Ketcher](https://github.com/epam/ketcher) 3.21.0 (`iBabel/Web/ketcher`): Apache License 2.0.
- [3Dmol.js](https://github.com/3dmol/3Dmol.js) (`iBabel/Web/3Dmol-min.js`): BSD 3-Clause, see `iBabel/Web/3Dmol-LICENSE.txt`.
- The salt and solvent lists, and the standardisation rules, come from the
  [ChEMBL Structure Pipeline](https://github.com/chembl/ChEMBL_Structure_Pipeline) (MIT).

Open Babel itself is not included: iBabel runs the `obabel` programs you have installed
(GPL v2).
