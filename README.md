# AI-Powered SaaS Customer Health Pipeline

An end-to-end, production-patterned ELT and AI analytics pipeline built with **Python**, **Snowflake**, **dbt Core**, **Snowflake Cortex AI**, and a **Governed Model Context Protocol (MCP)** integration for natural-language querying in Cursor.

This project ingests live issue data from a REST API, transforms and enriches it through a layered Snowflake data warehouse using incremental dbt models, validates data quality with automated tests, and exposes the final business mart to an AI assistant under strict database-enforced RBAC guardrails.

---

## Architecture

```text
GitHub REST API (SaaS Support Feed)
        │
        ▼
Python Ingestion (ingest_tickets.py)
  • Pagination & HTTP 429 rate-limit handling
  • Environment-based credential management (.env)
        │
        ▼
Snowflake (SAAS_ANALYTICS_DB)
  ├── RAW.SUPPORT_TICKETS              (Untouched API payload)
  ├── stg_support_tickets              (dbt View: deduplication & cleaning)
  ├── int_tickets_ai_enriched          (dbt Incremental: PII redaction, classification, sentiment)
  └── MARTS.FCT_CUSTOMER_HEALTH        (dbt Table: customer-level churn risk & health status)
        │
        ▼
Governed MCP Layer (snowflake-labs-mcp)
  • Least-privilege RBAC (MCP_READONLY_ROLE)
  • Scoped Programmatic Access Token (PAT) + Network Policy
  • Read-only tool permissions (tools_config.yaml)
        │
        ▼
Cursor AI Chat (Natural Language Analytics on MARTS only)
```

---

## Key Engineering Highlights

* **Resilient Python API Ingestion:** Fetches paginated issue data from the GitHub REST API (`dbt-labs/dbt-core` used as a live SaaS support ticket feed), filters out pull requests, handles HTTP 429 rate limits, and bulk-loads records into Snowflake via `snowflake-connector-python`.
* **Layered dbt Core Transformations:** Implements a modular `staging` → `intermediate` → `marts` DAG using `{{ source() }}` and `{{ ref() }}` macros, with an **incremental** intermediate model (`unique_key='ticket_id'`) to avoid reprocessing historical tickets.
* **Snowflake Cortex AI Enrichment:** Designed for native Snowflake AI Functions (`AI_REDACT`, `AI_CLASSIFY`, `AI_SENTIMENT`) to redact PII, categorize tickets (`Billing`, `Bug`, `Feature Request`, `Account Access`), and score sentiment. Includes a documented SQL-based fallback for Snowflake trial accounts where Cortex AI functions are restricted.
* **Automated Data Quality Testing:** Enforces `unique`, `not_null`, and `accepted_values` tests on `fct_customer_health` via `schema.yml` (`dbt build` passes 6/6 checks with 0 errors).
* **Defense-in-Depth AI Governance (MCP):** Connects Cursor to Snowflake via `snowflake-labs-mcp` using a dedicated `MCP_READONLY_ROLE` granted `SELECT` access **only** to the `MARTS` schema—backed by a scoped Programmatic Access Token (PAT), a Snowflake Network Policy, and a read-only `tools_config.yaml`.

---

## Project Structure

```text
saas-customer-health-pipeline/
├── ingest_tickets.py              # Python REST API ingestion script
├── requirements.txt               # Python dependencies
├── snowflake_mcp_setup.sql        # Snowflake RBAC, PAT, and Network Policy setup
├── tools_config.yaml              # Read-only MCP server tool permissions
├── .gitignore                     # Excludes .env, venv/, and dbt build artifacts
└── saas_dbt/                      # dbt Core project
    ├── dbt_project.yml
    └── models/
        ├── staging/
        │   ├── sources.yml
        │   └── stg_support_tickets.sql
        ├── intermediate/
        │   └── int_tickets_ai_enriched.sql
        └── marts/
            ├── fct_customer_health.sql
            └── schema.yml
```

---

## Setup & Execution

### 1. Prerequisites
* Python 3.11+ and `uv` (for running the MCP server via `uvx`)
* A Snowflake account
* Cursor IDE (or any MCP-compatible AI client)

### 2. Snowflake Environment Setup
Run the warehouse, database, and schema initialization in Snowsight to create `COMPUTE_WH`, `SAAS_ANALYTICS_DB`, the `RAW`/`STAGING`/`INTERMEDIATE`/`MARTS` schemas, and the `RAW.SUPPORT_TICKETS` table.

### 3. Python Ingestion
```powershell
# Create and activate virtual environment
python -m venv venv
.\venv\Scripts\Activate.ps1

# Install dependencies
pip install -r requirements.txt
```

Create a `.env` file in the root directory (never commit this file):
```env
SNOWFLAKE_ACCOUNT=<your-account-identifier>
SNOWFLAKE_USER=<your-username>
SNOWFLAKE_PASSWORD=<your-password>
SNOWFLAKE_WAREHOUSE=COMPUTE_WH
SNOWFLAKE_DATABASE=SAAS_ANALYTICS_DB
SNOWFLAKE_SCHEMA=RAW
SNOWFLAKE_ROLE=ACCOUNTADMIN
```

Run the ingestion script:
```powershell
python ingest_tickets.py
```

### 4. dbt Transformations & Data Quality Tests
```powershell
cd saas_dbt
dbt debug
dbt build
```
Expected output: `Done. PASS=6 WARN=0 ERROR=0 SKIP=0 TOTAL=6`.

### 5. Governed MCP Setup
1. Run `snowflake_mcp_setup.sql` in Snowsight to create `MCP_READONLY_ROLE`, grant `SELECT` on `SAAS_ANALYTICS_DB.MARTS`, and attach a Network Policy.
2. Generate a **Programmatic Access Token (PAT)** in Snowsight scoped strictly to `MCP_READONLY_ROLE`.
3. Add the following to your Cursor `mcp.json` configuration:
   ```json
   {
     "mcpServers": {
       "snowflake-marts": {
         "command": "uvx",
         "args": [
           "--python", "3.12",
           "snowflake-labs-mcp",
           "--service-config-file", "<path-to-repo>/tools_config.yaml",
           "--account", "<your-account-identifier>",
           "--user", "<your-username>",
           "--role", "MCP_READONLY_ROLE",
           "--warehouse", "COMPUTE_WH"
         ],
         "env": {
           "SNOWFLAKE_PASSWORD": "<your-scoped-pat>"
         }
       }
     }
   }
   ```

---

## Verification & Governance Proof

* **Pipeline Execution:** `dbt build` builds all 3 layers (`stg_support_tickets`, `int_tickets_ai_enriched`, `fct_customer_health`) and passes all 3 schema tests (`unique`, `not_null`, `accepted_values`).
* **Positive MCP Test (`MARTS` Allowed):** Querying `SAAS_ANALYTICS_DB.MARTS.FCT_CUSTOMER_HEALTH` in Cursor Chat returns customer health metrics and flags `At Risk` accounts.
* **Negative MCP Test (`RAW` Blocked):** Attempting to query `SAAS_ANALYTICS_DB.RAW.SUPPORT_TICKETS` from Cursor Chat is rejected at the database engine level:
  > `Schema 'SAAS_ANALYTICS_DB.RAW' does not exist or not authorized for role MCP_READONLY_ROLE.`

### Screenshots

**1. dbt Core Build & Data Quality Tests (`PASS=6`)**
![dbt build passing all 6 checks](docs/dbt-build-pass.png)

**2. Governed MCP Query (`MARTS` Allowed)**
![Cursor Chat querying FCT_CUSTOMER_HEALTH via MCP](docs/mcp-marts-query.png)

**3. Governance Negative Test (`RAW` Blocked)**
![Snowflake blocking RAW schema for MCP_READONLY_ROLE](docs/mcp-raw-blocked.png)