# ADR: DynamoDB Table Designs

Status: Accepted. Superseded in part by `lms_pivot_adr.md` (2026-12-09): the cart table
is being removed and `price` is leaving the catalog. Current tables are in
`docs/schema.md`.
Date: 2026-11-30
Context: the DynamoDB key-value workloads for Curio (dev first, same design promotes
to stage and prod). The store-choice reasoning is in `database_adr.md`; this records
the key design of each table.

All tables use on-demand capacity (`PAY_PER_REQUEST`) so they scale to zero cost
when idle.

## catalog
- Holds the course records (title, description, price, category, image key, lessons).
- Partition key: `course_id`. The app gets a course by id.
- GSI on `category` (partition key) to browse/list courses by category. Keyword
  search is OpenSearch, not this table.
- DynamoDB Streams enabled: a write here triggers the Lambda that syncs the course
  into the OpenSearch index.

## cart
- Holds a user's pre-purchase items (not yet bought).
- Partition key: `user_id`, sort key: `course_id` (one item per user-course).
- TTL on `expires_at` (epoch seconds): DynamoDB auto-deletes abandoned carts. TTL is
  cleanup only; on a real purchase the app clears the item itself.

## progress
- Holds per-lesson progress for a learner. High write.
- Partition key: `user_id`, sort key: `course_id#lesson_id`.
- Fine-grained lesson progress lives here; the coarse enrollment status
  (active/completed) lives in Aurora `enrollments`, not here.

## Consequences
- GSI keys (`category`) must also be declared as table attributes in Terraform.
- Only the catalog needs Streams; cart and progress do not.
- The app tier reaches these over a DynamoDB Gateway VPC endpoint (added in the
  network module), and its task role is scoped to these table ARNs.
