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
  tags = {
    ManagedBy   = "Terraform"
    Application = "curio"
    Environment = "${var.environment}"
  }
}

resource "aws_sns_topic_subscription" "email" {
  endpoint  = var.email
  protocol  = "email"
  topic_arn = aws_sns_topic.alerts.arn

}

locals {
  web_5xx = {
    threshold_percent = 5
    min_requests      = 10
    period            = 60
    datapoints        = 3
    evaluation        = 5
  }
}

resource "aws_cloudwatch_metric_alarm" "web_5xx_rate" {
  alarm_name          = "${var.environment}-curio-web-5xx-rate"
  alarm_description   = "Web 5XX responses (app and ALB) are at least ${local.web_5xx.threshold_percent}% of requests, with at least ${local.web_5xx.min_requests} requests a minute, in ${local.web_5xx.datapoints} of ${local.web_5xx.evaluation} minutes."
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = local.web_5xx.threshold_percent
  evaluation_periods  = local.web_5xx.evaluation
  datapoints_to_alarm = local.web_5xx.datapoints

  # A minute with no requests or no errors publishes no datapoint. That is
  # healthy, not unknown.
  treat_missing_data = "notBreaching"

  alarm_actions             = [aws_sns_topic.alerts.arn]
  ok_actions                = [aws_sns_topic.alerts.arn]
  insufficient_data_actions = []
  tags = {
    ManagedBy   = "Terraform"
    Application = "curio"
    Environment = "${var.environment}"
  }

  metric_query {
    id          = "rate"
    label       = "Web 5XX rate (%)"
    expression  = "IF(FILL(requests, 0) >= ${local.web_5xx.min_requests}, (FILL(target_5xx, 0) + FILL(elb_5xx, 0)) / requests * 100, 0)"
    return_data = true
  }

  metric_query {
    id = "requests"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "RequestCount"
      dimensions  = { LoadBalancer = var.web_alb_arn_suffix }
      period      = local.web_5xx.period
      stat        = "Sum"
    }
  }

  metric_query {
    id = "target_5xx"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HTTPCode_Target_5XX_Count"
      dimensions  = { LoadBalancer = var.web_alb_arn_suffix }
      period      = local.web_5xx.period
      stat        = "Sum"
    }
  }

  metric_query {
    id = "elb_5xx"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HTTPCode_ELB_5XX_Count"
      dimensions  = { LoadBalancer = var.web_alb_arn_suffix }
      period      = local.web_5xx.period
      stat        = "Sum"
    }
  }
}

# The alarm's Terraform address changed from web-5xx-errors. The alarm is still
# replaced, because its name changed, but the plan shows it as one replacement.
moved {
  from = aws_cloudwatch_metric_alarm.web-5xx-errors
  to   = aws_cloudwatch_metric_alarm.web_5xx_rate
}

locals {
  ecs_services = {
    web = var.web_service_name
    api = var.api_service_name
  }
}

resource "aws_cloudwatch_metric_alarm" "ecs_running_minus_desired_task" {
  for_each = tomap(local.ecs_services)

  alarm_name          = "${var.environment}-curio-task-count-${each.key}"
  alarm_description   = "Desired tasks minus running tasks for ${each.key}"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  evaluation_periods  = 5
  datapoints_to_alarm = 3
  treat_missing_data  = "notBreaching"

  alarm_actions             = [aws_sns_topic.alerts.arn]
  ok_actions                = [aws_sns_topic.alerts.arn]
  insufficient_data_actions = []
  tags = {
    ManagedBy   = "Terraform"
    Application = "curio"
    Environment = "${var.environment}"
  }
  metric_query {
    id          = "e1"
    label       = "Missing Desired Tasks"
    expression  = "m2 - m1"
    return_data = true
  }

  metric_query {
    id = "m1"
    metric {
      namespace   = "ECS/ContainerInsights"
      metric_name = "RunningTaskCount"
      period      = 60
      stat        = "Maximum"
      dimensions = {
        ClusterName = var.ecs_cluster_name
        ServiceName = each.value
      }
    }
  }

  metric_query {
    id = "m2"
    metric {
      namespace   = "ECS/ContainerInsights"
      metric_name = "DesiredTaskCount"
      period      = 60
      stat        = "Maximum"
      dimensions = {
        ClusterName = var.ecs_cluster_name
        ServiceName = each.value
      }
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "elb_authentication_alarm" {
  alarm_name          = "${var.environment}-curio-auth-error-count"
  alarm_description   = "Authentication errors on web ELB }"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 25
  evaluation_periods  = 5
  datapoints_to_alarm = 3
  treat_missing_data  = "notBreaching"

  alarm_actions             = [aws_sns_topic.alerts.arn]
  ok_actions                = [aws_sns_topic.alerts.arn]
  insufficient_data_actions = []
  tags = {
    ManagedBy   = "Terraform"
    Application = "curio"
    Environment = "${var.environment}"
  }

  metric_query {
    id          = "rate"
    label       = "Authentication error rate"
    expression  = "IF(FILL(success,0) + FILL(error,0) + FILL(failure,0) >= 5, (FILL(error,0) + FILL(failure,0)) / (FILL(success,0) + FILL(error,0) + FILL(failure,0)) * 100, 0)"
    return_data = true
  }

  metric_query {
    id = "error"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "ELBAuthError"
      dimensions  = { LoadBalancer = var.web_alb_arn_suffix }
      period      = 60
      stat        = "Sum"
    }
  }
  metric_query {
    id = "failure"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "ELBAuthFailure"
      dimensions  = { LoadBalancer = var.web_alb_arn_suffix }
      period      = 60
      stat        = "Sum"
    }
  }
  metric_query {
    id = "success"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "ELBAuthSuccess"
      dimensions  = { LoadBalancer = var.web_alb_arn_suffix }
      period      = 60
      stat        = "Sum"
    }
  }
}


resource "aws_cloudwatch_metric_alarm" "health_host_count_minus_one" {
  for_each            = tomap(local.load_balancers)
  alarm_name          = "${var.environment}-curio-health-host-count-${each.key}"
  alarm_description   = "Count of health host count < 1  Web ELB and API ELB"
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  evaluation_periods  = 5
  datapoints_to_alarm = 3
  treat_missing_data  = "breaching"

  alarm_actions             = [aws_sns_topic.alerts.arn]
  ok_actions                = [aws_sns_topic.alerts.arn]
  insufficient_data_actions = []
  tags = {
    ManagedBy   = "Terraform"
    Application = "curio"
    Environment = "${var.environment}"
  }

  metric_query {
    id          = "m1"
    return_data = true
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HealthyHostCount"
      dimensions  = { LoadBalancer = each.value.alb_arn_suffix }
      period      = 60
      stat        = "Minimum"
    }
  }
}

locals {
  load_balancers = {
    web = {
      alb_arn_suffix = var.web_alb_arn_suffix
      tg_arn_suffix  = var.web_target_group_arn_suffix
    }
    api = {
      alb_arn_suffix = var.api_alb_arn_suffix
      tg_arn_suffix  = var.api_target_group_arn_suffix
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "target_response_time" {
  for_each = tomap(local.load_balancers)

  alarm_name          = "${var.environment}-curio-target-response-time-${each.key}"
  alarm_description   = "Target Response time for both web and api ecs services p90"
  comparison_operator = "GreaterThanThreshold"
  threshold           = 2
  evaluation_periods  = 5
  datapoints_to_alarm = 3
  treat_missing_data  = "notBreaching"

  alarm_actions             = [aws_sns_topic.alerts.arn]
  ok_actions                = [aws_sns_topic.alerts.arn]
  insufficient_data_actions = []

  metric_query {
    id          = "m1"
    return_data = true

    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "TargetResponseTime"
      dimensions = {
        LoadBalancer = each.value.alb_arn_suffix
        TargetGroup  = each.value.tg_arn_suffix
      }
      period = 60
      stat   = "p90"
    }
  }

  tags = {
    ManagedBy   = "Terraform"
    Application = "curio"
    Environment = var.environment
  }
}


resource "aws_cloudwatch_metric_alarm" "dynamodb_system_errors" {
  for_each = toset(["GetItem", "Query", "BatchGetItem"])

  alarm_name          = "${var.catalog_table_name}-${each.key}-system-errors"
  alarm_description   = "DynamoDB system errors on ${var.catalog_table_name} ${each.key} in 3 of 5 minutes."
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  evaluation_periods  = 5
  datapoints_to_alarm = 3
  treat_missing_data  = "notBreaching"

  namespace   = "AWS/DynamoDB"
  metric_name = "SystemErrors"
  period      = 60
  statistic   = "Sum"

  dimensions = {
    TableName = var.catalog_table_name
    Operation = each.key
  }

  alarm_actions             = [aws_sns_topic.alerts.arn]
  ok_actions                = [aws_sns_topic.alerts.arn]
  insufficient_data_actions = []
}

resource "aws_cloudwatch_metric_alarm" "dynamodb_throttled_requests" {
  for_each = toset(["GetItem", "Query", "BatchGetItem"])

  alarm_name          = "${var.catalog_table_name}-${each.key}-throttled-requests"
  alarm_description   = "DynamoDB throttled requests on ${var.catalog_table_name} ${each.key} in 3 of 5 minutes."
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  evaluation_periods  = 5
  datapoints_to_alarm = 3
  treat_missing_data  = "notBreaching"

  namespace   = "AWS/DynamoDB"
  metric_name = "ThrottledRequests"
  period      = 60
  statistic   = "Sum"

  dimensions = {
    TableName = var.catalog_table_name
    Operation = each.key
  }

  alarm_actions             = [aws_sns_topic.alerts.arn]
  ok_actions                = [aws_sns_topic.alerts.arn]
  insufficient_data_actions = []
}

resource "aws_cloudwatch_log_metric_filter" "api_identity_failures" {
  name           = "${var.environment}-curio-api-identity-failures"
  log_group_name = var.api_log_group_name
  pattern        = "\"identity check failed\""

  metric_transformation {
    name      = "IdentityCheckFailures"
    namespace = "Curio/${var.environment}"
    value     = "1"
  }
}

resource "aws_cloudwatch_metric_alarm" "api_identity_failures" {
  alarm_name          = "${var.environment}-curio-api-identity-failures"
  alarm_description   = "The API rejected requests it couldn't verify in 2 consecutive 5-minute periods. Check the reason in the identity check failed log lines."
  namespace           = aws_cloudwatch_log_metric_filter.api_identity_failures.metric_transformation[0].namespace
  metric_name         = aws_cloudwatch_log_metric_filter.api_identity_failures.metric_transformation[0].name
  statistic           = "Sum"
  period              = 300
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  evaluation_periods  = 2
  datapoints_to_alarm = 2

  # No matching log lines means no datapoint, which means no failures.
  treat_missing_data = "notBreaching"

  alarm_actions             = [aws_sns_topic.alerts.arn]
  ok_actions                = [aws_sns_topic.alerts.arn]
  insufficient_data_actions = []
}