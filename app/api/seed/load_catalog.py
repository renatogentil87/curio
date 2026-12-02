#!/usr/bin/env python3
"""
Seed the Curio catalog table with sample courses.

boto3's `resource` API (Table.put_item) auto-converts native Python types to
DynamoDB's typed format, so we feed it the plain dicts from catalog-seed.json
without hand-writing {"S": ...}/{"N": ...} wire types. Floats are converted to
Decimal because DynamoDB has no float type (it would otherwise raise).

Run with credentials that can write to the dev catalog table. For a one-off
manual seed, use your dev-admin session (the ReadOnly SSO profile cannot write).

    python seed/load_catalog.py --table dev-course-catalog --region ca-central-1
"""
import argparse
import json
import os
from decimal import Decimal

import boto3


def to_decimal(obj):
    # DynamoDB stores numbers as Decimal; recursively convert floats/ints.
    if isinstance(obj, float):
        return Decimal(str(obj))
    if isinstance(obj, list):
        return [to_decimal(x) for x in obj]
    if isinstance(obj, dict):
        return {k: to_decimal(v) for k, v in obj.items()}
    return obj


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--table", required=True, help="DynamoDB table name, e.g. dev-course-catalog")
    parser.add_argument("--region", default="ca-central-1")
    parser.add_argument(
        "--file",
        default=os.path.join(os.path.dirname(__file__), "catalog-seed.json"),
        help="Path to the seed JSON",
    )
    args = parser.parse_args()

    with open(args.file) as f:
        data = json.load(f)

    table = boto3.resource("dynamodb", region_name=args.region).Table(args.table)

    courses = data["courses"]
    for course in courses:
        item = to_decimal(course)
        table.put_item(Item=item)
        print(f"put {item['course_id']} ({item['category']}) - {item['title']}")

    print(f"\nDone: {len(courses)} courses loaded into {args.table}.")


if __name__ == "__main__":
    main()
