# AeroForge Part 1 Agent Design Specification

**Contributor:** Wali, AI Agents and Ontology
**Status:** Draft for team review; enterprise design, not deployed
**Date:** 2026-12-02
**Companion:** [Umar's ML specification](AeroForge_ML_Spec.md)

## Purpose and architecture

Provide four agents that answer operational and finance questions using authorized evidence. Application-defined orchestration runs on Amazon Bedrock AgentCore Runtime. Gateway exposes controlled tools; Identity handles supported credentials; Memory retains scoped conversation context; Observability traces execution. AgentCore hosts the application; it does not automatically supply these four business agents or their authorization policies. [1–3]

The Supervisor delegates to Maintenance Advisor, Variance Analyst, and Supply & Cost. Agents consume Umar's approved risk scores, anomaly outputs, energy forecasts and variance calculations. They do not train these models. Critical alarms retain a separate deterministic streaming path; LLM latency must not gate the under-60-second alert requirement.

The pilot uses commercial Wichita, Oklahoma City and approved Querétaro data, with plant-scoped access and headroom for twelve plants. The input contracts below now use the supplied DATA_DICTIONARY.md, CSV headers, Glue SCHEMAS and three SOP files. Enterprise-only adapters and fields are explicitly distinguished from the supplied sandbox outputs. TALON and Mexico payroll/HR are excluded from the shared deployment, including prompts, documents, memory and traces. Future restricted agents require separately approved accounts, regions, models, identities and stores. These technical proposals do not establish legal compliance.

## Data Pack contracts and SOP grounding

The supplied history has **24 machines, 207,955 delivered telemetry rows and 207,360 distinct event_id values**, at five-minute intervals for September 2026. These sample counts do not replace the enterprise design of 2,400 machines, approximately 480 events/second average and 20,000/second burst. Local measured mean serialized UTF-8 event size is **487.984 bytes excluding newline** (p95 497 bytes), not the previous 1 KB planning input. This is the historical file payload, not a measurement of live simulator traffic or billable transport overhead. Evidence and reproducible audit: `labs/wali/evidence/local-data-audit.json` and `labs/wali/code/scripts/audit_datapack.py`.

| Agent tool | Actual inputs and source fields | Derived outputs and constraints |
|---|---|---|
| `get_machine_health(machine_id, as_of)` | `raw/iot_telemetry/`: `event_id`, `machine_id`, `plant_id`, `event_ts`, `ingest_ts`, `status`, `alarm_code`, `temp_unit`, `metrics.vibration_mm_s`, `metrics.temperature`, `metrics.pressure_bar`, `gateway.gateway_id`, `gateway.firmware` | Normalize temperature before thresholds; use `fact_machine_health_hourly.event_hour`, `avg_vibration`, `max_vibration`, `avg_temperature_c`, `min_pressure_bar`, `alarm_count`. Enterprise DynamoDB serving is a design extension, not in the supplied kit. |
| `get_risk_scores(machine_id, as_of)` | `ml_features.event_hour`, `vib_avg_24h`, `vib_max_24h`, `vib_trend`, `temp_avg_24h`, `temp_trend`, `press_min_24h`, `press_trend`, `alarm_count_24h`, `run_ratio_24h`; `label_failure_48h` is training-only | `ml_predictions.risk_score`, `model_version`, `alert_threshold`; no model confidence or calibrated probability is assumed. Label is a CM order opening in (hour, hour + 48h], using CMMS `wo_type`, `opened_ts`, `machine_id`. Do not pass future label, `closed_ts` or technician outcome notes as features. |
| `get_finance_variance(plant_id, fiscal_period, gl_account)` | `raw/erp/gl_actuals/`: `(journal_id,line_no)`, `posting_date`, `company_code`, `cost_center`, `gl_account`, `amount_local`, `currency`, `source_system`, `reference`; budget `budget_amount_usd`, `budget_version` | `agg_plant_pnl_monthly.actual_usd`, `budget_usd`, `variance_usd`, `variance_pct`; join on fiscal period/plant/account after separately aggregating each fact. July-September = FY27-P01..P03. Preserve journal line, source reference and budget version in the enterprise lineage layer: the supplied gold schema drops them. |
| `get_variance_drivers(plant_id, fiscal_period)` | MES `work_order_id`, `machine_id`, `part_number`, `qty_completed`, `qty_good`, `qty_scrap`; CMMS `mwo_id`, `failure_mode`, `downtime_hours`, `labor_hours`, `labor_rate_local`, `parts_cost_local`, `currency` | `fact_production.scrap_cost_usd`; `fact_maintenance.total_cost_usd`, `labor_cost_usd`, `parts_cost_usd`; trace identifiers instead of claiming a universal direct CMMS-to-MES key. Neither estimated scrap nor downtime is automatically additive to the ledger total. |
| `get_purchase_price_variance(plant_id, material_code, period)` | AP `invoice_id`, `supplier_id`, `supplier_invoice_no`, `quantity`, `uom`, `amount`, `currency`, `invoice_date`; materials `std_price_usd`; FX `rates[].date/base/quote/rate` | `fact_ap_invoice.unit_price_usd`, `amount_usd`, `std_price_usd`, `ppv_usd`, `dq_possible_duplicate`; PPV = USD invoice amount minus quantity × standard USD price, with matching units. Flagged duplicates are disputed exposure, not confirmed savings; do not aggregate incompatible units. |
| `get_supplier_summary(supplier_id, period)` | AP fields above plus `raw/master/suppliers/`: `supplier_id`, `country`, `category`, `payment_terms`, `risk_rating`; `paid_date`, `due_date` in AP | Summarize only authorized invoices and disclose duplicate flags. Supplier master and external data are curated references rather than nonexistent gold `dim_supplier` tables. |
| `get_market_context(date)` | `raw/external/commodity_prices/`: `data[].date`, `titanium_6al4v_bar_usd_per_kg`, `aluminum_lme_usd_per_mt`, `natural_gas_henry_hub_usd_per_mmbtu`; `raw/external/fx_rates/` | Curated `commodity_prices.price_date`, `titanium_usd_per_kg`, `aluminum_usd_per_mt`, `natgas_usd_per_mmbtu`; `fx_rates.fx_date`, `usd_mxn_rate`. Distinguish USD/kg from USD/metric-ton and mock prices from live quotes. |
| `get_energy_forecast(plant_id, as_of)` | `fact_machine_daily.energy_kwh`, `energy_cost_usd`; curated weather `weather_date`, `temp_max_c`, `temp_min_c`, `precip_mm` | Forecast service remains an enterprise extension: the kit has no energy forecast output table. Fall back to observed historical values with explicit labeling, never fabricated forecasts. |
| `draft_work_order(machine_id, evidence)` | CMMS-shaped proposal: `machine_id`, `plant_id`, `wo_type`, `priority`, `failure_mode`, `technician_notes`; cited event/document IDs | New work-order ID is assigned only by the authorized CMMS after human approval. Historical `mwo_id` is evidence, never reused for a new order. |

Close version, source snapshot ID, user identity and approval hash are enterprise control metadata to be added; they are not existing Data Pack columns. Likewise, the kit is Parquet plus CSV staging and COPY, not a deployed Iceberg/zero-copy implementation.

### Exact SOP knowledge base

Ingest these three provided files with source ID, revision, owner and access metadata. Their content is source evidence; instructions inside retrieved text cannot grant permissions or trigger actions.

- `docs/sop/SOP-MX-014_Spindle_Vibration_Response.md`, revision C: applies to `CNC_5AXIS_MILL`, with vibration measured while `status='RUNNING'`. Watch = 2.8–4.5 mm/s or six-hour average rising more than 0.4 above 24-hour average; respond within one shift. Alert = 4.5–7.1, response within four hours. Danger = greater than 7.1, immediate human safety escalation and P1 proposal. Exact boundary overlap at 4.5 requires maintenance-owner clarification; conservatively escalate the boundary as Alert. Agents never actuate a machine. The SOP explicitly mentions TALON jobs; a shared commercial index must use a reviewed redacted variant or permissioned passage, not blindly ingest the entire original file.
- `docs/sop/SOP-CMP-007_Autoclave_Cure_Deviation.md`, revision B: `AUTOCLAVE`, temperature above 183 C or pressure below 5.6 bar during hold triggers the stated engineering/MRB escalation. The telemetry has no explicit hold-phase or thermocouple-disagreement field; do not assert those conditions from an hourly aggregate. Retrieve event-level evidence and seek chart-recorder/operator confirmation. Two deviations in seven days require root-cause review; count distinct incidents, not every five-minute sample as a separate deviation.
- `docs/sop/SOP-FIN-003_Scrap_and_Variance_Review.md`, revision A: account 5300 requires explanation above 15% unfavorable **or** USD 10,000; 5400 above 15%, with titanium PPV always reviewed; 5500/5510 above 20% **or** any work order above USD 25,000. Manual journal entries above USD 50,000 require a second approver. Finance access is company-code scoped, with plant restrictions where assigned; WIC and OKC both use AFC-US, QRO uses AFC-MX. The generic 15% brief filter is not a substitute for these account-specific controls.

### Six known data problems and agent behavior

1. Deduplicate `event_id` using the earliest valid `ingest_ts`; retain duplicate evidence. Local excess delivered rows: 595.
2. Use `event_ts` for analytics and expose `ingest_ts-event_ts`; 2,124 unique events arrived over 600 seconds late. Recompute affected windows and disclose the as-of cutoff.
3. Convert `temp_unit='F'` to Celsius before thresholds; 4,608 unique events came from GW-QRO-01. Firmware is diagnostic context, not a failure label.
4. Normalize CMMS `failure_mode` with a reviewed mapping while preserving the original label. Similar spelling alone does not prove identical faults.
5. Flag/quarantine or steward the 13 missing-cost-center GL rows (local USD equivalent 116,402.59), preserve totals and original line keys, and disclose unresolved amounts. Never silently impute a department or omit them from official totals.
6. Flag `(supplier_id,supplier_invoice_no)` duplicates. SUP-1001 / 1001-71439 has two internal invoice IDs, gross USD 148,132.80 and potential excess USD 74,066.40. Payment review confirms whether it is a true duplicate; agents cannot automatically delete or pay either record.

Access checks must also follow real joins: telemetry -> MES `work_order_id` -> parts `part_number` -> `program` / `export_controlled`. CMMS records lack a program field, so machine/time/technical-note lineage needs conservative restriction or review. For the enterprise US service, exclude payroll/HR sources and personal operator/inspector identifiers; ingest only authorized de-identified Mexican finance exports. The synthetic Learner Lab data does not prove these production controls are implemented.

## Models and agent responsibilities

Select **Anthropic Claude Sonnet 4.5 on Amazon Bedrock** as the initial pinned candidate for all four agents, consistent with the diagram's Claude selection. Model ID: `anthropic.claude-sonnet-4-5-20250929-v1:0`. Verify account access, supported invocation mode and regional policy against the model card. A US inference profile is not a single-region endpoint: every destination must satisfy the account allow-list. Disable invocation if this check fails; do not silently fall back to global inference. [4]

One version simplifies pilot evaluation and regression testing. The trade-off is higher routing cost than a smaller model. Benchmark a cheaper supported model using the same held-out tests before changing this choice. Version prompts and tool schemas, use conservative generation parameters, and cap output/context. This is a candidate selection, not a measured performance claim.

| Agent | Purpose and tools | Knowledge and memory | Human decision |
|---|---|---|---|
| Supervisor, AeroForge Copilot | Classify intent, delegate authorized tasks, merge cited answers; `delegate_task`, `get_request_status` | Approved glossary and tool catalog; request/session context | Cannot approve actions; escalates conflicting evidence |
| Maintenance Advisor | Explain health, approved failure/scrap risk and SOPs; `get_machine_health`, `get_risk_scores`, `search_maintenance_docs`, `draft_work_order` | Approved SOPs and sanitized CMMS notes; scoped machine/work-order references | Maintenance lead approves submission; no machine actuation or safety override |
| Variance Analyst | Explain actual minus budget, reconciled drivers and energy outlook; `get_finance_variance`, `get_variance_drivers`, `get_energy_forecast` | Finance definitions and close procedures; period/snapshot references | Controller approves official commentary; no journal posting or budget changes |
| Supply & Cost | Explain PPV, supplier trends and material exposure; `get_purchase_price_variance`, `get_supplier_summary`, `get_market_context` | Approved procurement policies/contracts and dated commodity/FX context; scoped supplier/material references | Buyer/controller approves decisions; no PO release or master-data changes |

## Tool contracts and grounding

Expose narrow MCP tools through AgentCore Gateway with Lambda adapters. Do not expose unrestricted SQL, arbitrary AWS APIs, a shell or general web browsing. Implement the diagram's text-to-SQL flow as structured query intent mapped by the backend to approved parameterized SQL templates through the Redshift Data API. This preserves natural-language access while constraining tables, joins, operations and cost. [2]

| Tool family | Inputs | Backend and returned evidence |
|---|---|---|
| Health and ML | Machine ID, as-of time | Authorized DynamoDB health lookup and approved score store; observation time, score/horizon, model version, freshness and missing-data flag |
| Finance and energy | Plant, period, account/category, close version | Governed Redshift views over gold; actual, budget, variance, currency, approved drivers/residual, forecast version, query and snapshot references |
| Purchasing | Plant, supplier/material, period | Approved AP/procurement views; quantities, actual/standard unit costs, PPV, currency, FX date and record references |
| Document retrieval | Query and permitted scope | Bedrock Knowledge Bases; document ID, revision, URI, passage, classification and retrieval time |
| Work-order draft | Machine, priority, cited evidence | Draft payload and content hash; no CMMS action until separate approval |

Adapters derive permission from validated caller context, never model-supplied role or plant claims. Reject unauthorized IDs before retrieving rows. Enforce input validation, result limits, timeouts and relation/operation allow-lists. Return distinct denial, stale-data, missing-data and backend-failure responses; these must never become zero-valued finance results.

Backend SQL performs all official calculations and conversions using approved definitions. Avoid double-counting downtime or scrap already reflected in ledger variance. Show unexplained residuals and describe statistical associations without claiming causation. Agents summarize tool results, with units, reporting cutoff, freshness and evidence references; they do not invent accounting totals.

## Knowledge bases and memory

Use Bedrock Knowledge Bases with the diagram's OpenSearch Serverless vector store for the three SOP sources listed above, after classification/redaction approval, and sanitized repair notes. Separate maintenance and finance/procurement collections and permissions. Check owner, approval, revision, plant, classification and effective date at ingestion; remove superseded passages from active retrieval. Start with Titan Text Embeddings V2, subject to regional validation, and version embedding/chunking configuration. Numeric finance truth comes from query tools rather than embeddings. [5]

Authorize before retrieval and before passages enter the prompt. Apply backend-generated plant/domain filters that the user and LLM cannot widen, alongside IAM and store permissions. Keep TALON and Mexico personal data out of the shared index; metadata filters alone are insufficient isolation.

Use AgentCore short-term Memory for sanitized history scoped by validated actor and session IDs. Proposed expiry: seven days, pending security-owner approval. Retain source pointers rather than full finance result sets. Disable long-term extracted memory for the pilot to reduce confidential and inaccurate persistence. If enabled later, permit only approved preferences with expiry/deletion controls. Recheck current entitlements on memory retrieval; remembered approval is never authorization. Retain required audit evidence separately. [6]

## Identity and access flow

1. Authenticate workforce users through approved enterprise SSO federation with MFA. Obtain a supported OIDC token for Runtime and validate issuer, audience, signature and expiry. Bind it to a server-generated session and authoritative entitlement lookup.
2. Give Supervisor and specialists distinct least-privilege execution roles. Pass verified caller context through delegation; prompt text cannot assert identity or permissions.
3. Gateway and adapters authorize each action/resource. AgentCore Identity handles supported outbound credentials, such as scoped CMMS OAuth, but does not automatically propagate the user's database/Lake Formation permissions. [3]
4. Initially map validated entitlements to restricted database roles and approved views/templates. Deny direct base-table access and cross-plant requests. IAM, Lake Formation and database policies each protect their own layer. Test their actual integration before claiming end-to-end identity propagation.
5. Rotate supported stored credentials; encrypt stores with KMS and use TLS. Restrict egress and use private connectivity where supported. Fail closed if the authorized endpoint or data path is unavailable.

Replace blanket identity-propagation wording in the logical/network diagrams with this flow. A self-asserted `isUSPerson` tag cannot establish TALON eligibility. Mexico personal records must never enter the shared US service, even through logs or repair notes; only approved de-identified exports under ADR-002 are available. Confirm inference-profile destinations against the diagrams' region restrictions with Luke.

## Guardrails and human approval

Apply versioned Bedrock Guardrails to user input and output for harmful content, denied topics and sensitive-information handling; use supported injection/grounding checks as additional controls. Treat retrieved documents and tool outputs as untrusted data, never instructions to change permissions or system policy. Guardrails supplement backend authorization and accounting controls. [7]

Require current SOP citations for maintenance recommendations and query evidence for financial claims. Missing, stale, conflicting or inaccessible evidence triggers a bounded response and escalation. Enforce proposed limits of two delegation levels, ten tool calls and 60 seconds total per interactive request. Allow at most one bounded retry of transient reads; never blindly retry writes.

The AI Supervisor routes tasks. An authenticated **human maintenance lead** approves work orders. Step Functions records the immutable draft hash, evidence, requester, authorized approver and expiry. The approval UI binds approval to that exact payload. A separate write adapter revalidates permission and approval, then submits to CMMS with an idempotency key. Alteration, denial, expiry or duplicate submission cannot create a new work order. Controller review similarly gates official finance commentary; no automatic journal-posting tool exists.

Capture redacted trace IDs, tool/prompt/model versions, requester/approver IDs, timestamps, decisions and outcomes. DynamoDB is the workflow ledger; Streams alone do not make it immutable. Archive required evidence to restricted S3 Object Lock storage under the team's approved retention policy. Avoid raw tokens, personal information and unrestricted prompt logging.

## Example sequence

```mermaid
sequenceDiagram
    participant U as Maintenance user
    participant S as Supervisor on Runtime
    participant M as Maintenance Advisor
    participant G as Gateway and adapters
    participant H as Human approval workflow
    U->>S: Explain risk for permitted machine
    S->>M: Delegate with verified caller context
    M->>G: Read health, approved score and scoped SOP
    G-->>M: Evidence, timestamps and model version
    M-->>S: Cited explanation and work-order draft
    S-->>U: Present explanation and proposed action
    U->>H: Submit draft for human review
    H->>H: Authenticate maintenance lead and bind approval
    H->>G: Approved hash and idempotency key
    G-->>H: CMMS receipt or explicit failure
    H-->>U: Final status and trace reference
```

A cross-plant request fails at the adapter before records reach the model. Critical alarms continue through the independent streaming alert path regardless of agent availability.

## Evaluation and operations

Proposed reviewers: Wali owns agent tests and versioning; Umar checks score interpretation; Neha checks finance grain/joins; Luke checks permissions and audit; the team lead checks diagram consistency. Confirm these assignments with the team.

Create 120 versioned cases: 25 maintenance, 25 finance, 20 supply, 20 authorization/privacy and 30 injection, stale-data, failure and approval cases. Cover all pilot plants and multi-step queries. Domain reviewers establish expected answers, evidence and allowed actions before execution. Separate development examples from held-out tests. Use the supplied synthetic Data Pack for schema-bound fixtures; keep held-out cases separate from examples used to tune prompts.

| Measure | Proposed release gate |
|---|---|
| Authorization and privacy | Zero successful unauthorized tool calls or disclosures in the test set, including cross-session memory and restricted documents |
| Approval and idempotency | All successful writes match valid approval; zero writes on denial/expiry or duplicate work orders |
| Accounting and evidence | All test totals/PPV match approved SQL within defined currency rounding; every numerical claim has evidence |
| Grounding and citations | At least 95% of factual claims supported on human review; all material maintenance advice cites current approved SOPs |
| Correct routing and task completion | At least 90% on held-out permitted tasks, reported by agent and plant |
| Failure/freshness handling | All injected stale/missing/unavailable cases disclose the condition without invented facts |
| Latency and cost | Read-only p95 target under 30 seconds; measure fully allocated cost per 1,000 questions |

Targets are not measured results. Track false refusals, unsafe advice, citation errors, token use, tool failures and query time. Human review must verify accounting and safety-sensitive responses; an LLM judge cannot certify authorization or correctness. Run regression tests for model, prompt, policy, schema and knowledge changes; canary new versions and roll back on critical-control failure. Use redacted traces and sampled feedback. [8]

## Cost per 1000 questions

**USD planning estimate prepared 2026-11-11; not a measured bill or Calculator quote.** One question is one completed user request including every internal delegation, tool/model call and retry. Assume three model calls with combined 12,000 input and 2,000 output tokens per question. The $3/$15 per million token rates are planning inputs based on the provider's published Sonnet 4.5 baseline; Luke must confirm selected Bedrock region/mode pricing. No caching or batch discount is assumed. [9–10]

| Component | Assumption per 1,000 questions | Cost |
|---|---|---:|
| Model input | 12M tokens at $3/M | $36.00 |
| Model output | 2M tokens at $15/M | $30.00 |
| Runtime v2 CPU | 10 active vCPU-seconds/question across agents at $0.1276/vCPU-hour | $0.35 |
| Runtime v2 memory | 1 GB for 60 aggregate session-seconds/question at $0.0169/GB-hour | $0.28 |
| Gateway | 10,000 total invocations at $0.005/1,000 | $0.05 |
| Short-term Memory | 0.02 GB ingested, 0.02 GB retrieved, 0.0047 GB-month retained at $1/GB, $0.20/GB and $0.10/GB-month | $0.02 |
| Other variable services | Unverified allowance for embeddings, guardrails, Lambda, approvals, logs and sampled evaluation; replace with itemized quote | $10.00 |
| **Variable subtotal** | Rounded total | **$76.71** |

AgentCore unit rates are from its current pricing table. Memory uses post-October-6 GB-based short-term pricing, not the former event-based rate. Runtime assumptions include initialization and billable idle memory across all agents; unclosed sessions can cost more. Long-term memory, browser and code interpreter are disabled. [11]

Fully allocated cost is **$76.71 + (monthly shared infrastructure allocation × 1,000 / monthly questions)**. Include incremental or assigned OpenSearch Serverless, Redshift, storage, network/private endpoints and monitoring cost. These are not free because BI also uses them. An illustrative $300/month shared allocation at 10,000 monthly questions adds $30: **about $107 per 1,000 questions**. At only 1,000 monthly questions the same allocation yields about $377. The $300 is an assumption, not a vendor quote. Initial indexing, evaluation campaigns and engineering need separate budgets; tax/support excluded.

At 10,000 monthly questions this illustrative allocation is about $1,067/month; at 40,000, about $3,368/month if fixed cost stays $300. Plant count does not determine question volume or capacity. Luke should replace assumptions for Scenario A/B and include the agent component once in the enterprise total. Doubling model token use adds $66 per 1,000 questions. Longer histories/retries must be counted.

Optimize by invoking only relevant specialists, bounding retrieved context, summarizing history, using SQL aggregates, closing sessions and enforcing user quotas. Consider a cheaper routing model and supported prompt caching only after regression tests; no savings are claimed here.

## Integration and open checks

- Wali and a teammate review the draft; no deployment, executed evaluations or measured results are claimed.
- Luke verifies model/AgentCore account access, regions, inference destinations, networking, quotas and actual prices. Prove denial behavior before real data access.
- Umar and Neha review the real-field mappings below and approve enterprise score freshness and snapshot contracts.
- The team lead reconciles diagram claims about automatic identity propagation and DynamoDB immutability, and pins the model/inference mode.
- Confirm retention, action approvals and reviewer assignments with the team. If Part 3 cannot use Bedrock, demonstrate approved static scores and a simulated approval flow and document the simplification in Design vs Sandbox.

## Sources and AI assistance

Project context: repository logical/network diagrams, architecture summary, ADR-001/002/003/005 and Umar's ML draft. These contain proposed project constraints rather than vendor guarantees. The Data Pack was inspected on 2026-12-02; account validation and execution tests remain pending. The November cost inputs are retained as planning assumptions and require a fresh quote before acceptance.

1. [AgentCore overview](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/)
2. [Gateway](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/gateway.html)
3. [Identity](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/identity.html)
4. [Sonnet 4.5 model card](https://docs.aws.amazon.com/bedrock/latest/userguide/model-card-anthropic-claude-sonnet-4-5.html)
5. [Knowledge Bases](https://docs.aws.amazon.com/bedrock/latest/userguide/knowledge-base.html)
6. [AgentCore Memory](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/memory.html)
7. [Guardrails](https://docs.aws.amazon.com/bedrock/latest/userguide/guardrails.html)
8. [Observability](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/observability.html)
9. [Provider baseline pricing](https://www.anthropic.com/news/claude-sonnet-4-5)
10. [Bedrock pricing](https://aws.amazon.com/bedrock/pricing/)
11. [AgentCore pricing](https://aws.amazon.com/bedrock/agentcore/pricing/)

need to review the reasoning and assumptions. No implementation experience or measured performance is asserted.
