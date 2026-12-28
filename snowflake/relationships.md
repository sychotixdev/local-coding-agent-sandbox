# How the tables join
Copy this file to the repository snowflake-schema, and remove the example lines. The agent can draft it from the views and the Power BI models. Then run its check queries and correct it.

| Table | One row per | Joins to | On | Checked |
| --- | --- | --- | --- | --- |
| EXAMPLE.ORDERS | order | EXAMPLE.CUSTOMERS, many to one | CUSTOMER_ID | date |

## Words and rules
- For example: net sales are without returned orders

## Traps
- For example: two tables with the same name in different schemas, or a date that is in UTC
