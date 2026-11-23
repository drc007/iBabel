# Counting molecules in large files: shell tools vs native Swift

Test file: `chembl_37.sdf` — 8.0 GB, 215,898,810 lines, 2,897,819 records.
Machine: Apple M2 Ultra, 24 cores, 192 GB RAM; file in the page cache (warm); 3 runs each, typical run shown.

| Method | What it counts | Wall time | CPU (user+sys) | Peak memory |
|---|---|---|---|---|
| Old code: `bash -c "wc -l …"` via `shell()` | lines | 7.4 s | 7.4 s | 7 MB |
| `wc -l` via ProcessRunner (no bash) | lines | 7.4 s | 7.3 s | 7 MB |
| Old code: `bash -c "grep -c '$$$$' …"` | records | 11.4 s | 11.2 s | 7 MB |
| `grep -c` via ProcessRunner | records | 11.7 s | 11.6 s | 7 MB |
| **Swift FileScanner, 1 thread** | lines **and** records, one pass | **2.2 s** | 2.2 s | 15 MB |
| **Swift FileScanner, 24 threads** | lines and records | **0.18 s** | 3.5 s | 200 MB (8 MB buffer/thread) |
| Convert tab "Count": `obabel -onul` | molecules (full parse) | 554 s | 553 s | 31 MB |
| SD tag listing, old `StreamingFileReader` | field names | 390 s | 390 s | **8.0 GB** |
| SD tag listing, Swift `FileScanner.sdTags` | field names | 2.3 s | 2.3 s | 15 MB |

All methods agreed on the counts. Removing `bash -c` makes no measurable difference;
the native scanner is 3–5× faster single-threaded and ~60× faster multi-threaded.

Decision: the Unix-tools counts, the Convert tab's Count button (for SD and line-based
files) and "List fields" use `FileScanner`. The app uses up to 8 threads with 4 MB buffers
(~32 MB), which still counts this file in well under a second. Other formats still fall
back to `obabel -onul`, since only a full parse can count them.
