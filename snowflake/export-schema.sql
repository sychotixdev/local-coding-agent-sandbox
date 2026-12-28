-- Exports the structure of one database: names, types, comments and view code. No rows from your tables.
-- 1. Put your database name in the next line.
-- 2. Run the statements one by one in Snowflake, and download each result as CSV with the name above it.
-- 3. Put the files in the repository snowflake-schema, in your PROJECTS folder.
-- You only see what your role may see. Read views.csv before you share it: view code can contain
-- names, account numbers or passwords that someone typed in.
use database MY_DATABASE;

-- tables.csv
select table_schema, table_name, table_type, row_count, comment
from information_schema.tables
where table_schema <> 'INFORMATION_SCHEMA'
order by table_schema, table_name;

-- columns.csv
select table_schema, table_name, ordinal_position, column_name, data_type, is_nullable, comment
from information_schema.columns
where table_schema <> 'INFORMATION_SCHEMA'
order by table_schema, table_name, ordinal_position;

-- views.csv
select table_schema, table_name, view_definition
from information_schema.views
where table_schema <> 'INFORMATION_SCHEMA'
order by table_schema, table_name;

-- primary_keys.csv and imported_keys.csv. Often empty: many teams never declare keys.
show primary keys in database;
show imported keys in database;
