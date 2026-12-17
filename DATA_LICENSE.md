# Dictionary data license

The source code in this repository is MIT-licensed (see `LICENSE`).

The dictionary is **not** part of the repository. Release packages include a `dict.sqlite`
built by CI, and `scripts/fetch-dict.sh` / `fetch-dict.ps1` build the same file on your machine, from:

- **Wiktionary** (https://en.wiktionary.org), by its contributors,
- as extracted by **wiktextract / kaikki.org** (https://kaikki.org),

licensed under **Creative Commons Attribution-ShareAlike 4.0**
(https://creativecommons.org/licenses/by-sa/4.0/) and the GNU Free Documentation License.

The `dict.sqlite` in a release is a derivative of that data (reformatted and filtered by
`importer/build_dict.py`; the `meta` table records the SHA-256 of the dump it came from) and is
shared under CC BY-SA 4.0. If you redistribute it, keep this attribution and the same license.
The license of the data does not extend to the app's code, which stays MIT.
