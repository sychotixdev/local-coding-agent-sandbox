"""data-check FILE...: what can make a total or a join wrong in CSV, Excel and Parquet files. With more files it also checks how they join."""
import itertools, re, sys
from pathlib import Path

import pandas as pd

KPIS = Path("{{PROJECTS_PATH}}/snowflake-schema/kpis.md")
MOST = 1_000_000  # rows of a file that are read
DATES = {"year-month-day": r"\d{4}-\d\d?-\d\d?([ T].*)?", "with - and the year last": r"\d\d?-\d\d?-\d{2,4}([ T].*)?",
         "with / and the year last": r"\d\d?/\d\d?/\d{2,4}([ T].*)?", "with . and the year last": r"\d\d?\.\d\d?\.\d{2,4}([ T].*)?"}


def read(path):
    kind = Path(path).suffix.lower()
    if kind == ".parquet":
        return pd.read_parquet(path).head(MOST).astype("string")
    if kind in (".xlsx", ".xlsm", ".xls"):
        return pd.read_excel(path, dtype="string", nrows=MOST)
    for encoding in ("utf-8-sig", "cp1252", "latin1"):
        try:
            with open(path, encoding=encoding) as file:
                first = file.readline()
            separator = max(",;\t|", key=first.count)
            return pd.read_csv(path, sep=separator, dtype="string", encoding=encoding, nrows=MOST)
        except UnicodeDecodeError:
            continue
    raise ValueError("unknown text encoding")


def share(part, whole):
    return f"{part:,} of {whole:,}"


def check_dates(frame, name, dates, say):
    days = pd.to_datetime(dates, errors="coerce", format="mixed", utc=True).dt.date
    seen = set(days.dropna())
    if len(seen) < 14:
        return
    print(f"  {name}: {min(seen)} to {max(seen)}")
    every = {d.date() for d in pd.date_range(min(seen), max(seen))}
    if len(seen) < 0.8 * len(every):  # not a file with something on every day
        return
    gap = longest = 0
    for day in sorted(every):  # not one day, because few rows leave some days empty by chance
        gap = 0 if day in seen else gap + 1
        if gap > longest:
            longest, end = gap, day
    if longest >= 5:
        say(f"{name}: no rows at all on {longest} days in a row, until {end}. Missing data, or really nothing?")
    for other in frame.columns:
        if other == name or not 2 <= frame[other].nunique() <= 30:
            continue
        for value, group in days.groupby(frame[other]):
            present = set(group.dropna())
            if len(present) < 0.6 * len(seen):
                continue
            gap = longest = 0
            for day in sorted(seen):
                gap = 0 if day in present else gap + 1
                if gap > longest:
                    longest, end = gap, day
            if longest >= 5:
                say(f"{name}: no rows for {other} = {value!r} on {longest} days in a row, until {end}, while others have them. Missing data, or really nothing?")


def check_file(path, frame):
    print(f"== {path}: {len(frame):,} rows" + (" (only the first ones were read)" if len(frame) == MOST else ""))
    found = []
    say = found.append
    if copies := int(frame.duplicated().sum()):
        say(f"{copies:,} rows are exact copies of another row. Real, or exported twice? Give the total with and without them")
    keys = []
    for name in frame.columns:
        column = frame[name]
        filled = column.dropna()
        if blank := len(column) - len(filled):
            say(f"{name}: {share(blank, len(column))} blank")
        if filled.empty:
            continue
        if not blank and filled.is_unique and re.search(r"(id|key|code|nr|number|no)$", str(name), re.I):
            keys.append(str(name))
        kinds = {kind: int(filled.str.fullmatch(pattern).sum()) for kind, pattern in DATES.items()}
        used = [f"{count:,} {kind}" for kind, count in kinds.items() if count]
        if sum(kinds.values()) > 0.9 * len(filled):
            if len(used) > 1:
                say(f"{name}: dates are written in different ways: {', '.join(used)}")
            elif not kinds["year-month-day"]:
                say(f"{name}: dates {used[0].split(' ', 1)[1]}. Check whether the day or the month comes first")
            else:
                check_dates(frame, name, column, say)
            continue
        number = filled.str.fullmatch(r"\s*-?[\d.,]+\s*")
        if number.mean() > 0.9:
            if (filled.str.contains(r",\d{1,2}\s*$")).mean() > 0.5:
                say(f"{name}: numbers with a decimal comma, such as {filled.iloc[0]!r}")
            if number.mean() < 1:
                say(f"{name}: {share(int((~number).sum()), len(filled))} are not numbers, such as {filled[~number].iloc[0]!r}")
            zero = filled.str.match(r"0\d")
            if zero.any() and filled.nunique() != filled.str.lstrip("0").nunique():
                say(f"{name}: the same number is written with and without zeros in front")
        elif filled.nunique() != (plain := filled.str.strip().str.casefold()).nunique():
            say(f"{name}: {filled.nunique():,} different values, but {plain.nunique():,} when capitals and spaces around them are ignored")
    print("  one row per: " + (", ".join(keys) or "no single ID column is unique"))
    print("\n".join("  - " + line for line in found) or "  nothing stands out")


def check_join(a, left, b, right):
    for name in [c for c in left.columns if c in right.columns and re.search(r"(id|key|code|nr|number|no)$", str(c), re.I)]:
        one, two = left[name].dropna(), right[name].dropna()
        both = set(one) & set(two)
        if not both:
            print(f"== {a} and {b} on {name}: no value is in both. Is it written in the same way?")
            continue
        most = [int(side[side.isin(both)].value_counts().max()) for side in (one, two)]
        print(f"== {a} and {b} on {name}: {share(int((~one.isin(both)).sum()), len(one))} rows of the first and "
              f"{share(int((~two.isin(both)).sum()), len(two))} rows of the second have no match")
        if min(most) > 1:
            print(f"  - both have more than one row per {name}, so a join on it alone multiplies rows")
            continue
        for file, times in ((b, most[1]), (a, most[0])):
            if times > 1:
                print(f"  - {file} has up to {times} rows per {name}: a join repeats the rows of the other file. Group {file} first, or use EXISTS, before you add up amounts of the other")


if len(sys.argv) < 2:
    sys.exit(__doc__)
frames = {}
for path in sys.argv[1:]:
    if Path(path).name == "README.txt":  # of the data folder
        continue
    try:
        frames[Path(path).name] = read(path)
        check_file(Path(path).name, frames[Path(path).name])
    except Exception as error:
        print(f"== {path}: could not be checked: {error}")
for (a, left), (b, right) in itertools.combinations(frames.items(), 2):
    check_join(a, left, b, right)
print("These are hints, not errors. Mention in your answer what you did about each one that matters.")
if KPIS.exists():
    names = re.findall(r"^## +(.+)$", KPIS.read_text("utf-8", "replace"), re.M)
    print(f"How this team calculates {', '.join(names) or 'its KPIs'} is in {KPIS}. If the question is about one of these, read that first and follow it.")
