---
name: excel-formulas
description: Write or change an Excel formula or workbook.
---
# Excel formulas
Test every formula you write or change, once, in a small workbook made with openpyxl. Each row is there because a wrong formula would give another answer. Work out the expected answers by hand, write them in the test as plain values, and compare:
`formualizer.load_workbook("{{AGENT_PATH}}/temp/t.xlsx").evaluate_cell("Sheet1", row, column)`

- openpyxl needs prefixes for newer functions: `_xlfn.XLOOKUP`, `_xlfn.LET` with `_xlpm.name` for its names, `_xlfn._xlws.FILTER`. The user gets the formula without them.
- Give the user the formula and the cell to paste it in, and tell them to check it in Excel. Their workbook stays as it is, because saving over it can lose charts and other features.
