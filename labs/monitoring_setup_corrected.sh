#!/usr/bin/env bash
# CHANGES FROM THE ORIGINAL KIT FILE:
# original -> corrected: why
# \"Action\":\"SNS:*\" -> \"Action\":[\"SNS:GetTopicAttributes\",\"SNS:SetTopicAttributes\",\"SNS:AddPermission\",\"SNS:RemovePermission\",\"SNS:DeleteTopic\",\"SNS:Subscribe\",\"SNS:ListSubscriptionsByTopic\",\"SNS:Publish\"]: Amazon SNS rejected the wildcard SNS:* with "Invalid parameter: Policy statement action out of service scope!".

# =============================================================================
# AeroForge Core Build - Step 7 (catch-up / fast path): CloudWatch + alerting
# Build these by hand in the console first (that is the learning); use this
# script only if you fall behind or want to compare with your own version.
#
# Usage:  source ~/aeroforge.env      (must include SNS_TOPIC_ARN, see Step 2)
#         bash scripts/monitoring_setup.sh
#
# Creates:
#   dashboard  AeroForge-Ops
#   alarms     aeroforge-dq-issues, aeroforge-<function>-errors (x3)  -> SNS
#   rule       aeroforge-glue-job-failed (EventBridge: Glue job FAILED/TIMEOUT -> SNS)
# =============================================================================
set -euo pipefail
: "${SNS_TOPIC_ARN:?Add SNS_TOPIC_ARN to ~/aeroforge.env, then source it}"
REGION=${AWS_DEFAULT_REGION:-us-east-1}
FUNCS=(aeroforge-raw-validator aeroforge-ingest-weather aeroforge-daily-brief)

# ---------- Alarms ----------
aws cloudwatch put-metric-alarm --alarm-name aeroforge-dq-issues \
  --alarm-description "A raw file broke its data contract (see aeroforge-raw-validator logs)" \
  --namespace AeroForge/DataQuality --metric-name DQIssues \
  --statistic Sum --period 300 --evaluation-periods 1 --threshold 1 \
  --comparison-operator GreaterThanOrEqualToThreshold --treat-missing-data notBreaching \
  --alarm-actions "$SNS_TOPIC_ARN"
echo "  [ok] alarm aeroforge-dq-issues"

for F in "${FUNCS[@]}"; do
  aws cloudwatch put-metric-alarm --alarm-name "${F}-errors" \
    --alarm-description "Lambda ${F} raised an error" \
    --namespace AWS/Lambda --metric-name Errors --dimensions Name=FunctionName,Value="$F" \
    --statistic Sum --period 300 --evaluation-periods 1 --threshold 1 \
    --comparison-operator GreaterThanOrEqualToThreshold --treat-missing-data notBreaching \
    --alarm-actions "$SNS_TOPIC_ARN" --ok-actions "$SNS_TOPIC_ARN"
  echo "  [ok] alarm ${F}-errors"
done

# ---------- EventBridge: Glue job failure -> SNS ----------
aws events put-rule --name aeroforge-glue-job-failed --state ENABLED \
  --description "Email when an AeroForge Glue job fails" \
  --event-pattern '{"source":["aws.glue"],"detail-type":["Glue Job State Change"],
                    "detail":{"state":["FAILED","TIMEOUT","ERROR"],"jobName":[{"prefix":"aeroforge-"}]}}' >/dev/null
aws events put-targets --rule aeroforge-glue-job-failed --targets "[{
  \"Id\": \"sns\", \"Arn\": \"${SNS_TOPIC_ARN}\",
  \"InputTransformer\": {
    \"InputPathsMap\": {\"job\": \"$.detail.jobName\", \"state\": \"$.detail.state\",
                        \"run\": \"$.detail.jobRunId\", \"msg\": \"$.detail.message\"},
    \"InputTemplate\": \"\\\"Glue job <job> ended in state <state>. Run id: <run>. Message: <msg>\\\"\"}}]" >/dev/null
# EventBridge needs permission to publish to the topic (the console adds this for you)
ACCT=$(aws sts get-caller-identity --query Account --output text)
aws sns set-topic-attributes --topic-arn "$SNS_TOPIC_ARN" --attribute-name Policy --attribute-value "{
  \"Version\":\"2012-10-17\",
  \"Statement\":[
    {\"Sid\":\"OwnerFullAccess\",\"Effect\":\"Allow\",\"Principal\":{\"AWS\":\"*\"},\"Action\":[\"SNS:GetTopicAttributes\",\"SNS:SetTopicAttributes\",\"SNS:AddPermission\",\"SNS:RemovePermission\",\"SNS:DeleteTopic\",\"SNS:Subscribe\",\"SNS:ListSubscriptionsByTopic\",\"SNS:Publish\"],
     \"Resource\":\"${SNS_TOPIC_ARN}\",\"Condition\":{\"StringEquals\":{\"AWS:SourceOwner\":\"${ACCT}\"}}},
    {\"Sid\":\"AllowEventBridge\",\"Effect\":\"Allow\",\"Principal\":{\"Service\":\"events.amazonaws.com\"},
     \"Action\":\"sns:Publish\",\"Resource\":\"${SNS_TOPIC_ARN}\"},
    {\"Sid\":\"AllowCloudWatchAlarms\",\"Effect\":\"Allow\",\"Principal\":{\"Service\":\"cloudwatch.amazonaws.com\"},
     \"Action\":\"sns:Publish\",\"Resource\":\"${SNS_TOPIC_ARN}\"}]}"
echo "  [ok] rule aeroforge-glue-job-failed -> SNS"

# ---------- Dashboard ----------
lam () { # metric rows for all three functions
  local M=$1 S=$2 out=""
  for F in "${FUNCS[@]}"; do out+="[\"AWS/Lambda\",\"$M\",\"FunctionName\",\"$F\",{\"stat\":\"$S\"}],"; done
  echo "${out%,}"
}
cat > /tmp/aeroforge_dashboard.json <<EOF
{
  "widgets": [
    {"type":"text","x":0,"y":0,"width":24,"height":2,
     "properties":{"markdown":"# AeroForge-Ops  |  S3 -> Lambda -> Glue -> Athena -> SNS\\nData quality, ingestion, pipeline health and business KPIs in one place."}},
    {"type":"metric","x":0,"y":2,"width":8,"height":6,
     "properties":{"title":"Lambda invocations","region":"${REGION}","view":"timeSeries","stat":"Sum","period":300,
                   "metrics":[$(lam Invocations Sum)]}},
    {"type":"metric","x":8,"y":2,"width":8,"height":6,
     "properties":{"title":"Lambda errors","region":"${REGION}","view":"timeSeries","stat":"Sum","period":300,
                   "metrics":[$(lam Errors Sum)]}},
    {"type":"metric","x":16,"y":2,"width":8,"height":6,
     "properties":{"title":"Lambda duration p90 (ms)","region":"${REGION}","view":"timeSeries","stat":"p90","period":300,
                   "metrics":[$(lam Duration p90)]}},
    {"type":"metric","x":0,"y":8,"width":8,"height":6,
     "properties":{"title":"Data quality issues by dataset","region":"${REGION}","view":"bar","period":86400,"stat":"Sum",
                   "metrics":[[{"expression":"SEARCH('{AeroForge/DataQuality,Dataset} MetricName=\"DQIssues\"', 'Sum', 86400)","id":"e1"}]]}},
    {"type":"metric","x":8,"y":8,"width":8,"height":6,
     "properties":{"title":"Duplicate rows received by dataset","region":"${REGION}","view":"bar","period":86400,"stat":"Sum",
                   "metrics":[[{"expression":"SEARCH('{AeroForge/DataQuality,Dataset} MetricName=\"DuplicateRows\"', 'Sum', 86400)","id":"e2"}]]}},
    {"type":"metric","x":16,"y":8,"width":8,"height":6,
     "properties":{"title":"Business KPIs (daily brief) and API records","region":"${REGION}","view":"singleValue","period":86400,"stat":"Maximum",
                   "metrics":[["AeroForge/Business","WatchlistMachines"],["AeroForge/Business","VarianceFlags"],
                              ["AeroForge/Ingestion","RecordsIngested","Source","open-meteo",{"stat":"Sum"}]]}},
    {"type":"log","x":0,"y":14,"width":16,"height":6,
     "properties":{"title":"Latest raw-file validations","region":"${REGION}","view":"table",
                   "query":"SOURCE '/aws/lambda/aeroforge-raw-validator' | filter msg = 'validation_result' | fields @timestamp, dataset, status, rows, key | sort @timestamp desc | limit 20"}},
    {"type":"alarm","x":16,"y":14,"width":8,"height":6,
     "properties":{"title":"Alarms","alarms":[
        "arn:aws:cloudwatch:${REGION}:${ACCT}:alarm:aeroforge-dq-issues",
        "arn:aws:cloudwatch:${REGION}:${ACCT}:alarm:aeroforge-raw-validator-errors",
        "arn:aws:cloudwatch:${REGION}:${ACCT}:alarm:aeroforge-ingest-weather-errors",
        "arn:aws:cloudwatch:${REGION}:${ACCT}:alarm:aeroforge-daily-brief-errors"]}}
  ]
}
EOF
aws cloudwatch put-dashboard --dashboard-name AeroForge-Ops --dashboard-body file:///tmp/aeroforge_dashboard.json >/dev/null
echo "  [ok] dashboard AeroForge-Ops"
echo "Open: https://${REGION}.console.aws.amazon.com/cloudwatch/home?region=${REGION}#dashboards/dashboard/AeroForge-Ops"
