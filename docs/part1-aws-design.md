AeroForge – Part 1: AWS Data Architecture and Analytics Design

 1. Overview

AeroForge is developing a cloud-based data platform to integrate manufacturing, finance, maintenance, supplier, telemetry, and external datasets into a unified analytical environment.

The objective is to enable reliable plant-to-P&L traceability, operational performance analytics, and governed AI/ML use cases.

The architecture uses Amazon S3 as the central data lake, AWS Glue for data cataloging and transformation, Amazon Athena for exploratory analysis, and Amazon Redshift for curated analytical serving.

The platform is designed to support current operations across Wichita, Oklahoma City, and Querétaro while accommodating future plant expansion.

2. Business Objectives

The platform must:

- Integrate ERP, MES, CMMS, telemetry, finance, and external datasets.
- Provide reliable financial and operational reporting.
- Enable budget-versus-actual analysis.
- Support scrap, downtime, maintenance, and supplier-cost analytics.
- Preserve lineage from source records to analytical outputs.
- Enforce data governance and export-control requirements.
- Support scalable BI, analytics, and machine-learning workloads.

 3. Data Sources

The supplied AeroForge Data Pack includes:

| File | Description |
|---|---|
| plants.csv | Plant master information |
| machines.csv | Machine master information |
| parts.csv | Manufacturing parts and program information |
| materials.csv | Material master and standard prices |
| suppliers.csv | Supplier master information |
| telemetry_hourly.csv | Machine-level hourly telemetry |
| mes_work_orders.csv | Production work orders and quantities |
| cmms_maintenance_orders.csv | Maintenance orders and downtime |
| erp_ap_invoices.csv | Supplier invoices and procurement amounts |
| erp_gl_journal_lines.csv | General ledger journal lines |
| finance_budget_sep2026.csv | Monthly financial budgets |
| weather_daily_sample.csv | Daily weather by plant |
| market_prices_api_sample.json | External market-price data |
| SOP documents | Operational and governance procedures |

The supplied Data Pack is a simplified dataset. Field definitions and relationships must be reconciled against the repository's official DATA_DICTIONARY.md before final approval.

4. AWS Architecture

4.1 Data Ingestion

Sources include ERP, MES, CMMS, telemetry, finance, and external APIs.

Potential ingestion services:

- AWS Glue
- Amazon Kinesis Data Streams
- Amazon Data Firehose
- AWS Lambda
- Amazon EventBridge
- AWS Step Functions

Batch and streaming ingestion should be selected according to source characteristics and latency requirements.

 4.2 Storage

Amazon S3 provides the central data lake.

The lake follows a medallion architecture:

- Bronze: raw source data.
- Silver: validated and standardized data.
- Gold: governed analytical datasets.

 4.3 Data Catalog and Processing

AWS Glue provides:

- Data cataloging.
- Schema discovery.
- ETL processing.
- Transformation orchestration integration.
- Dataset metadata.

AWS Lambda may support lightweight event-driven validation and processing.

AWS Step Functions may coordinate multi-stage workflows.

4.4 Query and Analytics

Amazon Athena supports ad hoc queries against suitable S3 datasets.

Amazon Redshift provides optimized analytical serving for curated dimensional datasets and repeated reporting workloads.

Amazon SageMaker supports governed ML workflows.

Amazon Bedrock and AgentCore may support AI assistants and agent workflows where access controls and data residency requirements permit.

 4.5 Monitoring

Amazon CloudWatch supports monitoring and alerting.

AWS CloudTrail provides audit visibility for AWS API activity.

Amazon SNS may distribute operational alerts.

 5. Medallion Architecture

 Bronze Layer

Purpose: Preserve source data and enable replay and audit.

Responsibilities:

- Retain source payloads.
- Record ingestion timestamp and batch ID.
- Preserve source lineage.
- Avoid destructive source transformations.
- Restrict access to sensitive information.
- Support ingestion recovery.

Proposed logical prefixes:

- plants
- machines
- parts
- materials
- suppliers
- telemetry_hourly
- mes_work_orders
- cmms_maintenance_orders
- erp_ap_invoices
- erp_gl_journal_lines
- finance_budget
- weather_daily
- market_prices
- sop

These are proposed logical prefixes, not confirmed existing folders in the source ZIP.

 Silver Layer

Purpose: Provide validated and standardized datasets.

Responsibilities:

- Schema validation.
- Type standardization.
- Duplicate detection.
- Missing-value handling.
- Referential integrity validation.
- Unit normalization.
- Timestamp normalization.
- Data quality logging.
- Quarantine invalid records.

The Silver layer contains curated versions of each source dataset.

Gold Layer

Purpose: Provide trusted datasets for finance, operations, and analytics.

Gold datasets support:

- Budget versus actual.
- Plant-level cost analysis.
- Scrap and quality analytics.
- Machine downtime.
- Maintenance costs.
- Supplier price variance.
- Production performance.
- Governed ML and AI consumption.

Amazon Redshift may contain optimized serving models derived from Gold data. S3 Gold remains the governed lake layer.

 6. Data Quality

The Data Pack indicates that duplicates, missing values, hidden events, and unit mismatches may occur.

The processing pipeline must:

- Detect duplicate business keys.
- Quarantine invalid mandatory identifiers.
- Validate date and timestamp formats.
- Validate numerical values and currency.
- Normalize measurement units.
- Check referential integrity.
- Record rejected and corrected records.
- Preserve auditability of data quality decisions.

Telemetry temperature must be interpreted using the source temp_unit field.

Records must not be silently removed merely because they appear unusual. Operational and financial anomalies require investigation.

 7. Proposed Dimensional Model

 FactProductionWorkOrder

Grain: One row per production work order.

Measures:

- planned_qty
- qty_completed
- qty_scrap
- planned_hours
- run_hours

Dimensions:

- Plant
- Machine
- Part
- Date

 FactTelemetryHourly

Grain: One row per machine per timestamp/hour.

Measures:

- spindle_rpm
- vibration_mm_s
- temp
- power_kw

Dimensions:

- Machine
- Date
- Time

FactMaintenanceOrder

Grain: One row per maintenance order.

Measures:

- downtime_hours
- labor_cost_usd
- parts_cost_usd

Dimensions:

- Machine
- Date

 FactAPInvoice

Grain: One row per AP invoice.

Measures:

- qty
- unit_price
- amount

Dimensions:

- Supplier
- Material
- Plant
- Date

 FactGLJournalLine

Grain: One row per GL journal line.

Measure:

- amount_usd

Dimensions:

- Cost Center
- GL Account
- Date

 FactBudget

Grain: One row per fiscal month, cost center, and GL account.

Measure:

- budget_usd

Dimensions:

- Cost Center
- GL Account
- Date

 FactWeatherDaily

Grain: One row per plant per date.

Measures:

- temp_max_c
- precip_mm

Dimensions:

- Plant
- Date

 FactMarketPrice

Grain: One row per commodity per date, subject to confirmation of the actual JSON schema.

Measure:

- Commodity price

Dimensions:

- Commodity
- Date

8. Dimensions

 DimPlant

- plant_key
- plant_id
- plant_name
- country
- currency
- timezone
- lat
- lon

 DimMachine

- machine_key
- machine_id
- plant_id
- machine_type
- line_id
- criticality
- cost_center
- install_year

 DimPart

- part_key
- part_id
- part_name
- program
- customer
- material_id
- std_cost_usd

### DimMaterial

- material_key
- material_id
- material_name
- uom
- std_price_usd
- supplier_id

 DimSupplier

- supplier_key
- supplier_id
- supplier_name
- country
- payment_terms

 DimDate

- date_key
- calendar_date
- day
- month
- quarter
- year
- fiscal_month

 DimCostCenter

- cost_center_key
- cost_center

 DimGLAccount

- gl_account_key
- gl_account
- account_name

 9. Relationships

- Plant to Machine: one-to-many.
- Plant to Production Work Order: one-to-many.
- Machine to Telemetry: one-to-many.
- Machine to Maintenance Order: one-to-many.
- Part to Production Work Order: one-to-many.
- Supplier to AP Invoice: one-to-many.
- Material to AP Invoice: one-to-many.
- Cost Center to GL Journal Line: one-to-many.
- GL Account to GL Journal Line: one-to-many.
- Cost Center to Budget: one-to-many.
- GL Account to Budget: one-to-many.
- Plant to Weather: one-to-many.
- Date to time-based facts: one-to-many.

The relationships must be validated against the official data dictionary.

 10. Analytical Metrics

 Scrap Rate

Scrap Rate = qty_scrap / (qty_completed + qty_scrap)

The denominator and definition must be validated with the project business owner.

Budget Variance

Budget Variance = Actual Amount - Budget Amount

Actual and budget must align by fiscal period, cost center, and GL account.

 Purchase Price Variance

PPV = (Actual Unit Price - Standard Unit Price) × Quantity

Currency and unit-of-measure normalization must occur before calculating PPV.

 Maintenance Cost

Maintenance Cost = Labor Cost + Parts Cost

 OEE-Related Analysis

Production and telemetry data can support selected operational efficiency indicators. A complete OEE calculation requires validated availability, performance, and quality definitions.

 11. Finance Traceability

The architecture aims to connect financial results with operational drivers.

Potential traceability:

GL Account → Cost Center → Plant/Machine → Production and Maintenance Activity

AP Invoice → Supplier → Material → Part/Production

However, the supplied Data Pack does not prove a direct mapping from every GL journal line to an individual work order, machine, or invoice.

The source_ref field must be investigated and reconciled before asserting complete invoice-to-machine lineage.

 12. Security and Governance

- Apply least-privilege IAM roles.
- Use Lake Formation for governed lake access.
- Encrypt data at rest with AWS KMS.
- Enforce TLS for data in transit.
- Maintain CloudTrail audit logging.
- Apply access controls to export-controlled datasets.
- Keep TALON-controlled data in approved U.S. regions.
- Restrict TALON access to authorized U.S. persons.
- Prevent unauthorized AI or external API access to controlled data.
- Maintain source lineage and transformation history.

 13. Conclusion

The proposed AWS architecture provides a scalable and governed foundation for AeroForge's financial and operational analytics.

S3 serves as the central data lake, Glue supports cataloging and transformation, Athena enables exploratory analysis, and Redshift supports optimized analytical serving.

The dimensional model enables cross-domain reporting while preserving source lineage and explicitly identifying relationships that require further validation.
