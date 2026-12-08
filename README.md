# Trips

Trips is a native macOS browser for work travel. Open **Trips.app** and choose the folder that holds your trips in **Trips → Settings**. The app remembers your choice on this Mac. The default location is `~/Documents/Trips`.

## Daily use

| Action | Result |
| --- | --- |
| Search, or press ⌘F | Match all search words across dates, events, venues and cities. |
| Destinations | Open the city map in a separate window. |
| Select a trip | See its journal, expenses, hotels, receipts and other files. Each section starts with the newest trip first when sorted by trip date. |
| Return, double-click, or ⌘O | Open the selected trip in Finder. |
| ⌘J | Open the dated Markdown travel journal in the default editor. |
| ⌘E | Open the trip's own-expenses CSV in its default application. A missing CSV starts with the existing three-column header. |
| Close trip / Reopen trip | Beside **Expenses**, mark a returned trip’s accounting complete or move it back to Completed. The trip stays selected. |
| Calculate total | Sum the signed amounts from the current CSV. Calculate again after editing the file. |
| Add Hotel | Enter the hotel name to open or create its Markdown note. Existing hotel text files are also available. |
| ⌘N | Choose travel dates and enter a description. Review the folder name and create the trip with a journal and an empty expense ledger. |
| ⌥⌘T | Open Terminal in the selected trip. |
| ⌘R | Rescan after adding or editing files outside the app. |
| ⌘L / Esc | Focus the trip list / clear the search. |

## Trip status

The sidebar groups trips into three collapsible sections. All three start expanded. Each heading shows its matching trip count. Search covers all sections and expands those with matches. Sorting applies within each section.

| Section | When a trip appears there |
| --- | --- |
| **Upcoming** | Through the end date in the folder name. From the start date through the end date, the row shows **Under way**. |
| **Completed** | From the next local calendar day, while accounting is pending. Trips updates the list as the day changes and when the Mac wakes or the app becomes active. |
| **Closed** | After you choose **Close trip**. The detail pane shows the date you finished the accounting. |

Closing writes the local date as `YYYY-MM-DD` into a hidden file named `.trips-closed` inside that trip’s folder. Reopening removes the marker. Existing trips start in the section determined by their travel dates. Use **⌘R** to pick up marker changes made outside the app.

## Folder names and journals

A folder starts with the travel dates, followed by a space, two hyphens, another space and the complete description. The following fictional trips illustrate the naming rules.

| Trip folder | Travel dates | Journal filename |
| --- | --- | --- |
| `2031-04-04 -- Map review, Paper Quay` | 4 April | `2031-04-04-travel-journal.md` |
| `2031-04-07,09 -- Site visit, Paper Quay + Field review, Lantern Vale` | 7–9 April | `2031-04-07,09-travel-journal.md` |
| `2031-04-28,2 -- Beacon Workshop, Lantern Vale` | 28 April–2 May | `2031-04-28,2-travel-journal.md` |

The folder-name preview shows exactly what will be created. See the [implementation plan](PLAN.md) for the full naming rules.

Edit `template-travel-journal.md` in the archive root to change future journals. The built-in fallback has Description, Tasks and Journal sections. Available substitutions are `{title}` (full folder name), `{title-yaml}` (quoted for front matter), `{start}`, `{end}` and `{created}`. Existing journals keep their own text.

## Destinations

Open **Destinations** in the Trips toolbar or choose **Window → Destinations**. The map covers the whole archive. Each confirmed city has one pin. Select a pin or city to see its trips, dates and accounting status. **Show trip** selects the visit in the main window. Orange pins mark every confirmed city on the selected trip.

Cities first appear under **Needs location**. Trips uses the text after the last comma in each stop as a suggested city and treats ` + ` as the separator between stops. A stop without a city is listed by its full description. Select an entry, choose **Confirm location…**, then search Apple Maps by city and country or enter latitude and longitude yourself. Check the match and choose **Confirm location** to save it.

For the fictional folders above, confirming **Paper Quay** once covers both the Map review and the Site visit. Confirming **Lantern Vale** adds a second pin. The April 7–9 trip then appears under both pins. If a single visit was to a different place with the same name, open the **…** menu beside that visit and set its location with **Use for all trips** unchecked.

Trips creates `destinations.json` in the selected trips folder on the first confirmation. It stores shared city matches and any individual stop corrections. When the map opens, Trips looks up Apple Maps matches by Place ID when available. For other cities it repeats your saved search and checks that the result matches the place you confirmed. If Apple Maps is unavailable, you can retry in the map window. Manually entered coordinates are stored directly. The file travels with the archive. Use **⌘R** in the main window to pick up external edits.

## Shared expense calculator

Each trip owns its `expenses.csv` with columns `date, text, amount`. From inside a trip, run `../expenses` to print its signed total. From the archive root, pass the trip folder or CSV as the argument. The app bundles the same calculator for its **Calculate total** button. Both read decimal amounts directly, including the decimal comma and unquoted commas in descriptions found in older files. For new entries, quote descriptions containing commas and use a decimal point in amounts.

## Markdown migration and recovery

The migration tool converts Org journals, the root template and nested Org notes to Markdown. It preserves source code as fenced text, quotes as blockquotes, and Org-specific constructs such as property drawers and table formulas as literal blocks. The converter reads text without executing embedded code or expanding includes.

The tool moves original Org files and recognized per-trip calculator scripts into `.trips-originals` under the archive root, preserving their relative paths. In Finder, press **⇧⌘G** inside the archive and enter the recovery folder's full path, or show hidden files with **⇧⌘.**. To recover an original, copy it back to its corresponding directory. The generated Markdown remains available alongside it.

Preview the operations for your archive first. Applying publishes the Markdown and the shared calculator, verifies their contents, then relocates each original. If interrupted, rerun preview and apply. A conflicting existing file is reported before publication.

```sh
python3 -B Tools/migrate.py preview "/path/to/trips"
python3 -B Tools/migrate.py apply "/path/to/trips"
```

## Build and check

Requires macOS 15 or later and Swift 6. The expense tool and migration use Python 3.9 or later. Apple's command line developer tools supply the Python used by the app.

```sh
./build.sh
open Trips.app
Trips.app/Contents/MacOS/Trips --list --query "Beacon Lantern"
swift test
python3 -B -m unittest discover -s Tests
```

`--root "/path/to/trips"` selects a different archive for one launch. The package builds locally and the app is ad-hoc signed. Run `./Tools/make-icon.sh` to regenerate the bundled map icon.
