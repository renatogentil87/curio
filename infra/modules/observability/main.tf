terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}


locals {
  # Settings every graph shares. Each widget merges its own title and metrics in.
  graph = {
    region  = var.region
    view    = "timeSeries"
    stacked = false
    period  = 60
    yAxis   = { left = { min = 0 } }
  }

  dashboard_body = jsonencode({
    widgets = concat([

      # ======================= Traffic and errors =======================
      {
        type = "text", x = 0, y = 0, width = 24, height = 2
        properties = {
          markdown = join("\n", [
            "## Curio ${var.environment}: traffic and errors (per minute)",
            "**From the tasks**: what the web or API code returned (ALB *target* metrics, one per ECS service). **From the ALB**: what the load balancer returned itself, for example a 503 when no task is healthy. 2XX means any 200-299 status; ALB metrics don't break it down further.",
          ])
        }
      },
      {
        type = "metric", x = 0, y = 2, width = 12, height = 6
        properties = merge(local.graph, {
          title = "Web: requests per minute"
          metrics = [
            ["AWS/ApplicationELB", "HTTPCode_Target_2XX_Count", "TargetGroup", var.web_target_group_arn_suffix, "LoadBalancer", var.web_alb_arn_suffix, { stat = "Sum", label = "2XX (OK) from web tasks", color = "#2ca02c" }],
            ["AWS/ApplicationELB", "RequestCount", "LoadBalancer", var.web_alb_arn_suffix, { stat = "Sum", label = "All requests", color = "#1f77b4" }],
          ]
        })
      },
      {
        type = "metric", x = 12, y = 2, width = 12, height = 6
        properties = merge(local.graph, {
          title = "API: requests per minute"
          metrics = [
            ["AWS/ApplicationELB", "HTTPCode_Target_2XX_Count", "TargetGroup", var.api_target_group_arn_suffix, "LoadBalancer", var.api_alb_arn_suffix, { stat = "Sum", label = "2XX (OK) from API tasks", color = "#2ca02c" }],
            ["AWS/ApplicationELB", "RequestCount", "LoadBalancer", var.api_alb_arn_suffix, { stat = "Sum", label = "All requests", color = "#1f77b4" }],
          ]
        })
      },
      {
        type = "metric", x = 0, y = 8, width = 12, height = 6
        properties = merge(local.graph, {
          title = "Web: 4XX and 5XX per minute"
          metrics = [
            ["AWS/ApplicationELB", "HTTPCode_Target_4XX_Count", "TargetGroup", var.web_target_group_arn_suffix, "LoadBalancer", var.web_alb_arn_suffix, { stat = "Sum", label = "4XX from web tasks", color = "#ff7f0e" }],
            ["AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "TargetGroup", var.web_target_group_arn_suffix, "LoadBalancer", var.web_alb_arn_suffix, { stat = "Sum", label = "5XX from web tasks", color = "#d62728" }],
            ["AWS/ApplicationELB", "HTTPCode_ELB_4XX_Count", "LoadBalancer", var.web_alb_arn_suffix, { stat = "Sum", label = "4XX from the ALB", color = "#bcbd22" }],
            ["AWS/ApplicationELB", "HTTPCode_ELB_5XX_Count", "LoadBalancer", var.web_alb_arn_suffix, { stat = "Sum", label = "5XX from the ALB", color = "#8c564b" }],
          ]
        })
      },
      {
        type = "metric", x = 12, y = 8, width = 12, height = 6
        properties = merge(local.graph, {
          title = "API: 4XX and 5XX per minute"
          metrics = [
            ["AWS/ApplicationELB", "HTTPCode_Target_4XX_Count", "TargetGroup", var.api_target_group_arn_suffix, "LoadBalancer", var.api_alb_arn_suffix, { stat = "Sum", label = "4XX from API tasks", color = "#ff7f0e" }],
            ["AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "TargetGroup", var.api_target_group_arn_suffix, "LoadBalancer", var.api_alb_arn_suffix, { stat = "Sum", label = "5XX from API tasks", color = "#d62728" }],
            ["AWS/ApplicationELB", "HTTPCode_ELB_4XX_Count", "LoadBalancer", var.api_alb_arn_suffix, { stat = "Sum", label = "4XX from the ALB", color = "#bcbd22" }],
            ["AWS/ApplicationELB", "HTTPCode_ELB_5XX_Count", "LoadBalancer", var.api_alb_arn_suffix, { stat = "Sum", label = "5XX from the ALB", color = "#8c564b" }],
          ]
        })
      },

      # ===================== Latency and task health =====================
      {
        type       = "text", x = 0, y = 14, width = 24, height = 1
        properties = { markdown = "## Response time and task health" }
      },
      {
        type = "metric", x = 0, y = 15, width = 12, height = 6
        properties = merge(local.graph, {
          title = "Response time from the tasks (TargetResponseTime, seconds)"
          metrics = [
            ["AWS/ApplicationELB", "TargetResponseTime", "TargetGroup", var.web_target_group_arn_suffix, "LoadBalancer", var.web_alb_arn_suffix, { stat = "p50", label = "Web p50" }],
            ["AWS/ApplicationELB", "TargetResponseTime", "TargetGroup", var.web_target_group_arn_suffix, "LoadBalancer", var.web_alb_arn_suffix, { stat = "p90", label = "Web p90" }],
            ["AWS/ApplicationELB", "TargetResponseTime", "TargetGroup", var.api_target_group_arn_suffix, "LoadBalancer", var.api_alb_arn_suffix, { stat = "p50", label = "API p50" }],
            ["AWS/ApplicationELB", "TargetResponseTime", "TargetGroup", var.api_target_group_arn_suffix, "LoadBalancer", var.api_alb_arn_suffix, { stat = "p90", label = "API p90" }],
          ]
        })
      },
      {
        type = "metric", x = 12, y = 15, width = 12, height = 6
        properties = merge(local.graph, {
          title = "Healthy and unhealthy tasks (as the ALB sees them)"
          metrics = [
            ["AWS/ApplicationELB", "HealthyHostCount", "TargetGroup", var.web_target_group_arn_suffix, "LoadBalancer", var.web_alb_arn_suffix, { stat = "Minimum", label = "Web healthy", color = "#2ca02c" }],
            ["AWS/ApplicationELB", "UnHealthyHostCount", "TargetGroup", var.web_target_group_arn_suffix, "LoadBalancer", var.web_alb_arn_suffix, { stat = "Maximum", label = "Web unhealthy", color = "#d62728" }],
            ["AWS/ApplicationELB", "HealthyHostCount", "TargetGroup", var.api_target_group_arn_suffix, "LoadBalancer", var.api_alb_arn_suffix, { stat = "Minimum", label = "API healthy", color = "#98df8a" }],
            ["AWS/ApplicationELB", "UnHealthyHostCount", "TargetGroup", var.api_target_group_arn_suffix, "LoadBalancer", var.api_alb_arn_suffix, { stat = "Maximum", label = "API unhealthy", color = "#ff9896" }],
          ]
        })
      },

      # =========================== ECS services ===========================
      {
        type       = "text", x = 0, y = 21, width = 24, height = 1
        properties = { markdown = "## ECS services" }
      },
      {
        type = "metric", x = 0, y = 22, width = 8, height = 6
        properties = merge(local.graph, {
          title = "CPU utilization (%)"
          yAxis = { left = { min = 0, max = 100 } }
          metrics = [
            ["AWS/ECS", "CPUUtilization", "ClusterName", var.ecs_cluster_name, "ServiceName", var.web_service_name, { stat = "Average", label = "Web average" }],
            ["AWS/ECS", "CPUUtilization", "ClusterName", var.ecs_cluster_name, "ServiceName", var.web_service_name, { stat = "Maximum", label = "Web maximum" }],
            ["AWS/ECS", "CPUUtilization", "ClusterName", var.ecs_cluster_name, "ServiceName", var.api_service_name, { stat = "Average", label = "API average" }],
            ["AWS/ECS", "CPUUtilization", "ClusterName", var.ecs_cluster_name, "ServiceName", var.api_service_name, { stat = "Maximum", label = "API maximum" }],
          ]
        })
      },
      {
        type = "metric", x = 8, y = 22, width = 8, height = 6
        properties = merge(local.graph, {
          title = "Memory utilization (%)"
          yAxis = { left = { min = 0, max = 100 } }
          metrics = [
            ["AWS/ECS", "MemoryUtilization", "ClusterName", var.ecs_cluster_name, "ServiceName", var.web_service_name, { stat = "Average", label = "Web average" }],
            ["AWS/ECS", "MemoryUtilization", "ClusterName", var.ecs_cluster_name, "ServiceName", var.web_service_name, { stat = "Maximum", label = "Web maximum" }],
            ["AWS/ECS", "MemoryUtilization", "ClusterName", var.ecs_cluster_name, "ServiceName", var.api_service_name, { stat = "Average", label = "API average" }],
            ["AWS/ECS", "MemoryUtilization", "ClusterName", var.ecs_cluster_name, "ServiceName", var.api_service_name, { stat = "Maximum", label = "API maximum" }],
          ]
        })
      },
      {
        # Container Insights (enabled on the cluster). Running below desired
        # means tasks are failing to start or being replaced, as on 2026-12-11
        # when new web tasks crashed on a missing environment variable.
        type = "metric", x = 16, y = 22, width = 8, height = 6
        properties = merge(local.graph, {
          title = "Running vs desired tasks"
          metrics = [
            ["ECS/ContainerInsights", "RunningTaskCount", "ClusterName", var.ecs_cluster_name, "ServiceName", var.web_service_name, { stat = "Minimum", label = "Web running" }],
            ["ECS/ContainerInsights", "DesiredTaskCount", "ClusterName", var.ecs_cluster_name, "ServiceName", var.web_service_name, { stat = "Maximum", label = "Web desired" }],
            ["ECS/ContainerInsights", "RunningTaskCount", "ClusterName", var.ecs_cluster_name, "ServiceName", var.api_service_name, { stat = "Minimum", label = "API running" }],
            ["ECS/ContainerInsights", "DesiredTaskCount", "ClusterName", var.ecs_cluster_name, "ServiceName", var.api_service_name, { stat = "Maximum", label = "API desired" }],
          ]
        })
      },

      # DynamoDB, Aurora and Route 53 rows are appended below (y = 28 onwards).
    ], local.dynamodb_widgets, local.aurora_widgets, local.route53_widgets)
  })
}

locals {
  ddb = length(var.dynamodb_table_names) > 0

  dynamodb_widgets = [for w in [
    {
      type       = "text", x = 0, y = 28, width = 24, height = 1
      properties = { markdown = "## DynamoDB: ${join(", ", var.dynamodb_table_names)}" }
    },
    {
      type = "metric", x = 0, y = 29, width = 8, height = 6
      properties = merge(local.graph, {
        title = "Request latency (SuccessfulRequestLatency, ms, average)"
        metrics = [for i, t in var.dynamodb_table_names : [{
          id         = "lat${i}"
          expression = "SEARCH('{AWS/DynamoDB,TableName,Operation} MetricName=\"SuccessfulRequestLatency\" TableName=\"${t}\"', 'Average', 60)"
          label      = "${t} $${PROP('Dim.Operation')}"
        }]]
      })
    },
    {
      type = "metric", x = 8, y = 29, width = 8, height = 6
      properties = merge(local.graph, {
        title = "Items returned per minute (ReturnedItemCount)"
        metrics = [for i, t in var.dynamodb_table_names : [{
          id         = "items${i}"
          expression = "SEARCH('{AWS/DynamoDB,TableName,Operation} MetricName=\"ReturnedItemCount\" TableName=\"${t}\"', 'Sum', 60)"
          label      = "${t} $${PROP('Dim.Operation')}"
        }]]
      })
    },
    {
      type = "metric", x = 16, y = 29, width = 8, height = 6
      properties = merge(local.graph, {
        title = "Errors and throttling per minute"
        metrics = concat(
          [for i, t in var.dynamodb_table_names : [{
            id         = "thr${i}"
            expression = "SEARCH('{AWS/DynamoDB,TableName,Operation} MetricName=\"ThrottledRequests\" TableName=\"${t}\"', 'Sum', 60)"
            label      = "Throttled: ${t} $${PROP('Dim.Operation')}"
          }]],
          [for i, t in var.dynamodb_table_names : [{
            id         = "sys${i}"
            expression = "SEARCH('{AWS/DynamoDB,TableName,Operation} MetricName=\"SystemErrors\" TableName=\"${t}\"', 'Sum', 60)"
            label      = "System errors (5XX): ${t} $${PROP('Dim.Operation')}"
          }]],
          [["AWS/DynamoDB", "UserErrors", { stat = "Sum", label = "User errors (4XX), whole account and Region", color = "#ff7f0e" }]],
        )
      })
    },
  ] : w if local.ddb]
}

# ----------------------------------------------------------------------------
# Aurora PostgreSQL (rows y = 35 to 47)
#
# All seven metrics are instance-level (dimension DBInstanceIdentifier), so
# there's one line per instance. Units differ: ReadLatency and WriteLatency are
# in seconds, CommitLatency in milliseconds, Deadlocks per second.
# ----------------------------------------------------------------------------
locals {
  aur = length(var.aurora_instance_ids) > 0

  aurora_widgets = [for w in [
    {
      type       = "text", x = 0, y = 35, width = 24, height = 1
      properties = { markdown = "## Aurora: ${join(", ", var.aurora_instance_ids)}" }
    },
    {
      type = "metric", x = 0, y = 36, width = 8, height = 6
      properties = merge(local.graph, {
        title = "Database connections"
        metrics = [for id in var.aurora_instance_ids :
          ["AWS/RDS", "DatabaseConnections", "DBInstanceIdentifier", id, { stat = "Maximum", label = "${id} connections" }]
        ]
      })
    },
    {
      type = "metric", x = 8, y = 36, width = 8, height = 6
      properties = merge(local.graph, {
        title = "Read and write latency (seconds, average)"
        metrics = concat([], [for id in var.aurora_instance_ids : [
          ["AWS/RDS", "ReadLatency", "DBInstanceIdentifier", id, { stat = "Average", label = "${id} read" }],
          ["AWS/RDS", "WriteLatency", "DBInstanceIdentifier", id, { stat = "Average", label = "${id} write" }],
        ]]...)
      })
    },
    {
      type = "metric", x = 16, y = 36, width = 8, height = 6
      properties = merge(local.graph, {
        title = "Read and write IOPS (per second, average)"
        metrics = concat([], [for id in var.aurora_instance_ids : [
          ["AWS/RDS", "ReadIOPS", "DBInstanceIdentifier", id, { stat = "Average", label = "${id} read IOPS" }],
          ["AWS/RDS", "WriteIOPS", "DBInstanceIdentifier", id, { stat = "Average", label = "${id} write IOPS" }],
        ]]...)
      })
    },
    {
      type = "metric", x = 0, y = 42, width = 12, height = 6
      properties = merge(local.graph, {
        title = "Commit latency (ms, average)"
        metrics = [for id in var.aurora_instance_ids :
          ["AWS/RDS", "CommitLatency", "DBInstanceIdentifier", id, { stat = "Average", label = "${id} commit latency" }]
        ]
      })
    },
    {
      type = "metric", x = 12, y = 42, width = 12, height = 6
      properties = merge(local.graph, {
        title = "Deadlocks (per second, average)"
        metrics = [for id in var.aurora_instance_ids :
          ["AWS/RDS", "Deadlocks", "DBInstanceIdentifier", id, { stat = "Average", label = "${id} deadlocks", color = "#d62728" }]
        ]
      })
    },
  ] : w if local.aur]
}


locals {
  r53 = var.route53_hosted_zone_id != null

  # Adds "accountId" only when the zone is in another account.
  r53_account = { for k, v in { accountId = var.route53_account_id } : k => v if v != null }

  route53_widgets = [for w in [
    {
      type       = "text", x = 0, y = 48, width = 24, height = 1
      properties = { markdown = "## Route 53: DNS queries for the public hosted zone (us-east-1)" }
    },
    {
      type = "metric", x = 0, y = 49, width = 24, height = 6
      properties = merge(local.graph, local.r53_account, {
        title  = "DNS queries per minute (DNSQueries)"
        region = "us-east-1"
        metrics = [
          ["AWS/Route53", "DNSQueries", "HostedZoneId", var.route53_hosted_zone_id, { stat = "Sum", label = "DNS queries" }],
        ]
      })
    },
  ] : w if local.r53]
}

resource "aws_cloudwatch_dashboard" "this" {
  dashboard_name = "${var.environment}-curio"
  dashboard_body = local.dashboard_body
}

resource "aws_sns_topic" "alerts" {
  name = "${var.environment}-curio"
}

resource "aws_sns_topic_subscription" "email" {
  endpoint  = var.email
  protocol  = "email"
  topic_arn = aws_sns_topic.alerts.arn
}

resource "aws_cloudwatch_metric_alarm" "web-5xx-errors" {
  alarm_name                = "${var.environment}-curio-alarm"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  evaluation_periods        = 2
  threshold                 = 5
  alarm_description         = "Request Error rate has exceeded 5%"
  insufficient_data_actions = []
  alarm_actions = [aws_sns_topic.alerts.arn]
  depends_on = [aws_sns_topic.alerts]

  metric_query {
    id          = "e1"
    expression  = "m2/m1*100"
    label       = "Error Rate"
    return_data = true
  }
  metric_query {
    id = "m1"
    metric {
      metric_name = "RequestCount"
      namespace   = "AWS/ApplicationELB"
      period      = 60
      stat        = "Sum"
      unit        = "Count"
      dimensions = {
        LoadBalancer = var.web_load_balancer_arn
      }
    }
  }
  metric_query {
    id = "m2"
    metric {
      metric_name = "HTTPCode_ELB_5XX_Count"
      namespace   = "AWS/ApplicationELB"
      period      = 60
      stat        = "Sum"
      unit        = "Count"
      dimensions = {
        LoadBalancer = var.web_load_balancer_arn
      }
    }
  }
}