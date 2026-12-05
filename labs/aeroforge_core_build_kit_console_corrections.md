# AeroForge Core Build — Console-Only Corrections & Learner Lab Notes

Use this sheet alongside the instructor's Core Build Kit and the `*_corrected` files. These are the **AWS Management Console** adjustments we had to make in the AWS Academy Learner Lab (`us-east-1`, `LabRole`) that are not captured by editing a single kit script.

---

## 1. AWS Glue: Isolate JSON Folders Into a Second Raw Crawler (`aeroforge-raw-json-crawler`)

* **Where it happens:** Module 4 (Step 4 — Raw Zone Crawler)
* **What goes wrong:** Custom classifiers run before Glue's built-in JSON scanner. If `aeroforge-raw-crawler` (which has `aeroforge-csv` attached) crawls `raw/external_weather/` or `raw/market_prices_api/`, Glue reads the commas inside the `.jsonl` files as CSV columns, misclassifies them as `CSV`, and splits `external_weather` into six broken `weather_okc_*`, `weather_qro_*`, and `weather_wic_*` tables (19 tables total instead of 14).
* **Console fix:**
  1. In **`aeroforge-raw-crawler`**, add **only the 12 CSV dataset folders** as separate S3 data sources (keep `aeroforge-csv` attached). Do **not** include `raw/external_weather/`, `raw/market_prices_api/`, or `raw/dq_drill/`.
  2. Create a second crawler named **`aeroforge-raw-json-crawler`**:
     * **Data sources:** `s3://<LAKE_BUCKET>/raw/external_weather/` and `s3://<LAKE_BUCKET>/raw/market_prices_api/`
     * **Custom classifiers:** Leave **EMPTY** (forces Glue's built-in JSON classifier to run).
     * **IAM role:** `LabRole` | **Target database:** `aeroforge_raw` | **Frequency:** `On demand` | **Tags:** same 4 project tags.
  3. Run both crawlers and verify **`aeroforge_raw`** has exactly **14 tables**, with `external_weather` and `market_prices_api` classified as **JSON** and `ingest_date` listed as a **Partition key** on `external_weather`.
* **Clean-up note:** Because `scripts/cleanup.sh` only knows about `aeroforge-raw-crawler` and `aeroforge-curated-crawler`, remember to manually delete **`aeroforge-raw-json-crawler`** in the Glue Console when tearing down after grading.

---

## 2. AWS Glue: Console Checkboxes to Leave Unchecked

* **Where it happens:** Module 4 (Classifier, Crawlers, and Spark ETL Job)
* **Exact settings to verify:**
  * **CSV Classifier (`aeroforge-csv`):** Leave **Allow single column** and **Disable whitespace trimming before identifying column values** **unchecked**.
  * **All Crawlers:** Leave **Create partition indexes automatically** and **Create a single schema for each S3 path** **unchecked**.
  * **Spark ETL Job (`aeroforge-bronze-to-silver`):**
    * Leave **Use Glue data catalog as the Hive metastore** **unchecked** (the script reads/writes S3 paths directly).
    * Leave **Automatically scale the number of workers** **unchecked** (cap at `2 x G.1X` workers, `0` retries, `30`-minute timeout).
    * Set **Script path** to `s3://<OPS_BUCKET>/code/glue/` and **Temporary path** to `s3://<OPS_BUCKET>/glue-temp/` so Glue does not try to auto-create an `aws-glue-assets-*` bucket.
    * If **Glue 5.0** errors in your lab session, switch **Glue version** to **Glue 4.0**.

---

## 3. Amazon EventBridge: Avoid IAM Role Creation & Pause Cron Rules

* **Where it happens:** Module 3 (`aeroforge-daily-weather`) and Module 6 (`aeroforge-daily-brief`)
* **What goes wrong:** Learner Lab blocks creating new IAM roles, and leaving daily cron schedules enabled can run unattended.
* **Console fix:**
  1. When creating scheduled rules under **EventBridge → Scheduler → Scheduled rules (legacy)**, **uncheck `Use execution role (recommended)`** (if the console forces a role, pick existing **`LabRole`**).
  2. Immediately after verifying/screenshotting `aeroforge-daily-weather` and `aeroforge-daily-brief` in `Enabled` state, click **Disable** on both rules to protect your lab budget.
  3. Leave **`aeroforge-glue-job-failed`** **Enabled**—it is event-driven and costs `$0.00` while idle.

---

## 4. Amazon SNS: Manually Verify Topic Access Policy (`aeroforge-alerts`)

* **Where it happens:** Module 7 (CloudWatch Alarms & Glue Failure Rule)
* **What goes wrong:** Creating the EventBridge rule or CloudWatch alarms in the console may not automatically add `cloudwatch.amazonaws.com` (or `events.amazonaws.com`) to `aeroforge-alerts`. Pasting `"Action": "SNS:*"` from `scripts/monitoring_setup.sh` into the console fails with `Invalid parameter: Policy statement action out of service scope!`.
* **Console fix:**
  1. Open **SNS → Topics → `aeroforge-alerts` → Edit → Access policy**.
  2. Replace `"Action": "SNS:*"` with the explicit 8 topic actions (`SNS:GetTopicAttributes`, `SNS:SetTopicAttributes`, `SNS:AddPermission`, `SNS:RemovePermission`, `SNS:DeleteTopic`, `SNS:Subscribe`, `SNS:ListSubscriptionsByTopic`, `SNS:Publish`) and include both `"Service": "events.amazonaws.com"` and `"Service": "cloudwatch.amazonaws.com"` with `"Action": "sns:Publish"` (exact policy is in `monitoring_setup_corrected.sh`).

---

## 5. CloudWatch Alarm (`aeroforge-dq-issues`): Use "Metrics With No Dimensions"

* **Where it happens:** Module 7 (Data-Quality Alarm & Fire Drill)
* **What goes wrong:** Selecting a specific `Dataset` dimension when creating `aeroforge-dq-issues` stops the alarm from firing when `dq_drill` is uploaded.
* **Console fix:** Under **Select metric → `AeroForge/DataQuality`**, choose **`Metrics with no dimensions` → `DQIssues`** (`Sum`, `5 minutes`, `>= 1`, `1 of 1`, missing data = `notBreaching`).