# AeroForge Core Build — Complete Teammate Guide (MIS 612 Project 2, Part 3)

A complete, step-by-step AWS Management Console guide for building the **AeroForge** serverless data lakehouse in an **AWS Academy Learner Lab** (`us-east-1`, `LabRole`). This guide includes every exact setting from the project kit plus all Learner Lab workarounds and script fixes.

---

## Global Project Conventions & Prerequisites

Before starting, confirm these values and replace `<initials>` and `<account-id>` everywhere in this guide:

* **AWS Region:** `US East (N. Virginia) us-east-1` (verify top-right corner on every service)
* **Execution Role:** `LabRole` (**NEVER** click "Create a new IAM role" — Learner Lab blocks IAM creation)
* **Lake Bucket:** `aeroforge-lake-<initials>-<account-id>`
* **Ops Bucket:** `aeroforge-ops-<initials>-<account-id>`
* **SNS Topic:** `aeroforge-alerts` (`arn:aws:sns:us-east-1:<account-id>:aeroforge-alerts`)
* **Standard Tags (apply to S3, Glue, EventBridge):**
  * `Project` = `AeroForge`
  * `Owner` = `<initials>`
  * `Environment` = `sandbox`
  * `CostCenter` = `MIS612`

---

## Stage 1 (Modules 0–1): S3 Buckets, Lifecycle Rules & SNS Alerts

### 1. Create the Two S3 Buckets
1. Go to **S3 → Create bucket** (Region: `us-east-1`).
2. Create **Lake Bucket**: `aeroforge-lake-<initials>-<account-id>`.
   * Keep **Block all public access** checked.
   * Enable **Bucket Versioning** (optional/recommended for raw immutability).
   * Keep **SSE-S3** default encryption enabled.
   * Add the 4 standard project tags.
3. Create **Ops Bucket**: `aeroforge-ops-<initials>-<account-id>` with the same security settings and tags.
4. Inside `aeroforge-ops-<initials>-<account-id>`, go to **Management → Lifecycle rules → Create lifecycle rule**:
   * Name: `expire-athena-results`
   * Prefix: `athena-results/`
   * Action: **Expire current versions of objects** after **7 days**.

### 2. Create and Subscribe to the SNS Topic
1. Go to **Amazon SNS → Topics → Create topic**.
2. Type: **Standard** | Name: `aeroforge-alerts`. Click **Create topic**.
3. Open `aeroforge-alerts` → **Create subscription**:
   * Protocol: **Email**
   * Endpoint: your email address
4. Open your email inbox and click **Confirm subscription** (Status must change to `Confirmed`).

---

## Stage 2 (Module 2): Raw Data Ingestion & `aeroforge-raw-validator` Lambda

### 1. Deploy `aeroforge-raw-validator`
1. Go to **Lambda → Functions → Create function** (`Author from scratch`).
   * Name: `aeroforge-raw-validator`
   * Runtime: `Python 3.12`
   * Execution role: **Use an existing role → `LabRole`**
2. Paste the full contents of `lambda/aeroforge_raw_validator.py` into `lambda_function.py` and click **Deploy**.
   * *Graded Note:* Complete the `TODO (Your turn)` block in `CONTRACTS["erp_gl_journal_lines"]` to check required non-blank columns in `validate_csv()`.
3. **Configuration → General configuration → Edit**:
   * Memory: `256 MB` | Timeout: `1 min 0 sec`
4. **Configuration → Environment variables → Edit**:
   * `OPS_BUCKET` = `aeroforge-ops-<initials>-<account-id>` *(no `s3://`)*
   * `SNS_TOPIC_ARN` = `arn:aws:sns:us-east-1:<account-id>:aeroforge-alerts`
5. **Add trigger** → **S3**:
   * Bucket: `aeroforge-lake-<initials>-<account-id>`
   * Event types: `All object create events`
   * Prefix: `raw/`

### 2. Upload the Raw Data Pack
1. Go to **S3 → `aeroforge-lake-<initials>-<account-id>` → Upload**.
2. Click **Add folder** and select `upload/raw/` from the kit.
3. Click **Upload**. Verify that `aeroforge-raw-validator` runs in CloudWatch Logs and writes JSON reports to `aeroforge-ops-<initials>-<account-id>/dq-reports/`.

---

## Stage 3 (Module 3): Weather Ingestion Lambda & Schedule

### 1. Deploy `aeroforge-ingest-weather`
1. Go to **Lambda → Functions → Create function** (`Author from scratch`).
   * Name: `aeroforge-ingest-weather` | Runtime: `Python 3.12` | Role: `LabRole`
2. Paste `lambda/aeroforge_ingest_weather.py` into `lambda_function.py` and click **Deploy**.
3. **Configuration → General configuration → Edit**: Memory `256 MB`, Timeout `1 min 0 sec`.
4. **Configuration → Environment variables**: Set `LAKE_BUCKET` = `aeroforge-lake-<initials>-<account-id>` (no `s3://`) and any date/plant variables required by the script header.
5. Run a manual **Test** (`{}`) and verify `.jsonl` files land in `s3://aeroforge-lake-<initials>-<account-id>/raw/external_weather/ingest_date=YYYY-MM-DD/`.

### 2. Create EventBridge Schedule (`aeroforge-daily-weather`)
1. Go to **EventBridge → Scheduler → Scheduled rules (legacy) → Create rule**.
2. Name: `aeroforge-daily-weather` | Schedule: `cron(0 6 * * ? *)` | Target: `aeroforge-ingest-weather`.
3. **Learner Lab Tip:** Uncheck **Use execution role (recommended)** so EventBridge does not try to create a new IAM role.
4. Take your screenshot showing `Enabled`, then click **Disable** to save lab budget.

---

## Stage 4 (Module 4a): AWS Glue Databases, Classifier & Raw Crawlers

### 1. Create the Three Glue Databases
Go to **AWS Glue → Data Catalog → Databases → Add database** and create:
1. `aeroforge_raw` (`AeroForge raw zone`)
2. `aeroforge_curated` (`AeroForge curated zone`)
3. `aeroforge_gold` (`AeroForge gold zone`)

### 2. Create the `aeroforge-csv` Classifier
Go to **AWS Glue → Data Catalog → Classifiers → Add classifier**:
* **Classifier name:** `aeroforge-csv`
* **Classifier type:** `CSV`
* **Column delimiter:** `Comma (,)`
* **Quote symbol:** `"`
* **Column headings:** `Has headings` *(prevents `col0`, `col1` column names on all-text CSVs like `master_suppliers`)*
* **Allow single column:** **unchecked**
* **Disable whitespace trimming:** **unchecked**

### 3. Create & Run `aeroforge-raw-crawler` (CSVs Only!)
> **Important Fix:** Do **not** include JSON folders (`external_weather/`, `market_prices_api/`) in this crawler. Custom classifiers run before Glue's built-in JSON scanner, so `aeroforge-csv` will misclassify `.jsonl` files as CSV and split them into multiple broken tables.

1. Go to **Data Catalog → Crawlers → Create crawler**.
2. **Name:** `aeroforge-raw-crawler` | Add the 4 standard tags.
3. **Data sources:** Add **12 separate S3 data sources** (one per CSV folder, each ending in `/`, `Crawl all sub-folders`):
   * `s3://aeroforge-lake-<initials>-<account-id>/raw/cmms_maintenance_orders/`
   * `s3://aeroforge-lake-<initials>-<account-id>/raw/erp_ap_invoices/`
   * `s3://aeroforge-lake-<initials>-<account-id>/raw/erp_gl_journal_lines/`
   * `s3://aeroforge-lake-<initials>-<account-id>/raw/finance_budget/`
   * `s3://aeroforge-lake-<initials>-<account-id>/raw/iot_telemetry_hourly/`
   * `s3://aeroforge-lake-<initials>-<account-id>/raw/master_machines/`
   * `s3://aeroforge-lake-<initials>-<account-id>/raw/master_materials/`
   * `s3://aeroforge-lake-<initials>-<account-id>/raw/master_parts/`
   * `s3://aeroforge-lake-<initials>-<account-id>/raw/master_plants/`
   * `s3://aeroforge-lake-<initials>-<account-id>/raw/master_suppliers/`
   * `s3://aeroforge-lake-<initials>-<account-id>/raw/mes_work_orders/`
   * `s3://aeroforge-lake-<initials>-<account-id>/raw/weather_sample/`
   *(Do NOT add `raw/dq_drill/`.)*
4. **Custom classifiers:** Add **`aeroforge-csv`**.
5. **IAM role:** `LabRole` | **Target database:** `aeroforge_raw` | **Frequency:** `On demand`.
6. **Advanced options:** Update table definition in Data Catalog; Ignore/Log deleted objects; Partition update = Inherit from table; **Create partition indexes automatically = unchecked**.
7. Create and **Run crawler**. Verify 12 CSV tables created and `master_suppliers` has real column names (`supplier_id`, `supplier_name`, `country`, `payment_terms`).

### 4. Create & Run `aeroforge-raw-json-crawler` (JSON Only)
1. **Create crawler** → Name: `aeroforge-raw-json-crawler` | Add the 4 standard tags.
2. **Data sources:** Add 2 S3 paths:
   * `s3://aeroforge-lake-<initials>-<account-id>/raw/external_weather/`
   * `s3://aeroforge-lake-<initials>-<account-id>/raw/market_prices_api/`
3. **Custom classifiers:** Leave **EMPTY**.
4. **IAM role:** `LabRole` | **Target database:** `aeroforge_raw` | **Frequency:** `On demand`.
5. Create and **Run crawler**. Verify **Tables (14)** total in `aeroforge_raw`, with `external_weather` and `market_prices_api` classified as **JSON** and `ingest_date` as a **Partition key** on `external_weather`.

---

## Stage 5 (Module 4b): Bronze-to-Silver Glue Spark Job & Curated Crawler

### 1. Create `aeroforge-bronze-to-silver`
1. Go to **AWS Glue → ETL jobs → Script editor**.
2. Engine: **Spark** | Options: **Upload script** → upload `glue/aeroforge_bronze_to_silver.py`.
3. **Graded Fix (`Your turn #1` — Temperature Standardization):** In the **Script** tab, replace the `temp_c` line inside `if ds == "iot_telemetry_hourly":` with:
```python
        clean = clean.withColumn(
            "temp_c",
            F.round(
                F.when(F.upper(F.col("temp_unit")) == "F", (F.col("temp") - 32.0) * 5.0 / 9.0)
                .otherwise(F.col("temp")),
                2,
            ),
        )
```
4. Configure **Job details**:
   * **Name:** `aeroforge-bronze-to-silver`
   * **IAM Role:** `LabRole`
   * **Type:** `Spark` | **Glue version:** `Glue 5.0` *(use `4.0` if 5.0 errors)* | **Language:** `Python 3`
   * **Worker type:** `G.1X` | **Automatically scale:** **unchecked** | **Requested number of workers:** `2`
   * **Job bookmark:** `Disable` | **Retries:** `0` | **Job timeout:** `30` minutes
   * **Use Glue data catalog as the Hive metastore:** **unchecked**
   * **Monitoring:** Check Job metrics, Job observability metrics, Continuous logging (leave Spark UI unchecked).
   * **Advanced properties:**
     * Script path: `s3://aeroforge-ops-<initials>-<account-id>/code/glue/`
     * Temporary path: `s3://aeroforge-ops-<initials>-<account-id>/glue-temp/`
     * **Job parameters:** Key = `--LAKE_BUCKET` | Value = `aeroforge-lake-<initials>-<account-id>` *(no `s3://`!)*
     * Add the 4 standard tags.
5. Click **Save**, then **Run**. Wait 2–4 minutes until Status = **`Succeeded`**.
6. Check **Output logs** for `[SILVER] SUMMARY dataset | rows_in | rows_out` and check S3 `curated/` for 14 folders (with `dt=YYYY-MM-DD/` partitions inside `iot_telemetry_hourly/`).

### 2. Create & Run `aeroforge-curated-crawler`
1. Go to **Data Catalog → Crawlers → Create crawler**.
2. **Name:** `aeroforge-curated-crawler` | Add the 4 standard tags.
3. **Data source:** Single S3 path `s3://aeroforge-lake-<initials>-<account-id>/curated/` (`Crawl all sub-folders`).
4. **Custom classifiers:** Leave **EMPTY**.
5. **IAM role:** `LabRole` | **Target database:** `aeroforge_curated` | **Frequency:** `On demand`.
6. **Advanced options:** Uncheck "Create a single schema for each S3 path"; set Table level = `3` (if shown); uncheck "Create partition indexes automatically".
7. Create and **Run crawler**. Verify **Tables (14)** appear in `aeroforge_curated` as `parquet`.

---

## Stage 6 (Module 5): Amazon Athena Exploration, Gold CTAS & Tasks T1–T6

### 1. Set Query Result Location
1. Open **Amazon Athena → Query editor → Settings → Manage**.
2. **Location of query result:** `s3://aeroforge-ops-<initials>-<account-id>/athena-results/`
3. Click **Save**.

### 2. Explore Queries (`sql/athena_01_explore.sql`)
Run A1–A7 and B1–B4 one statement at a time, recording **Data scanned** for **A5**, **B1**, and **C1**.

> **Fix for Query A6 (`HIVE_CURSOR_ERROR` on multi-line JSON):**
> Glue's default `JsonSerDe` cannot read pretty-printed multi-line JSON, and Ion parses numbers as `decimal`. Run these two statements before A6:
```sql
DROP TABLE IF EXISTS aeroforge_raw.market_prices_api;
```
```sql
CREATE EXTERNAL TABLE aeroforge_raw.market_prices_api (
  note string,
  records array<struct<
    `date`: string,
    commodity: string,
    usd_per_kg: decimal(12,4)
  >>
)
STORED AS ION
LOCATION 's3://aeroforge-lake-<initials>-<account-id>/raw/market_prices_api/';
```
Then run A6 normally.

### 3. Build & Query Gold Tables (`sql/athena_02_build_gold.sql`)
1. Replace `<LAKE_BUCKET>` with `aeroforge-lake-<initials>-<account-id>` in **G1** and **G2**.
2. Run **G0**, **G1** (`fact_machine_daily`), and **G2** (`gold_budget_vs_actual`) one at a time. *(No Gold crawler is needed—CTAS registers tables automatically.)*
3. Run **C1** (plant scorecard), **C2** (vibration watchlist — flags `WIC-CNC-02` at `2.46x`), and **C3** (8 SOP-FIN-003 budget variances).

### 4. Graded Tasks T1–T6 (`sql/athena_03_your_turn.sql`)
Capture the SQL, result screenshot, and **Data scanned** for each:

* **T1 (Purchase Price Variance):**
```sql
SELECT s.supplier_id, s.supplier_name, m.material_id, m.material_name, i.currency,
       SUM(i.qty) AS total_qty, ROUND(AVG(i.unit_price), 4) AS avg_actual_price,
       m.std_price_usd,
       ROUND(SUM((i.unit_price - m.std_price_usd) * i.qty), 2) AS ppv_usd
FROM aeroforge_curated.erp_ap_invoices i
JOIN aeroforge_curated.master_materials m ON m.material_id = i.material_id
JOIN aeroforge_curated.master_suppliers s ON s.supplier_id = i.supplier_id
GROUP BY 1, 2, 3, 4, 5, 8
ORDER BY ppv_usd DESC;
```

* **T2 (Maintenance Cost & Downtime — Preventive vs. Corrective):**
```sql
SELECT machine_id, type, COUNT(*) AS order_count,
       ROUND(SUM(downtime_hours), 1) AS total_downtime_hours,
       ROUND(SUM(labor_cost_usd + parts_cost_usd), 2) AS total_maint_cost_usd,
       ROUND(MAX(labor_cost_usd + parts_cost_usd), 2) AS max_single_event_usd
FROM aeroforge_curated.cmms_maintenance_orders
GROUP BY machine_id, type
ORDER BY total_maint_cost_usd DESC;
```

* **T3 (10-Day Vibration Lead-Up Before Worst Corrective Event):**
```sql
WITH top_event AS (
    SELECT maint_order_id, machine_id, CAST(opened AS date) AS opened_date,
           downtime_hours, labor_cost_usd + parts_cost_usd AS event_cost_usd
    FROM aeroforge_curated.cmms_maintenance_orders
    WHERE UPPER(type) = 'CORRECTIVE'
    ORDER BY (labor_cost_usd + parts_cost_usd) DESC
    LIMIT 1
)
SELECT f.day, f.machine_id, e.maint_order_id, e.opened_date, e.downtime_hours,
       e.event_cost_usd, f.max_vibration_mm_s, f.baseline_vibration_mm_s, f.vibration_ratio,
       CASE WHEN f.vibration_ratio >= 1.5 THEN 'ALERT (>=1.5x)' ELSE 'NORMAL' END AS status
FROM aeroforge_gold.fact_machine_daily f
JOIN top_event e
  ON f.machine_id = e.machine_id
 AND f.day BETWEEN DATE_ADD('day', -10, e.opened_date) AND e.opened_date
ORDER BY f.day;
```

* **T4 (Duplicate Supplier Invoices):**
```sql
SELECT supplier_id, supplier_invoice_no, COUNT(*) AS invoice_count,
       ARRAY_JOIN(ARRAY_AGG(invoice_id ORDER BY invoice_id), ', ') AS invoice_ids,
       MIN(currency) AS currency, MIN(amount) AS single_invoice_amount,
       SUM(amount) AS total_billed_amount,
       SUM(amount) - MIN(amount) AS duplicate_exposure_amount
FROM aeroforge_curated.erp_ap_invoices
GROUP BY supplier_id, supplier_invoice_no
HAVING COUNT(*) > 1
ORDER BY duplicate_exposure_amount DESC;
```

* **T5 (GL-to-Budget Reconciliation — Unbudgeted Actuals):**
```sql
WITH gl_sep AS (
    SELECT COALESCE(cost_center, '(BLANK)') AS cost_center,
           COALESCE(gl_account, '(BLANK)')  AS gl_account,
           MAX(account_name) AS account_name, COUNT(*) AS line_count,
           SUM(amount_usd) AS actual_usd
    FROM aeroforge_curated.erp_gl_journal_lines
    WHERE posting_date BETWEEN DATE '2026-09-01' AND DATE '2026-09-30'
    GROUP BY 1, 2
)
SELECT g.cost_center, g.gl_account, g.account_name, g.line_count, g.actual_usd
FROM gl_sep g
LEFT JOIN aeroforge_curated.finance_budget b
  ON b.cost_center = g.cost_center AND b.gl_account = g.gl_account
WHERE b.cost_center IS NULL
ORDER BY ABS(g.actual_usd) DESC;
```

* **T6 (Custom Gold Table CTAS — `fact_scrap_cost`):**
```sql
CREATE TABLE aeroforge_gold.fact_scrap_cost
WITH (format = 'PARQUET', write_compression = 'SNAPPY',
      external_location = 's3://aeroforge-lake-<initials>-<account-id>/gold/fact_scrap_cost/') AS
SELECT w.start_date AS day, w.plant_id, w.machine_id, m.cost_center,
       w.part_id, p.part_name, p.program,
       SUM(w.qty_completed) AS qty_completed, SUM(w.qty_scrap) AS qty_scrap,
       p.std_cost_usd, ROUND(SUM(w.qty_scrap * p.std_cost_usd), 2) AS scrap_cost_usd
FROM aeroforge_curated.mes_work_orders w
JOIN aeroforge_curated.master_parts p    ON p.part_id = w.part_id
JOIN aeroforge_curated.master_machines m ON m.machine_id = w.machine_id
GROUP BY 1, 2, 3, 4, 5, 6, 7, 10;
```

---

## Stage 7 (Modules 6–7): Daily Brief, Ops Dashboard, Alarms & Fire Drill

### 1. Deploy & Test `aeroforge-daily-brief` Lambda
1. Create Lambda `aeroforge-daily-brief` (`Python 3.12`, `LabRole`, Memory `256 MB`, Timeout `3 min 0 sec`).
2. Paste `lambda/aeroforge_daily_brief.py`.
3. **Important SQL Bug Fix:** In the 4th query (`variance`), qualify the table with alias `g` so `ABS()` uses the numeric column instead of the `varchar` alias:
```sql
        SELECT g.cost_center, g.account_name,
               CAST(ROUND(g.variance_usd, 0) AS varchar) AS variance_usd,
               CAST(ROUND(g.variance_pct * 100, 1) AS varchar) AS variance_pct
        FROM gold_budget_vs_actual g
        WHERE g.review_flag <> 'OK'
        ORDER BY ABS(g.variance_usd) DESC
        LIMIT 5
```
4. **Environment variables:**
   * `GOLD_DB` = `aeroforge_gold`
   * `ATHENA_OUTPUT` = `s3://aeroforge-ops-<initials>-<account-id>/athena-results/`
   * `OPS_BUCKET` = `aeroforge-ops-<initials>-<account-id>` *(no `s3://`)*
   * `SNS_TOPIC_ARN` = `arn:aws:sns:us-east-1:<account-id>:aeroforge-alerts`
   * `VIBRATION_RATIO_ALERT` = `1.5`
   * `LOOKBACK_DAYS` = `30`
5. Click **Deploy**, run a manual **Test** (`{}`), and verify:
   * Response: `{"as_of": "2026-09-30", "watchlist": 1, "variance_flags": 5}`
   * Brief email arrives in inbox and `.txt` report lands in `ops-bucket/reports/`.
6. Create EventBridge schedule `aeroforge-daily-brief` at `cron(30 6 * * ? *)` (uncheck "Use execution role"), take a screenshot, then **Disable** it.

### 2. Import the CloudWatch Dashboard (`AeroForge-Ops`)
1. Go to **CloudWatch → Dashboards → Create dashboard** → Name: `AeroForge-Ops` → Cancel the widget popup.
2. Click **Actions → View/edit source**, paste `cloudwatch/aeroforge_ops_dashboard.json`, click **Update**, and click **Save**.

### 3. Create the 4 CloudWatch Alarms
In **CloudWatch → Alarms → All alarms → Create alarm** (`Sum`, `5 minutes`, `>= 1`, `1 of 1`, Missing data = `Treat missing data as good (not breaching)`):
1. `aeroforge-dq-issues`: `AeroForge/DataQuality` → `Metrics with no dimensions` → `DQIssues` → Alarm action: `aeroforge-alerts`.
2. `aeroforge-raw-validator-errors`: `AWS/Lambda` → `By Function Name` → `Errors` → Alarm + OK actions: `aeroforge-alerts`.
3. `aeroforge-ingest-weather-errors`: same as above.
4. `aeroforge-daily-brief-errors`: same as above.

### 4. Create EventBridge Rule `aeroforge-glue-job-failed` & Fix SNS Access Policy
1. Go to **EventBridge → Default event bus → Rules → Create rule** (`Rule with an event pattern`).
2. Name: `aeroforge-glue-job-failed` | Custom pattern:
```json
{
  "source": ["aws.glue"],
  "detail-type": ["Glue Job State Change"],
  "detail": {
    "state": ["FAILED", "TIMEOUT", "ERROR"],
    "jobName": [{"prefix": "aeroforge-"}]
  }
}
```
3. Target: **SNS topic** → `aeroforge-alerts` → **Additional settings → Input transformer**:
   * Input path: `{"job":"$.detail.jobName","state":"$.detail.state","run":"$.detail.jobRunId","msg":"$.detail.message"}`
   * Template: `"Glue job <job> ended in state <state>. Run id: <run>. Message: <msg>"`
4. **SNS Access Policy Fix (Avoids `Policy statement action out of service scope!` error):**
   Go to **SNS → Topics → `aeroforge-alerts` → Edit → Access policy** and ensure both `events.amazonaws.com` and `cloudwatch.amazonaws.com` are allowed using explicit SNS actions (not `SNS:*`):
```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "OwnerFullAccess",
      "Effect": "Allow",
      "Principal": {"AWS": "*"},
      "Action": [
        "SNS:GetTopicAttributes", "SNS:SetTopicAttributes", "SNS:AddPermission",
        "SNS:RemovePermission", "SNS:DeleteTopic", "SNS:Subscribe",
        "SNS:ListSubscriptionsByTopic", "SNS:Publish"
      ],
      "Resource": "arn:aws:sns:us-east-1:<account-id>:aeroforge-alerts",
      "Condition": {"StringEquals": {"AWS:SourceOwner": "<account-id>"}}
    },
    {
      "Sid": "AllowEventBridge",
      "Effect": "Allow",
      "Principal": {"Service": "events.amazonaws.com"},
      "Action": "sns:Publish",
      "Resource": "arn:aws:sns:us-east-1:<account-id>:aeroforge-alerts"
    },
    {
      "Sid": "AllowCloudWatchAlarms",
      "Effect": "Allow",
      "Principal": {"Service": "cloudwatch.amazonaws.com"},
      "Action": "sns:Publish",
      "Resource": "arn:aws:sns:us-east-1:<account-id>:aeroforge-alerts"
    }
  ]
}
```

### 5. Run the Data-Quality Fire Drill
1. In **S3 → `aeroforge-lake-<initials>-<account-id>` → `raw/` → Upload → Add folder**, upload `test_data/dq_drill/`.
2. Confirm all 4 signals:
   * **CloudWatch Logs (`aeroforge-raw-validator`):** `validation_result` with `"status": "WARN"` and `"dataset": "dq_drill"`.
   * **Email:** `[AeroForge DQ] WARN dq_drill` arrives in inbox.
   * **Dashboard (`AeroForge-Ops`):** `dq_drill` bar appears in `Data quality issues by dataset` and `WARN` row appears in `Latest raw-file validations`.
   * **Alarm:** `aeroforge-dq-issues` transitions to **`In alarm`** and sends a CloudWatch Alarm email.

---

## Budget & End-of-Session Checklist

* **Disable** both cron schedules: `aeroforge-daily-weather` and `aeroforge-daily-brief`.
* **Leave Enabled** (all $0.00 while idle): `aeroforge-glue-job-failed`, S3 `raw/` trigger, 4 CloudWatch alarms, and `AeroForge-Ops` dashboard.
* **Confirm** all 3 Glue crawlers are `On demand` and no Glue Spark job is `Running`.
* **Click "End Lab"** on Vocareum when done — **NEVER click "Reset"** before grading!