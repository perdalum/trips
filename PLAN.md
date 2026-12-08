# Trips implementation plan

| Step | App behavior | Acceptance check |
| --- | --- | --- |
| 1. Identify trips | Provide multiword search, keyboard navigation, Finder, Terminal and folder settings. Identify trips by the dates in their folder names. | In a sample archive, single-day, multi-stop and cross-month trips all appear. |
| 2. Manage trip files | Give each trip a journal, an own-expenses CSV, hotel notes and a list of other files. Add a date-based New Trip form. Use the root Markdown journal template. | A new trip in a temporary archive has the expected folder name, dated journal and CSV. Multiple hotels and old hotel text notes can be opened. |
| 3. Migrate the archive | Convert journals, the template and additional Org notes recursively, preserve metadata, and keep byte-identical originals in a recovery folder. | Preview all destinations, reject conflicts, check the results, then repeat the operation to confirm it has no more work. |
| 4. Consolidate expenses | Place one calculator in the trips root and keep each trip’s CSV in place. Support signed amounts, including decimal commas. | Compare a sample CSV total with an independent sum of its expenses and reimbursements. |
| 5. Package and verify | Give Trips its own identity, preferences and map icon. Build and sign a local macOS app. | Run tests, check the packaged executable against a sample archive and verify the app signature and icon. |
| 6. Track travel and accounting | Group the sidebar into Upcoming, Completed and Closed. Keep the end date inclusive and move returned trips to Completed on the next local day. Place Close trip and Reopen trip beside Expenses. | Check a month boundary while the list is open, search and sort across the three sections, and confirm closing and reopening keep the same trip selected. Rescan to verify its saved status. |
| 7. Map destinations | Open a separate Destinations window with one pin per confirmed city. Link each pin to all its visits and highlight all stops on the selected trip. | Confirm two cities for a multi-stop trip, add a repeat visit, and reopen the archive. Verify two pins, the visit counts, and navigation back to each trip. |

## Folder names

Split on the first literal ` -- `. The prefix is a start date in ISO format and optionally a comma and an end day. The rest is the trip description. Commas commonly separate event, venue and city. A spaced plus sign can join several engagements. Descriptions can also contain commas within an event name, so store the entire description as entered.

A smaller end day indicates the following month. The fictional Beacon Workshop uses `2031-04-28,2` for 28 April through 2 May 2031. Accept both padded and unpadded end days. For newly created ranges that the short form cannot express unambiguously, use a full ISO end date after the comma.

## Trip lifecycle

Show all three sections expanded initially, with labels, icons and matching counts. Keep trips under Upcoming through their final travel day and label current trips Under way. The Beacon Workshop moves to Completed on 3 May. Derive this transition from the local calendar without writing to the archive.

When accounting is finished, Close trip writes the local closing date to `.trips-closed` in the trip folder. The trip moves to Closed and displays that date. Reopen trip removes the marker and returns a past trip to Completed. Keep the destination section expanded and the trip selected after either action.

## Destination matching

Derive candidate cities from the final comma-separated field of each engagement. Keep stops without a city available for manual assignment. Confirm a city through Apple Maps search or by entering coordinates. Reuse shared matches across trips and allow an individual stop to override its match.

In a synthetic archive, `2031-04-04 -- Map review, Paper Quay` and `2031-04-07,09 -- Site visit, Paper Quay + Field review, Lantern Vale` produce two pins after confirmation. Paper Quay lists two visits and Lantern Vale lists one. Selecting the multi-stop trip highlights both pins.

Save confirmed matches in the root `destinations.json`. Store Apple Place IDs when available. For cities without one, store the user’s search text and a fingerprint of the confirmed result. A later search must match that fingerprint before placing the pin. Store manually entered coordinates directly. Identify stop-specific corrections by trip folder name and zero-based stop index. Merge unrelated edits when saving and report conflicting changes to the same mapping. Test a missing file, an unreadable catalog, repeated visits, and same-named places.

## Archive decisions

Use the archive chosen in Settings, defaulting to `~/Documents/Trips` for a new installation. Scan on launch, on root changes and on refresh. Reuse the exact date prefix for journal lookup. Keep historical hotel text notes available and create new hotel notes in Markdown. Create missing CSVs on demand. Existing attachments retain their relative locations. Keep original Org files and superseded calculator copies in a hidden recovery folder under the archive root.
