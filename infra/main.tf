terraform {
    required_providers {
      aws = {
        source = "hashicorp/aws"
        version = "~> 5.0"
      }
    }
}

provider "aws" {
  region = "us-east-1"
}

resource "aws_dynamodb_table" "visitors" {
    name         = "visitors"
    billing_mode = "PAY_PER_REQUEST"

    attribute {
        name = "pk"
        type = "S"
    }

    hash_key = "pk"
}

resource "aws_dynamodb_table_item" "seed" {
    table_name = aws_dynamodb_table.visitors.name
    hash_key = aws_dynamodb_table.visitors.hash_key
    item = jsonencode({
        pk = { S = "counter"}
        visitors = { N = "0" }
    })
}

# Lambda function    
data "archive_file" "lamba_zip" {
    type = "zip"
    source_dir = "${path.module}/../src"
    output_path = "${path.module}/lambda.zip"
}

resource "aws_iam_role" "lambda_exec" {
    name = "visitor-counter-exec"
    assume_role_policy = jsonencode({
        Version = "2012-10-17"
        Statement = [
            {
                Action = "sts:AssumeRole"
                Principal = {
                    Service = "lambda.amazonaws.com"
                }
                Effect = "Allow"
            }
        ]
    })
}

#Cloudwatch logs
resource "aws_iam_role_policy_attachment" "logs" {
    role = aws_iam_role.lambda_exec.name
    policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

#Table-scoped perms
resource "aws_iam_role_policy" "ddb_access" {
    name = "ddb-visitor-access"
    role = aws_iam_role.lambda_exec.id
    policy = jsonencode({
        Version = "2012-10-17"
        Statement = [
            {
                Action = [
                    "dynamodb:GetItem",
                    "dynamodb:UpdateItem"
                ],
                Effect = "Allow",
                Resource = aws_dynamodb_table.visitors.arn
            }
        ]
    })
}

data "archive_file" "lambda_zip" {
    type        = "zip"
    source_dir  = "${path.module}/../src"
    output_path = "${path.module}/lambda.zip"
}

resource "aws_lambda_function" "visitor_counter" {
    function_name = "visitor-counter"
    handler = "lambda_function.lambda_handler"
    runtime = "python3.12"
    role = aws_iam_role.lambda_exec.arn
    source_code_hash = data.archive_file.lambda_zip.output_base64sha256
    filename = data.archive_file.lambda_zip.output_path

    environment {
        variables = {
            TABLE_NAME = aws_dynamodb_table.visitors.name
        }
    }

    depends_on = [
        aws_iam_role_policy_attachment.logs,
        aws_iam_role_policy.ddb_access,
        aws_dynamodb_table_item.seed
    ]
}

#API Gateway
resource "aws_apigatewayv2_api" "api" {
    name          = "visitor-api"
    protocol_type = "HTTP"

    cors_configuration {
      allow_methods = ["GET", "POST", "OPTIONS"]
      allow_headers = ["Content-Type"]
      allow_origins = ["https://rogerzhu.com", "https://www.rogerzhu.com"]
    }
}

resource "aws_apigatewayv2_integration" "lambda" {
    api_id = aws_apigatewayv2_api.api.id
    integration_type = "AWS_PROXY"
    integration_uri = aws_lambda_function.visitor_counter.invoke_arn
    payload_format_version = "2.0"
}

#Routes
resource "aws_apigatewayv2_route" "post" {
    api_id = aws_apigatewayv2_api.api.id
    route_key = "POST /visitor"
    target = "integrations/${aws_apigatewayv2_integration.lambda.id}"
}

resource "aws_apigatewayv2_route" "get" {
  api_id    = aws_apigatewayv2_api.api.id
  route_key = "GET /visitor"
  target    = "integrations/${aws_apigatewayv2_integration.lambda.id}"
}

resource "aws_apigatewayv2_route" "options" {
  api_id    = aws_apigatewayv2_api.api.id
  route_key = "OPTIONS /visitor"
  target    = "integrations/${aws_apigatewayv2_integration.lambda.id}"
}


resource "aws_apigatewayv2_stage" "prod" {
  api_id      = aws_apigatewayv2_api.api.id
  name        = "prod"
  auto_deploy = true
}

resource "aws_lambda_permission" "allow_invoke" {
    statement_id = "AllowAPIGatewayInvoke" 
    action = "lambda:InvokeFunction"
    function_name = aws_lambda_function.visitor_counter.arn
    principal = "apigateway.amazonaws.com"
    source_arn = "${aws_apigatewayv2_api.api.execution_arn}/*"
}


output "api_endpoint" {
    value = aws_apigatewayv2_api.api.api_endpoint
}
