import os
import json
import boto3

TABLE_NAME = os.environ.get('TABLE_NAME')
dynamodb = boto3.resource('dynamodb')
table = dynamodb.Table(TABLE_NAME)

def _cors():
    return {
        "Access-Control-Allow-Origin": "https://rogerzhu.com",
        "Access-Control-Allow-Methods": "GET,POST,OPTIONS",
        "Access-Control-Allow-Headers": "Content-Type",
    }

def lambda_handler(event, context):

    method = (event.get("requestContext", {}).get("http", {}).get("method"))

    if method == "OPTIONS":
        return {"statusCode": 204, "headers": _cors(), "body": ""}

    if method == "POST":

        resp = table.update_item(
            Key={"pk":"counter"},
            UpdateExpression="SET visitors = if_not_exists(visitors, :z) + :one",
            ExpressionAttributeValues={
                ":one": 1,
                ":z": 0
            },
            ReturnValues="UPDATED_NEW",
        )
        count = int(resp["Attributes"]["visitors"])

    else:

        resp = table.get_item(Key={"pk": "counter"})
        count = int(resp["Item"].get("visitors", 0))

    return {
        "statusCode": 200,
        "headers": {**_cors(), "Content-Type": "application/json"},
        "body": json.dumps({"visitors": count}),
    }
