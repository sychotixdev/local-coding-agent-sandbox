# Excel formulas
Test every formula you write or change. Build a small workbook with openpyxl, work out the expected answers separately, and compare:
`formualizer.load_workbook("/tmp/t.xlsx").evaluate_cell("Sheet1", row, column)`

- openpyxl needs prefixes for newer functions: `_xlfn.XLOOKUP`, `_xlfn.LET` with `_xlpm.name` for its names, `_xlfn._xlws.FILTER`. The user gets the formula without them.
- Give the user the formula and the cell to paste it in, and tell them to check it in Excel. Their workbook stays as it is, because saving over it can lose charts and other features.
