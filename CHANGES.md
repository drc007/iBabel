# Changes in iBabel 6.2.2 (December 2026)

- **Filter files in `Filters/`:** a PAINS list (539 patterns) and the Dundee unwanted-functionality
  list (102 patterns) come with the source, ready for Add filter annotation and Multi-substructure
  search.
- **A pattern Open Babel cannot read is now named, not silently ignored:** one damaged SMARTS used
  to make the screen it was combined into match nothing, so a whole filter list could quietly find
  no hits at all. Unreadable patterns are left out of the search and reported in the log and the
  summary, and a file in which none of them reads is an error. This also covers patterns in two
  parts, such as `OO.CC`, which Open Babel's own `-s` will not take.
- **Filter and pattern files are read as they come:** a file whose header names its second column
  as the SMARTS, the way a PAINS list is written (`Description`, then `SMARTS`), is read that way
  round, and lines beginning with `#` are treated as comments rather than patterns.

# Changes in iBabel 6.2.1 (December 2026)

- **Saved hits are named after what is written:** when the output path has no extension, the Search
  tab adds the one for the format it will write — the chosen output format, `.txt` for names only,
  or the searched file's own extension for the two multi-structure searches, which copy each hit's
  record as it stands. The format popup is replaced by a note for those searches, since their hits
  always keep the searched file's format.
- **Use index…** in the Search tab chooses an existing fastsearch `.fs` index to search, instead of
  building one or typing its path.

# Changes in iBabel 6.2 (December 2026)

- **Multi-structure similarity search** (Search ▸ Multi-structure similarity): searches with every
  molecule of a query file (SD, SMILES or CSV) at once. Each molecule that reaches the Tanimoto
  threshold is listed and saved once, with the name of the query it matched best, that score, how
  many queries it matched, and the full list of names and scores. An optional “Max per query” keeps
  only the best N hits of each query. iBabel reads the fingerprints from the fastsearch index and
  compares them itself on all cores: 100 queries against 150,000 molecules take about a tenth of a
  second once the index is built; 4.8 million take about two. A molecule whose score is exactly the
  threshold counts as a hit, where Open Babel's own `-at` search drops it.
- **Multi-substructure search** (Search ▸ Multi-substructure): searches with every pattern of a
  query file at once — a tab- or comma-separated list of a SMARTS and its description, or a
  structure file whose molecules are the queries. Every molecule containing any of the patterns is
  listed and saved once, with the descriptions of the patterns it contains as `Matched_substructures`
  (comma separated), the patterns themselves as `Matching_SMARTS`, and how many matched as
  `Substructures_matched`. The patterns are combined into one recursive SMARTS, so the database is
  parsed once rather than once per pattern, and the records are matched in parallel batches: 25
  reactive-group patterns over 149,396 molecules take 26 seconds, against about 11 minutes for 25
  `obabel` runs; the same 25 patterns over the 4.8 million molecules of a 13.8 GB supplier catalogue
  take 8.5 minutes and find 87,380 molecules. No index is needed.
- **Add filter annotation** (Tools ▸ Utilities): marks every record of a file with the filters it
  matches. Give it a list of SMARTS patterns and their descriptions — an unwanted-substructure or
  reactive-group filter file, say — and each record is written out with a new field (default
  `Filter_matches`) holding the descriptions of the patterns it contains, comma separated, empty
  where nothing matched. Nothing is removed and nothing else is changed. A list of 1,790 filters is
  packed into 43 combined screens, so the file is parsed 43 times rather than 1,790 times, and the
  patterns a molecule actually contains are found by splitting the matched screen eight ways at a
  time. 149,396 molecules against those 1,790 filters take about ten
  minutes on a 24-core Mac (218 s screening, 374 s identifying, 0.7 s writing); 125,034 of them
  matched at least one filter. The same 1,790 filters over the 4.8 million molecules of a 13.8 GB
  supplier catalogue take 4 h 46 m (7,683 s screening, 9,457 s identifying, 174 s writing) and write
  all 4,824,879 records back out, 2,719,154 of them matching at least one filter.
- **ECFP2 is now the default fingerprint** for similarity searching; substructure searches still
  start with FP2, and the fingerprint follows the search type until you pick one yourself.

# Changes in iBabel 6.1.1 (December 2026)

- **Windows files:** SD and SMILES files with CRLF line ends now give the same results as other
  files, written with their own line ends. Before, Duplicate check missed every duplicate and wrote a
  corrupted file, Random selection selected nothing, Validate and standardise rejected every record,
  Strip salts mixed line ends, the Viewer's filter stopped after the first record of a SMILES file
  and its export added stray blank lines. (Swift treats CRLF as one character, not equal to a
  newline; records are now read and written through `RecordText`.)
- **Accented characters and µ:** Latin-1 files keep their encoding in the output of those tools, SD
  field rename and Viewer export, and display correctly in the Viewer and results. Unchanged records are copied byte for byte.
- **Duplicate check** warns when records have no InChIKey and so could not be checked, instead of
  reporting “No duplicates found”.
- **Split file** asks before replacing existing files, and blank lines at the end of a file no longer
  make an extra piece.
- **SD field names containing “>”**, such as `IC50 (>10 uM)`, are listed in full and can be used in
  Random selection and Duplicate check.
- **Seeker and Tools:** results no longer push the top of the page out of the window; tables and
  logs shrink to fit.
- **Seeker and Tools:** messages and results stay with the page they came from. Changing the Seeker
  source stops a search still running for the last one; a tool left running carries on.

# Changes in iBabel 6.1 (December 2026)

- **Viewer:** opening an SD file offers its data fields as a checkbox list; the ticked ones become
  table columns, which can be dragged into any order and sorted (numerically where the values are
  numbers, with or without a unit). 150 k records with 10 fields: loaded, listed and 5 fields
  imported in 3.4 s. The table is now an NSTableView.
- **Tools, File utilities:** SD field rename. A dialog lists every data field with a new name to
  fill in; the result is saved as `<input>_updated`, with only the field names changed (every
  other byte is copied). 150 k records (290 MB) in about 1 s.
- **Seeker:** the copies of a PDB ligand are always listed by chain, then residue number.

# Changes in iBabel 6.0 (2026)

- Minimum macOS 13; project settings updated for Xcode 26; `@main`; git repository added.
- All external commands now run through one async `ProcessRunner` with argument arrays.
  Quoting bugs with SMILES, SMARTS and paths are gone, the UI no longer freezes during
  long jobs, stderr and exit status are shown, and jobs can be cancelled.
- UI rebuilt in SwiftUI inside the existing window and tab bar; 17 duplicated tool view
  controllers removed.
- Tested against Open Babel 3.2.1 (conda-forge). The conformer tool defaults to a force-field
  method because the genetic algorithm aborts in 3.2.1.
- **Convert:** format list updated to Open Babel 3.2 (adds `wln`, `cjson`, `ket`, `mae`/`maegz`, `xtc`; fixes
  typos); per-format options read from `obabel -H`; new Titles & properties and Structure
  processing option groups; `--gen3d` speed; extra hydrogen modes; fixed options sticking
  after being unticked and output extensions in dotted folders; fast native Count and List fields.
- **Search:** fingerprint choice, per-fingerprint fastsearch indexes, names-only results,
  results table with depictions, Ketcher editor with a Swift bridge (in a sheet that opens only
  while drawing), Browse file to list the whole file before searching; fixed the similarity
  threshold never reaching obabel.
- **Tools:** rebuilt on current obabel operations with correct flags; force fields listed
  from obabel; result tables (energies, properties, spectrophore ranking); 3D preview;
  native count/head/fields/split (3–60× faster than wc/grep on an 8 GB SD file).
  Random selection: N molecules at random, optionally within an MW and logP range, using
  the file's own fields when present (MW, MolWt, cLogP, XLogP…) or values calculated by
  Open Babel, which are added to the output. It visits records in a seeded random order, so
  values are only calculated for the records checked (1,000 from ChEMBL 37's 2.9 M in about
  2 s). It shows the estimated time left with Cancel, and asks before runs over 10 minutes.
  The output is named with the sample size (`file_random_100.sdf`).
  Duplicate check: InChIKeys from the file's own field or calculated by Open Babel in parallel
  batches; every record gets a `duplicate` field (no/first/yes) and repeats get
  `duplicate_of`; match on the full key or the connectivity block; optionally delete repeats,
  keeping the first. 149 k records in 15 s (`obabel --unique` options: 61–82 s); ChEMBL 37
  (2.9 M records) in 6.5 min (`obabel --unique` options: 23–28 min), finding exactly the 1,000
  copies added to it. A hash table beats
  sorting the keys (9.0 vs 10.8 ms; matching is under 0.1% of the run).
  Strip salts and solvents: writes each record's parent molecule as in the ChEMBL Structure
  Pipeline. Fragments on the salt list are removed unless nothing would be left, then the same
  for solvents, then the parent is neutralised (Open Babel `--neutralize`, skipped when it
  would leave a net charge). Matches are exact whole fragments (InChI ignoring charge,
  protonation and stereo), never substructures. Optional `removed`/`parent_status` fields.
  The lists ship in the app and are copied to ~/Library/Application Support/iBabel for
  editing (Edit…, Show in Finder, Restore Defaults). Fragments are found and removed natively;
  only candidate fragments and neutralisable records go to Open Babel, so ChEMBL 37 takes
  about 95 s (`obabel -r`, which just keeps the largest fragment: 22 min).
  Validate and standardise: the ChEMBL Structure Pipeline (successor to MolVS) without RDKit.
  ChEMBL checker penalties, plus the MolVS messages (salts and solvents present, net charge,
  isotopes), with InChI valence and stereo checks from Open Babel. Records at or above a
  chosen penalty go to a separate rejects file. Standardising removes S-groups, kekulises,
  removes hydrogens, breaks alkali metal bonds, applies the 12 ChEMBL normalisation rules,
  uncharges as RDKit's Uncharger does, flattens tartrate stereo and straightens triple bonds.
  An optional parent step removes isotopes, solvents and salts. Each rule is a graph
  operation on the connection table, so unchanged records are written byte for byte.
  ChEMBL 37: 7–10 min, 155 records changed, 183 rejected; re-runs are identical.
- **Viewer:** record count updates after filter, remove and delete; native record index
  for SD/SMILES; 2D/3D; property and SMARTS filters; export; PubChem name lists; Ketcher editing, whose default action copies the drawing to the SMARTS filter (explicit H removed) rather than editing the record.
- **Seeker:** UniChem v1 API, CIR, new ChEMBL source, RCSB Search API v2 and Data API, in-app 3D.
  PDB entries also show their ligands in 2D and a 3D close-up of each binding site (residues
  within 4 Å, polar contacts), with a choice of ligand and copy.
- JSME replaced by Ketcher 3.21.0; 3Dmol.js updated to 3.0.0.
- Unit, integration and live-service tests (33).
