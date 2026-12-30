---
name: predictive-models
description: Train a model that predicts something, such as churn, or use an earlier one.
---
# Models that predict something, such as churn
**Train a new one**
- Judge it, and how well its probabilities fit, only on rows that it was not trained on.
- Save four files in the results folder of the project, so that a later session can go on with it:
  - NAME-scores.csv
  - NAME-model.joblib
  - NAME-train.py: the whole script, with a fixed random seed
  - NAME-notes.txt: what is predicted, for which period, from which file and columns, what you left out and why, and the score

**Use an earlier one**
1. Run `open-data`, and read its notes and script in the results folder.
2. Load the saved model and score with it. Train a new one only when the user asks. If it does not load, run the script again and say so.
