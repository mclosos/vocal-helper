# Report

**End session** finishes the session and opens the report. **Report** shows it without finishing.
**History…** opens past sessions.

| Row | Meaning |
|---|---|
| Median error, signed | Whether you tend to sing sharp (+) or flat (−) |
| Median error, absolute | How far off you typically are |
| In tolerance | Share of time in the green zone |
| Signal coverage | Share of time with a reliable signal |
| Stable hit, total | Total time of stable hits |

The table below breaks the result down by step, or by note in the scale mode. **Retry** returns to a step.

Reports use the current thresholds: change them and reopen the report to regrade.

## Files

**Export CSV…** saves one row per analysis frame. `valid` means there was a signal, `counted` means the frame
was graded.

Sessions and recordings (CAF) are in
`~/Library/Containers/local.vocalhelper/Data/Library/Application Support/VocalHelper/sessions/`.
