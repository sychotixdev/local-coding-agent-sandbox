---
name: kpi
description: Makes or updates kpis.md, which says how each KPI is calculated, from a KPI dictionary and the measures of a Power BI model. Use when the user wants to set up, compare or check KPI definitions.
---
# KPI definitions

Work in the project that has the files, normally snowflake-schema. If the user names other files, use those.

1. **Read** the KPI dictionary and the KPI template if there is one (Excel and Word: `data-python -m markitdown file`), measures.csv, model-relationships.csv, columns.csv and relationships.md. If kpis.md exists, keep every block with the status "checked" as it is.
2. **Match** each KPI in the dictionary with a measure, by name and by meaning. Follow measures that use other measures down to the columns. List what is left over on both sides, except hidden and test measures.
3. **Compare** the definition with the measure, one by one: what is left out (returned, cancelled, internal, test), discounts and tax, the period, which date, rows or different values, and what is divided by what. Never choose which side is right.
4. **Write** kpis.md, one block for each KPI:

   ```
   ## Net Sales
   - Means: one sentence in business words
   - Formula: in words, or as Snowflake SQL with names from columns.csv
   - Tables: SCHEMA.TABLE and how they join
   - Always filter: what is left out
   - Date used: the column, and its time zone if known
   - Not the same as: KPIs that look like it
   - Power BI measure: the DAX, unchanged
   - Status: draft, conflict (the definition says ..., the measure does ...), or checked on DATE
   ```

   Write "unknown" where the files do not say it. Do not fill it in from general knowledge. End with what was left over.
5. **Ask** the user about each conflict with `question`: the two versions as options. Write down the answer and set the status to draft.
6. **Check** with the user: for each draft, give one read-only Snowflake query for one closed month, and ask for the number in the report of that month. Set the status to "checked on DATE" only when the user says they are the same.
