# DAX and Power BI: use Tabular Editor CLI
`te` is installed. It checks the model files of a Power BI project (the `.SemanticModel` folder). Use it for every change to DAX or to a model. Reading the formula is not enough.

1. Before you edit, run `te validate --errors-only -m "Name.SemanticModel"` to see which errors are already there.
2. Edit the `.tmdl` files.
3. Run `te validate -m "Name.SemanticModel"`. Fix every error you caused, and repeat until it is clean.
4. Run `te bpa run -m "Name.SemanticModel"` for best practices. Fix what your change caused.

- `check` runs both for every model in the project.
- `te` cannot tell whether a number is right, and queries cannot run here. Finish with a DAX query (`EVALUATE ...`) and the result you expect, for the user to run in Power BI Desktop.
- There is no Power BI login here. Do not use `te auth`, `connect`, `query`, `test`, `refresh` or `deploy`.
- For other options, run `te <command> --help`. Do not guess them.
- `te` cannot read `.pbix` files. Ask the user to save the report as a Power BI project (`.pbip`) with the model in TMDL format. Tell them that its `cache.abf` holds data, so the agent has no internet while that file is there.
