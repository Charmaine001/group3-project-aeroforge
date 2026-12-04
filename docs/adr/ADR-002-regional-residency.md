# ADR-002: Regional Topology and Mexico Data Residency

**Owner:** Umar | **Status:** Proposed | **Revised:** 11-30-2026 

**Scope:** Part 1 AWS enterprise design; Part 2 cross-cloud residency

## Context and options

AeroForge must keep Mexico HR/payroll in-country, restrict TALON technical data to US regions and authorized US persons, and consolidate finance by 07:00 CT without a third persisted Gold copy. US-only hosting violates Mexico residency; Mexico-only hosting violates TALON isolation. A split regional topology preserves both boundaries at the cost of additional governance and infrastructure.

## Decision

Select `us-east-1` for shared analytics and `us-west-2` for US disaster recovery, aligned with ADR-001/003 and the logical/network diagrams. Keep QRO restricted workforce data in a dedicated `mx-central-1` account with KMS CMK #3; isolate TALON in the US account with CMK #2. The original `master/plants/plants.csv` metadata lists `us-east-2` for WIC/OKC; reconcile this with the selected design rather than silently changing source data.

| Data class (actual Data Pack fields) | Placement and export rule |
|---|---|
| QRO workforce: MES `operator_id`, quality `inspector_id`, CMMS `technician_notes`, GL `description`/`reference` | Retain restricted identifiers/text in Mexico; strip or redact before approved operational exports. No HR/payroll files are supplied. |
| QRO finance: `company_code=AFC-MX`, `currency=MXN`, `source_system=PAYROLL` | 906 QRO GL lines, including 6 payroll-source lines. Only approved de-identified rollups by period/account/cost center leave Mexico; reconcile and convert MXN to USD in shared Gold. |
| Commercial telemetry/MES | Classify locally using `plant_id`, `work_order_id` and part/program joins; send approved nonpersonal data to US ingestion. Block unknown classifications. |
| TALON: `program=TALON` or `export_controlled=Y` | Original MES contains 298 QRO TALON orders. Hold conflicting records for authorized export-control review; do not assume direct US routing makes QRO processing lawful. No shared-agent or cross-cloud access. |

## Controls, consequences and verification

- Mexico: opt-in region, three AZs; regional S3, KMS, Glue, Athena, Lake Formation and Lambda endpoints verified. Use least privilege, account-specific SCPs, KMS/bucket policies, local export approval and audit logs. Keep restricted data out of tags and shared logs; deny cross-border replication. Keep backups and recovery in-country; a regional outage remains a residual risk.
- Part 2 reads approved commercial S3 Gold Iceberg only. Mexico Central is listed for Fabric, Databricks and Snowflake on Azure; feature/tenant metadata residency requires separate validation. No US shortcuts to restricted Mexican storage; disable cross-region inference for restricted workloads. Keep US analytics/ML placement as a design choice, not a claim of Mexican service unavailability.
- Price regional storage, keys, processing, connectivity and approved egress in Luke's 3-/12-plant estimates. Security/legal owners must approve export classification and test deny/restore controls before deployment.

**Sources (checked 2026-12-04):** Part 1/2 briefs, original Data Pack dictionary and CSVs, ADR-001/003, team walkthrough/security design; [AWS regions](https://docs.aws.amazon.com/global-infrastructure/latest/regions/aws-regions.html), [S3](https://docs.aws.amazon.com/general/latest/gr/s3.html), [KMS](https://docs.aws.amazon.com/general/latest/gr/kms.html), [Glue](https://docs.aws.amazon.com/general/latest/gr/glue.html), [Athena](https://docs.aws.amazon.com/general/latest/gr/athena.html), [Lake Formation](https://docs.aws.amazon.com/general/latest/gr/lake-formation.html), [Lambda](https://docs.aws.amazon.com/general/latest/gr/lambda-service.html), [Fabric](https://learn.microsoft.com/en-us/fabric/admin/region-availability), [Databricks](https://learn.microsoft.com/en-us/azure/databricks/resources/supported-regions), [Snowflake](https://docs.snowflake.com/en/user-guide/intro-regions), [Fabric metadata](https://learn.microsoft.com/en-us/fabric/admin/service-admin-premium-multi-geo), [Cortex inference](https://docs.snowflake.com/en/user-guide/snowflake-cortex/cross-region-inference).

**AI use:** Original draft used Claude; ChatGPT assisted revision, CSV checks and vendor-document review. Design only; no deployed controls or legal certification claimed.
