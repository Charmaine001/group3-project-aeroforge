# CHANGES FROM THE ORIGINAL KIT FILE:
# original -> corrected: why
# SELECT cost_center, account_name, CAST(ROUND(variance_usd, 0) AS varchar) AS variance_usd, CAST(ROUND(variance_pct * 100, 1) AS varchar) AS variance_pct FROM gold_budget_vs_actual WHERE review_flag <> 'OK' ORDER BY ABS(variance_usd) DESC -> qualified table alias g (g.cost_center, g.account_name, g.variance_usd, g.variance_pct, FROM gold_budget_vs_actual g, WHERE g.review_flag <> 'OK', ORDER BY ABS(g.variance_usd) DESC): Athena resolved ABS(variance_usd) to the varchar SELECT alias and failed with Unexpected parameters (varchar) for function abs.

"""
AeroForge Core Build - Lambda: aeroforge-daily-brief
Trigger : EventBridge schedule  cron(30 6 * * ? *)   (and manual Test events)
Runtime : Python 3.12 | Role: LabRole | Timeout: 3 min | Memory: 256 MB

Runs three Athena queries against the GOLD zone, turns the answers into a short
"Plant-to-P&L" brief using simple business rules from the SOPs, emails it through
SNS, and archives it to s3://OPS_BUCKET/reports/.

  Rule 1 (SOP-MX-002):  max daily vibration >= VIBRATION_RATIO_ALERT x machine baseline
  Rule 2 (quality):     machines with the highest scrap rate
  Rule 3 (SOP-FIN-003): cost centers with |variance| > 15 % of budget

Environment variables:
  GOLD_DB                 aeroforge_gold
  ATHENA_OUTPUT           s3://<OPS_BUCKET>/athena-results/
  OPS_BUCKET              ops bucket name (no s3://)
  SNS_TOPIC_ARN           aeroforge-alerts topic ARN
  VIBRATION_RATIO_ALERT   default 1.5
  AS_OF_DATE              optional, e.g. 2026-09-30 (default = latest day in the data)
  LOOKBACK_DAYS           default 30 (the sandbox data is a historical September)
"""
import json
import os
import time
from datetime import datetime, timezone

import boto3

athena = boto3.client("athena")
s3 = boto3.client("s3")
sns = boto3.client("sns")

GOLD_DB = os.environ.get("GOLD_DB", "aeroforge_gold")
ATHENA_OUTPUT = os.environ["ATHENA_OUTPUT"]
OPS_BUCKET = os.environ.get("OPS_BUCKET", "")
SNS_TOPIC_ARN = os.environ.get("SNS_TOPIC_ARN", "")
RATIO = float(os.environ.get("VIBRATION_RATIO_ALERT", "1.5"))
LOOKBACK = int(os.environ.get("LOOKBACK_DAYS", "30"))


def run_query(sql: str) -> list[dict]:
    """Start an Athena query, wait for it, return rows as a list of dicts."""
    qid = athena.start_query_execution(
        QueryString=sql,
        QueryExecutionContext={"Database": GOLD_DB},
        ResultConfiguration={"OutputLocation": ATHENA_OUTPUT},
    )["QueryExecutionId"]
    while True:
        status = athena.get_query_execution(QueryExecutionId=qid)["QueryExecution"]
        state = status["Status"]["State"]
        if state in ("SUCCEEDED", "FAILED", "CANCELLED"):
            break
        time.sleep(1)
    scanned = status.get("Statistics", {}).get("DataScannedInBytes", 0)
    print(json.dumps({"level": "INFO", "msg": "athena_query", "query_id": qid,
                      "state": state, "bytes_scanned": scanned}))
    if state != "SUCCEEDED":
        raise RuntimeError(f"Athena query {qid} {state}: "
                           f"{status['Status'].get('StateChangeReason', '')}")

    rows, token = [], None
    while True:
        kwargs = {"QueryExecutionId": qid, "MaxResults": 1000}
        if token:
            kwargs["NextToken"] = token
        page = athena.get_query_results(**kwargs)
        rows.extend(page["ResultSet"]["Rows"])
        token = page.get("NextToken")
        if not token:
            break
    header = [c.get("VarCharValue", "") for c in rows[0]["Data"]]
    return [dict(zip(header, [c.get("VarCharValue") for c in r["Data"]])) for r in rows[1:]]


def lambda_handler(event, context):
    as_of = os.environ.get("AS_OF_DATE") or run_query(
        "SELECT CAST(MAX(day) AS varchar) AS d FROM fact_machine_daily")[0]["d"]
    window = f"day BETWEEN DATE '{as_of}' - INTERVAL '{LOOKBACK}' DAY AND DATE '{as_of}'"

    watchlist = run_query(f"""
        SELECT machine_id, plant_id, criticality,
               CAST(MIN(day) AS varchar) AS first_day_over,
               CAST(MAX(vibration_ratio) AS varchar) AS peak_ratio
        FROM fact_machine_daily
        WHERE {window} AND vibration_ratio >= {RATIO}
        GROUP BY machine_id, plant_id, criticality
        ORDER BY criticality, MIN(day)""")

    scrap = run_query(f"""
        SELECT machine_id, plant_id,
               SUM(qty_scrap) AS scrap,
               ROUND(CAST(SUM(qty_scrap) AS double) / NULLIF(SUM(qty_completed), 0) * 100, 2) AS scrap_pct
        FROM fact_machine_daily
        WHERE {window}
        GROUP BY machine_id, plant_id
        ORDER BY scrap_pct DESC
        LIMIT 3""")

    variance = run_query("""
        SELECT g.cost_center, g.account_name,
               CAST(ROUND(g.variance_usd, 0) AS varchar) AS variance_usd,
               CAST(ROUND(g.variance_pct * 100, 1) AS varchar) AS variance_pct
        FROM gold_budget_vs_actual g
        WHERE g.review_flag <> 'OK'
        ORDER BY ABS(g.variance_usd) DESC
        LIMIT 5""")

    # ---- Template-based natural-language generation (no LLM in the Learner Lab) ----
    lines = [f"AeroForge Plant-to-P&L brief - data as of {as_of} (last {LOOKBACK} days)", ""]
    lines.append(f"1) EQUIPMENT WATCHLIST (vibration >= {RATIO}x baseline, SOP-MX-002)")
    if watchlist:
        for w in watchlist:
            action = ("inspect within 24 h" if w["criticality"] == "A"
                      else "schedule inspection")
            lines.append(f"   - {w['machine_id']} ({w['plant_id']}, crit {w['criticality']}): first over "
                         f"limit {w['first_day_over']}, peak {w['peak_ratio']}x -> {action}")
    else:
        lines.append("   - No machine above the vibration limit.")
    lines += ["", "2) QUALITY - highest scrap rates"]
    for s in scrap:
        lines.append(f"   - {s['machine_id']} ({s['plant_id']}): {s['scrap']} parts scrapped, {s['scrap_pct']}%")
    lines += ["", "3) FINANCE - cost centers needing a variance explanation (SOP-FIN-003, >15%)"]
    if variance:
        for v in variance:
            lines.append(f"   - {v['cost_center']} / {v['account_name']}: ${v['variance_usd']} ({v['variance_pct']}%)")
    else:
        lines.append("   - All cost centers within 15% of budget.")
    lines += ["", "Generated by aeroforge-daily-brief (Athena + rules). In the Part 1 enterprise",
              "design, a Bedrock agent would write this narrative and answer follow-up questions."]
    brief = "\n".join(lines)
    print(brief)

    if SNS_TOPIC_ARN:
        sns.publish(TopicArn=SNS_TOPIC_ARN,
                    Subject=f"AeroForge daily brief {as_of}: {len(watchlist)} machine(s) on watchlist"[:100],
                    Message=brief)
    if OPS_BUCKET:
        s3.put_object(Bucket=OPS_BUCKET, Key=f"reports/brief_{as_of}_{datetime.now(timezone.utc):%H%M%S}.txt",
                      Body=brief.encode(), ContentType="text/plain")

    # Business KPI as a CloudWatch custom metric (EMF) -> can be graphed and alarmed
    print(json.dumps({
        "_aws": {"Timestamp": int(time.time() * 1000),
                 "CloudWatchMetrics": [{"Namespace": "AeroForge/Business", "Dimensions": [[]],
                                        "Metrics": [{"Name": "WatchlistMachines", "Unit": "Count"},
                                                    {"Name": "VarianceFlags", "Unit": "Count"}]}]},
        "WatchlistMachines": len(watchlist), "VarianceFlags": len(variance),
    }))
    return {"as_of": as_of, "watchlist": len(watchlist), "variance_flags": len(variance)}
