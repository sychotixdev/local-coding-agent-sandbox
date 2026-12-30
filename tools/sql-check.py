"""Checks SQL files for Snowflake: syntax, and whether tables and columns exist in the exported
table structure ({{PROJECTS_PATH}}/snowflake-schema/columns.csv). It cannot tell whether a result is right.

  sql-check FILE...    exit code 1 if something is wrong
"""
import csv, difflib, json, re, subprocess, sys, time
from pathlib import Path

import sqlglot
from sqlglot import exp
from sqlglot.errors import SqlglotError
from sqlglot.optimizer.scope import Scope, traverse_scope

SCHEMA = Path("{{PROJECTS_PATH}}/snowflake-schema/columns.csv")
TEMPLATE = re.compile("[{]{2}|{%")  # dbt and other Jinja
UNKNOWN = None  # columns of a source that cannot be known, so nothing is reported about it
# Snowflake has these on every query or table, or uses them without a table.
BUILT_IN = {"LEVEL", "CURRENT_DATE", "CURRENT_TIMESTAMP", "CURRENT_TIME", "CURRENT_USER", "CURRENT_ROLE", "SYSDATE", "LOCALTIME", "LOCALTIMESTAMP"}


def load_schema(file):
    """{(SCHEMA, TABLE): {COLUMN, ...}}"""
    tables = {}
    with open(file, encoding="utf-8-sig", newline="") as f:
        for row in csv.DictReader(f):
            row = {k.upper(): v for k, v in row.items() if k}
            tables.setdefault((row["TABLE_SCHEMA"].upper(), row["TABLE_NAME"].upper()), set()).add(row["COLUMN_NAME"].upper())
    return tables


def line(node):
    for part in node.find_all(exp.Identifier):
        if "line" in part.meta:
            return part.meta["line"]
    return "?"


def similar(name, names):
    found = difflib.get_close_matches(name, sorted(names), 3, 0.6)
    return f" Similar: {', '.join(found)}." if found else ""


class Checker:
    def __init__(self, tables):
        self.tables, self.made, self.problems, self.skipped = tables, {}, [], []

    def problem(self, node, text):
        if (item := f"line {line(node)}: {text}") not in self.problems:
            self.problems.append(item)

    def table(self, node):
        """The columns of a table, or UNKNOWN."""
        name, schema = node.name.upper(), node.db.upper()
        if name in self.made:
            return self.made[name]
        if any(cte.alias.upper() == name for w in self.tree.find_all(exp.With) for cte in w.expressions):
            return UNKNOWN  # a query that refers to itself
        if not name or not isinstance(node.this, exp.Identifier) or schema == "INFORMATION_SCHEMA":
            return UNKNOWN  # a table function, a stage or a variable
        found = [columns for (s, t), columns in self.tables.items() if t == name and schema in ("", s)]
        if not found:
            where = f"{schema}.{name}" if schema else name
            self.problem(node, f"table {where} is not in the schema export.{similar(name, {t for s, t in self.tables if schema in ('', s)})}")
            return UNKNOWN
        return set.union(*found)

    def source(self, source):
        """The columns a query can use from one part of its FROM."""
        if isinstance(source, exp.Table):
            return self.table(source)
        if isinstance(source, Scope):
            return self.output(source.expression)
        return UNKNOWN

    def output(self, query):
        """The column names a query returns."""
        if isinstance(query, exp.Subquery):
            query = query.unnest()
        if not isinstance(query, exp.Query):
            return UNKNOWN
        parent = query.parent
        if isinstance(parent, exp.CTE | exp.Subquery) and parent.alias_column_names:
            return {n.upper() for n in parent.alias_column_names}
        if query.is_star:
            return self.stars.get(id(query), UNKNOWN)
        names = {n.upper() for n in query.named_selects}
        return UNKNOWN if "" in names else names

    def sources(self, scope):
        """Each part of the FROM with its columns, and all those columns together."""
        sources, query = {}, scope.expression
        for name, (node, source) in scope.selected_sources.items():
            columns = self.source(source)
            changed = isinstance(node, exp.Table) and (node.args.get("pivots") or node.args.get("changes"))
            sources[name.upper()] = UNKNOWN if changed or (isinstance(node, exp.Table | exp.Subquery) and node.args.get("pivots")) else columns
        everything = UNKNOWN if UNKNOWN in sources.values() else set().union(*sources.values())
        laterals = isinstance(query, exp.Select) and (query.args.get("laterals") or any(isinstance(j.this, exp.Lateral | exp.Unnest | exp.TableFromRows) for j in query.args.get("joins") or []))
        if laterals or not sources:
            everything = UNKNOWN
        return sources, everything

    def select(self, scope):
        query = scope.expression
        sources, everything = self.sources(scope)
        if isinstance(query, exp.Select) and query.is_star:
            plain = all(isinstance(e, exp.Star) and not any(e.args.values()) or not e.is_star for e in query.expressions)
            self.stars[id(query)] = everything | {e.alias_or_name.upper() for e in query.expressions if not e.is_star} if plain and everything is not UNKNOWN else UNKNOWN
        elif isinstance(query, exp.SetOperation) and query.is_star:
            self.stars[id(query)] = self.output(query.left)
        if not isinstance(query, exp.Select):
            return
        aliases = {e.alias.upper() for e in query.expressions if e.alias}
        usable, outer = everything, scope  # a subquery can also use the columns of the queries around it
        while usable is not UNKNOWN and outer.is_subquery and outer.parent:
            outer = outer.parent
            more = self.sources(outer)[1]
            usable = UNKNOWN if more is UNKNOWN else usable | more
        for column in scope.columns:
            name, table = column.name.upper(), column.table.upper()
            if not name or isinstance(column.this, exp.Star) or name.startswith(("$", "METADATA$")):
                continue
            if table:
                if table in sources and sources[table] is not UNKNOWN and name not in sources[table]:
                    self.problem(column, f"column {name} is not in {table}.{similar(name, sources[table])}")
            elif column.find_ancestor(exp.Select) is query and usable is not UNKNOWN and name not in usable | aliases | BUILT_IN:
                self.problem(column, f"column {name} is not in {', '.join(sources)}.{similar(name, usable)}")

    def statement(self, tree):
        self.stars, self.tree = {}, tree
        if self.tables:
            for query in [tree] if isinstance(tree, exp.Query) else [q for q in tree.find_all(exp.Query) if not q.find_ancestor(exp.Query)]:
                for scope in traverse_scope(query):  # inner queries come first
                    self.select(scope)
        if isinstance(tree, exp.Create) and tree.kind in ("TABLE", "VIEW"):
            target = tree.this.this if isinstance(tree.this, exp.Schema) else tree.this
            if isinstance(tree.this, exp.Schema):
                columns = {c.name.upper() for c in tree.this.expressions if isinstance(c, exp.ColumnDef | exp.Identifier)}
            else:
                columns = self.output(tree.expression) if tree.expression else UNKNOWN
            self.made[target.name.upper()] = columns or UNKNOWN
        elif self.tables and isinstance(tree, exp.Insert | exp.Update | exp.Delete | exp.Merge):
            target = tree.this.this if isinstance(tree.this, exp.Schema) else tree.this
            columns = self.table(target) if isinstance(target, exp.Table) else UNKNOWN
            if columns is not UNKNOWN and isinstance(tree.this, exp.Schema):
                for name in tree.this.expressions:
                    if name.name.upper() not in columns:
                        self.problem(name, f"column {name.name.upper()} is not in {target.name.upper()}.{similar(name.name.upper(), columns)}")

    def file(self, text):
        if TEMPLATE.search(text):
            self.skipped.append("it has templates, such as dbt uses. Check the compiled SQL instead")
            return
        try:
            trees = sqlglot.parse(text, read="snowflake")
        except SqlglotError as error:
            for e in getattr(error, "errors", None) or [{"line": "?", "description": str(error)}]:
                self.problems.append(f"line {e.get('line')}: syntax: {e.get('description')}, near '{(e.get('highlight') or '').strip()}'")
            return
        for number, tree in enumerate(trees, 1):
            if tree is None or isinstance(tree, exp.Semicolon | exp.Use | exp.Set):
                continue
            if tree.find(exp.Command) or (isinstance(tree, exp.Create) and tree.kind in ("PROCEDURE", "FUNCTION", "TASK")):
                self.skipped.append(f"statement {number} ({tree.sql('snowflake')[:40].splitlines()[0]}...) is a kind that this tool does not know")
                continue
            try:
                self.statement(tree)
            except Exception as error:  # a query the tool cannot follow is not a mistake of the user
                self.skipped.append(f"tables and columns of statement {number}: {type(error).__name__}")

    def second_opinion(self, name):
        """sqlglot accepts some wrong SQL, and sqlfluff refuses some correct SQL. So this is only a hint."""
        done = subprocess.run(["sqlfluff", "lint", "--dialect", "snowflake", "--ignore-local-config", "--rules", "LT12", "--format", "json", name], capture_output=True, text=True)
        try:
            found = [v["start_line_no"] for f in json.loads(done.stdout) for v in f["violations"] if v["code"] == "PRS"]
        except (ValueError, KeyError):
            return
        self.skipped += [f"line {n} may have a syntax mistake. Compare it with the Snowflake documentation" for n in sorted(set(found))]


def main(files):
    tables = load_schema(SCHEMA) if SCHEMA.exists() else {}
    if tables:
        print(f"SQL compared with the schema export of {time.strftime('%d %B %Y', time.localtime(SCHEMA.stat().st_mtime))}:")
    else:
        print("SQL checked for syntax only: there is no {{PROJECTS_PATH}}/snowflake-schema/columns.csv to look up tables and columns.")
    bad = False
    for name in files:
        checker = Checker(tables)
        text = Path(name).read_text("utf-8-sig", "replace")
        checker.file(text)
        if not checker.problems and not TEMPLATE.search(text):
            checker.second_opinion(name)
        print(f"  {name}: {'PROBLEMS' if checker.problems else 'nothing wrong found' if not checker.skipped else 'NOT FULLY CHECKED'}")
        for text in checker.problems:
            print(f"    {text}")
        for text in checker.skipped:
            print(f"    not checked: {text}")
        bad = bad or bool(checker.problems)
    return bad


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
