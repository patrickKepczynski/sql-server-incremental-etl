# SQL Server Data Warehouse & Incremental ETL

**Relational data warehouse with a star schema, historical data loading and incremental T-SQL ETL, built on WideWorldImporters.**

[![SQL Server](https://img.shields.io/badge/SQL%20Server-Data%20Warehouse-CC2927)](https://learn.microsoft.com/en-us/sql/sql-server/)
[![T-SQL](https://img.shields.io/badge/T--SQL-Data%20Engineering-24577B)](https://learn.microsoft.com/en-us/sql/t-sql/language-reference)
[![ETL](https://img.shields.io/badge/ETL-Incremental%20Loading-0078D4)](sql/03_incremental_load.sql)
[![Star Schema](https://img.shields.io/badge/Data%20Model-Star%20Schema-117865)](#star-schema)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

> [!IMPORTANT]
> **Project status: completed educational project (2025).** The three original T-SQL scripts and Swedish comments are preserved as submitted. The repository documents the original database design and ETL implementation. The diagrams were prepared from the original SQL definitions. The scripts have been reviewed statically for this portfolio edition but have not been re-executed against a running SQL Server instance.

[Star schema](#star-schema) | [ETL implementation](#etl-implementation) | [SQL scripts](sql/) | [Reproducing the project](#reproducing-the-project) | [Svenska](#svenska)

## Overview

I developed this data warehouse in 2025 as part of my BI and AI studies. The objective was to design a dedicated analytical database, `WWI_DW`, from the WideWorldImporters transactional sample database, populate it with historical records and implement incremental loading of newly added data.

The project demonstrates how relational database design, dimensional modelling and T-SQL can be combined to create a warehouse suitable for BI and analytics.

| Metric | Recorded project evidence |
| --- | ---: |
| Source order lines profiled | **231,412** |
| Original SQL scripts | 3 |
| Dimensional model | 1 fact table, 4 dimensions |
| Fact grain | 1 row per source order line |
| ETL strategy | Historical load / incremental inserts |
| Foreign key relationships | 4 |

*The order-line count comes from the source profiling recorded in the original SQL comments.*

## Tech stack

| Area | Technologies |
| --- | --- |
| Database design | Microsoft SQL Server, T-SQL, DDL and relational constraints |
| Data engineering | Historical and incremental ETL, CTEs, joins, transactions, key-based loading |
| Data modelling | Dimensional warehouse, star schema, surrogate keys |
| Physical design | Data type profiling, nonclustered indexes, persisted computed columns |
| Performance analysis | SQL Server Profiler, Database Engine Tuning Advisor (documented in original code) |
| Development tools | SQL Server Management Studio (SSMS) |

## Features

- **Relational database design:** creation of the target database, tables, primary keys and foreign keys.
- **Star schema:** a fact table at order-line granularity linked to date, customer, product and salesperson dimensions.
- **Historical loading:** population of the dimensions, resolution of surrogate keys and initial fact loading.
- **Incremental loading:** identification of new business keys with `NOT EXISTS` and new facts using a source order-line ID watermark.
- **Data integrity:** a unique source fact key, referential integrity and transactions around individual load sections.
- **Performance considerations:** source profiling, data type selection, index management and persisted sales values.

## Star schema

![WWI_DW star schema showing FactSales and four dimensions](docs/star-schema.png)

The warehouse separates measurable transactions from descriptive attributes. `FactSales` sits at the centre, with one-to-many relationships from the four dimensions. Surrogate keys decouple warehouse relationships from the source-system identifiers.

| Table | Primary key | Role and source |
| --- | --- | --- |
| `DimDate` | `DateKey` | Generated Swedish calendar for date, month, quarter, week and year analysis |
| `DimCustomer` | `CustomerKey` | Customer attributes and categories from `Sales.Customers` and `Sales.CustomerCategories` |
| `DimProduct` | `ProductKey` | SKU and product attributes from `Warehouse.StockItems` |
| `DimSalesPerson` | `SalespersonKey` | Salesperson names from `Application.People` |
| `FactSales` | `SalesKey` | Order-line facts from `Sales.Orders` and `Sales.OrderLines`, including quantity and unit price |

The fact table also retains the unique source order-line identifier and a persisted computed sales value:

```sql
Sales AS (Quantity * UnitPrice) PERSISTED NOT NULL,
SourceOrderLineID INT NOT NULL UNIQUE
```

This supports analysis across dates, products, customer categories and salespeople. The stored sales value represents the value of goods ordered before tax. Invoiced revenue and returns are outside the scope of this model.

## Architecture

![Source database, star schema creation, historical loading and incremental loading](docs/pipeline.png)

```mermaid
flowchart TD
    SRC["WideWorldImporters (OLTP)"]
    C["01 Create database and tables"]
    H["02 Historical load"]
    I["03 Incremental load"]
    C --> H --> I
    SRC --> H
    SRC --> I
    subgraph DW["WWI_DW - SQL Server"]
        D["DimDate, DimCustomer, DimProduct, DimSalesPerson"]
        F["FactSales"]
        D -->|Resolve surrogate keys| F
    end
    C --> DW
    H --> D
    H --> F
    I --> D
    I --> F
```

### ETL implementation

| Script | Responsibility |
| --- | --- |
| [01_create_warehouse.sql](sql/01_create_warehouse.sql) | Creates `WWI_DW`, its star schema, keys, constraints and parameterised date-dimension procedure. |
| [02_historical_load.sql](sql/02_historical_load.sql) | Populates the calendar and other dimensions, resolves warehouse keys and loads historical order lines. |
| [03_incremental_load.sql](sql/03_incremental_load.sql) | Loads new dimension members and order lines; recreates selected indexes. |

### Incremental load

New dimension members are identified using their business keys. For example, the customer dimension uses:

```sql
WHERE NOT EXISTS (
    SELECT * FROM DimCustomer d
    WHERE d.CustomerID = c.CustomerID
)
```

New fact rows are selected using the largest previously loaded source order-line ID:

```sql
WHERE ol.OrderLineID > (
    SELECT ISNULL(MAX(SourceOrderLineID), 0)
    FROM FactSales
)
```

A source-key watermark allows additional order lines from the same day to be detected without relying on order dates alone. A unique constraint on `SourceOrderLineID` protects against duplicate fact keys.

The scripts load dimensions before facts, use transactions around individual load sections and recreate selected nonclustered indexes. Comments in the original scripts document source profiling, SQL Server Profiler traces and analysis with Database Engine Tuning Advisor. The trace files are not included.

## Engineering decisions and limitations

<details>
<summary>Incremental loading strategy, integrity and production considerations</summary>

- The ETL is insert-only. It does not synchronise updates or deletions in the source or implement slowly changing dimensions.
- The high-water mark assumes newly available order-line IDs exceed the maximum loaded ID. Late or previously excluded rows below it require reconciliation or a backfill.
- Inner joins require matching dimensions and may exclude a source row when one is missing. Comparing the source order-line IDs with the loaded fact keys can reveal missing facts.
- Transactions are scoped per load section. Production hardening would add explicit exception handling, rollback and concurrency protection, and review the repeated index rebuilds.
- Selected dimensions use `SMALLINT` and `TINYINT` based on observed source values. Those assumptions need reviewing as volumes grow.
- The original date dimension covers 2013–2025. Extend it with the supplied procedure when testing order dates outside that range.

</details>

## Project structure

```text
sql-server-incremental-etl/
├── README.md
├── LICENSE
├── .gitattributes
├── .gitignore
├── sql/
│   ├── 01_create_warehouse.sql
│   ├── 02_historical_load.sql
│   └── 03_incremental_load.sql
└── docs/
    ├── star-schema.png
    └── pipeline.png
```

## Reproducing the project

Restore the [WideWorldImporters sample OLTP database](https://github.com/microsoft/sql-server-samples/releases/tag/wide-world-importers-v1.0) as `WideWorldImporters` on a disposable SQL Server development instance. Use an account with permissions to create `WWI_DW` and default schema `dbo`. The scripts expect SQL Server batch separators (`GO`) as supported by SQL Server Management Studio.

> [!WARNING]
> Use a new development database. The creation script is intended to run once; the original scripts have not been hardened for a production environment.

1. Run [01_create_warehouse.sql](sql/01_create_warehouse.sql) against an instance without an existing `WWI_DW` database.
2. Run [02_historical_load.sql](sql/02_historical_load.sql) to load the historical data.
3. Compare source and warehouse row counts using the diagnostic queries in the SQL comments. Inspect any missing or inconsistent rows before continuing.
4. Run [03_incremental_load.sql](sql/03_incremental_load.sql) against the unchanged source. Counts and totals should remain unchanged. To test additional records, insert valid new records above the watermark in a separate disposable copy of the source.
5. Recheck dimension and fact row counts and investigate any SQL execution errors or unexpected discrepancies.

SQL execution has not been repeated for this portfolio edition.

## Source, attribution and licence

Built using Microsoft's WideWorldImporters sample database, which is not included in this repository. The original comments acknowledge the date table and its loading procedure were adapted from course material, “Skapa och fyll DimDate.sql”. That attribution has been retained.

Patrick Kepczynski's original code and documentation in this repository are released under the [MIT License](LICENSE). The `DimDate` table definition and the `usp_FillDimDate` procedure in [01_create_warehouse.sql](sql/01_create_warehouse.sql) were adapted from course material, as documented in the script's Swedish comments. They are **not** covered by the MIT License, and permission to redistribute that material has not been established. The repository is kept private until this question is resolved.

**Author:** [Patrick Kepczynski](https://github.com/patrickKepczynski) | Educational project, 2025.

---

## Svenska

**Design och implementering av ett relationellt datalager i SQL Server med stjärnschema, historisk inläsning och inkrementell ETL i T-SQL.**

> [!IMPORTANT]
> **Projektstatus:** Avslutat utbildningsprojekt från 2025. De tre ursprungliga SQL-skripten och svenska kommentarerna är bevarade. Diagrammen bygger på den ursprungliga SQL-koden. Skripten har granskats statiskt för portföljversionen, men har inte körts om i en aktiv SQL Server-miljö.

### Översikt

Projektet utvecklades 2025 inom min utbildning till BI-analytiker med AI-kompetens. Jag skapade databasen `WWI_DW` med utgångspunkt i exempeldatabasen WideWorldImporters för att implementera ett stjärnschema samt historisk och inkrementell inläsning. Den ursprungliga källanalysen omfattade **231 412 orderrader**.

### Stjärnschema och datamodell

Datalagret består av en faktatabell, `FactSales`, med fyra dimensioner: datum, kund, produkt och säljare. Varje faktarad motsvarar en orderrad. Surrogatnycklar, primärnycklar och främmande nycklar används för att koppla transaktionerna till dimensionerna. Datatyperna valdes med stöd av källanalys, och ordervärdet lagras som en beständig beräknad kolumn.

[Se stjärnschemat](docs/star-schema.png).

### Historisk och inkrementell ETL

- [Script 1](sql/01_create_warehouse.sql) skapar databasen, stjärnschemat och proceduren för datumdimensionen.
- [Script 2](sql/02_historical_load.sql) laddar historiska poster, först dimensionerna och sedan faktatabellen.
- [Script 3](sql/03_incremental_load.sql) laddar nytillkomna dimensionsposter via `NOT EXISTS` och orderrader över högsta tidigare inlästa käll-ID.

Den inkrementella laddningen är avsedd för tillkommande poster. Ändringar, borttagna poster och sent inkomna orderrader med lägre ID kräver ytterligare hantering. Skripten innehåller de ursprungliga svenska kommentarerna, inklusive resonemang om datatyper, transaktioner och index.

Se [Reproducing the project](#reproducing-the-project) för körordning och kända begränsningar.

### Licens och källa

Projektet bygger på Microsofts exempeldatabas WideWorldImporters, som inte ingår i detta repo. Patrick Kepczynskis egen kod och dokumentation släpps under [MIT-licensen](LICENSE). Tabellstrukturen för `DimDate` och proceduren `usp_FillDimDate` i [01_create_warehouse.sql](sql/01_create_warehouse.sql) är enligt de ursprungliga svenska kommentarerna hämtade från kursmaterial. De omfattas inte av MIT-licensen och rätten att distribuera materialet vidare är inte klarlagd. Repot hålls privat tills frågan är utredd.
