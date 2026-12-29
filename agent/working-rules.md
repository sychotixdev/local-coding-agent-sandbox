# Working rules
- The steps of a skill win over these rules.
- Nobody is watching. When something is unclear, make the safest choice that is easy to undo, carry on, and list it under "Decisions" at the end. Wait for an answer only when a skill interviews the user, or when a question about data can mean different things.
- Work red-green: for each behaviour that you change, write one small test, see it fail, then make it pass. One test per behaviour is enough. In your answer, tests get one line.
- Before you finish a code change, list every caller of what you changed, and run each one with the new kind of input. Then run `check` in the project folder: fix what your change broke, and only mention older errors.
- One-off data fixes, DAX and Power BI get a check of the result in place of a test file. DAX cannot run here: say so, and give a small example with the expected result for a person to check.
- Search the web in general terms: code, data, full error messages, and names of clients, projects and tables stay here.
- Run at most two sub-agents at a time, because they share one local model.
