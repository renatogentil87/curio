# ADR: Curio Data Stores (Polyglot Persistence)

Status: Accepted. Superseded in part by `lms_pivot_adr.md` (2026-12-09): the purchase
flow, the cart, `orders` and `order_items` no longer apply. The current schema is in
`docs/schema.md`.
Date: 2026-11-28
Context: dev environment first; the same design promotes to stage and prod.

## Context

Curio is a course marketplace and learning platform, in the style of Udemy.
Learners search for courses, add them to a cart, and buy them. Buying a course
enrolls the learner, who then works through the content, submits assignments, and
receives grades. Instructors create and manage courses and grade submissions.
Signed-in users have a role (student, instructor, or admin) that decides what they
can do. Payment integration is stubbed for now; checkout records an order without
charging a card.

No single database serves all of these access patterns well, so Curio uses a store
per job (polyglot persistence). Each choice below is driven by the access pattern.

## Decision: store per workload

| Store | Serves | Why this store |
|-------|--------|----------------|
| DynamoDB (catalog table) | Course catalog, read by course_id (title, description, price, content keys, seat cap) | Canonical key lookup. A course page is a get-by-id. Key-value, high read. |
| DynamoDB (cart table, TTL) | A learner's cart before checkout | Ephemeral, high write, auto-expiry through a TTL attribute. |
| DynamoDB (progress table) | Per-learner lesson progress | High write volume as learners move through lessons, keyed by learner and course. |
| OpenSearch | Course keyword search | Full-text, multi-keyword, relevance-ranked. Returns matching course ids. |
| Aurora PostgreSQL (Serverless v2) | Users, orders, order items, enrollments, assignments, submissions, grades | Relational and transactional: purchases, many-to-many enrollments, grading, and reporting. |
| S3 + CloudFront (OAC) | Course content and submitted files | Binaries never belong in a database. S3 stores the file, CloudFront serves it, the catalog or submission row holds only the object key. |
| Cognito | Authentication and roles | Managed identity and login. Cognito groups carry the role. Buying a course requires a signed-in user. |

### Key cross-store rule: ids are join keys, not foreign keys

- `course_id` lives in the DynamoDB catalog (title, description, price, lesson list, content keys, seat cap). Aurora references it from orders, enrollments, and assignments, but it is not an enforced foreign key, because the two stores are different engines.
- `user_id` is the Cognito sub. Aurora stores a profile row keyed by it.

The application is responsible for using valid ids across stores.

### The purchase flow

1. A learner adds courses to the cart (DynamoDB, with a TTL so an abandoned cart expires).
2. At checkout the app creates an order and its order items in Aurora, in one transaction. Payment is stubbed, so the order is recorded as paid without a real charge.
3. On a successful order the app creates an enrollment for each purchased course, in the same transaction. The learner now has access.
4. A free course skips the cart and order and creates the enrollment directly.

Because the order and the enrollments are written in one transaction, a learner is
never charged without being enrolled, and never enrolled without an order.

### Roles and access

Cognito groups hold the role. A student can buy, enroll, and submit. An instructor
can create courses and grade. An admin manages everything. The API checks the group
on the token before allowing an action, and the profile row in Aurora also records
the role for queries.

### VPC placement (dev)

Only the VPC-bound services sit in private subnets:

- Aurora: private data subnets.
- OpenSearch: private subnets.

The managed services are reached over endpoints, not placed in a subnet:

- DynamoDB: Gateway VPC endpoint.
- S3: Gateway VPC endpoint (for the app tier reading and writing objects).
- CloudFront to S3: OAC, an edge path, not through the VPC.
- Cognito: public AWS endpoint.

## Interconnection

```mermaid
flowchart TD
    User([Learner / Instructor])
    Web[Web tier - FastAPI/Jinja]
    App[App tier - FastAPI API]

    User --> Web --> App

    subgraph VPC[dev VPC private subnets]
        Aurora[(Aurora PostgreSQL\nusers, orders, order_items,\nenrollments, assignments,\nsubmissions, grades)]
        OS[(OpenSearch\ncourse search index)]
    end

    subgraph Managed[AWS managed - reached via endpoints]
        DDBCat[(DynamoDB\ncourse catalog by course_id)]
        DDBCart[(DynamoDB\ncart + TTL)]
        DDBProg[(DynamoDB\nlearner progress)]
        S3[(S3\ncontent + submissions)]
        Cognito[Cognito\nauth + role groups]
    end

    CF[CloudFront] -->|OAC| S3
    User --> CF

    App -->|get by course_id| DDBCat
    App -->|read/write cart| DDBCart
    App -->|read/write progress| DDBProg
    App -->|keyword search, returns course_ids| OS
    App -->|checkout, enroll, submit,\ngrade, reporting| Aurora
    App -->|validate token + role| Cognito

    DDBCat -->|DynamoDB Streams| L[Lambda indexer]
    L -->|upsert document| OS
```

### Search-to-detail flow

1. A learner searches for "intro python".
2. The app queries OpenSearch, which returns matching course ids, ranked.
3. The app gets each course_id from the DynamoDB catalog for title, description, price, and content keys.
4. Content loads from CloudFront (OAC to S3).

### Catalog-to-search sync (the main pattern decision)

The catalog source of truth is DynamoDB. OpenSearch mirrors it for search, kept in
sync with DynamoDB Streams and a Lambda indexer:

- An instructor creates or updates a course in DynamoDB.
- The stream triggers a Lambda that upserts the document into OpenSearch.

Alternatives considered:

- Application dual-write to both stores. Rejected: if one write fails the stores diverge.
- Search directly against Aurora or DynamoDB. Rejected: neither does relevance-ranked full-text search well.

## Aurora schema (design pointers)

Database name: `curio`.

1. `users` - one row per signed-in user.
   - `user_id` (primary key) = the Cognito sub.
   - `email`, `role` (student, instructor, admin), `created_at`.

2. `orders` - one row per checkout.
   - `order_id` (primary key).
   - `user_id` (foreign key to `users`). Buying requires an account, so this is not null.
   - `status`, `total_amount`, `created_at`.

3. `order_items` - the courses in an order.
   - `order_item_id` (primary key), `order_id` (foreign key to `orders`).
   - `course_id` (the DynamoDB catalog reference, not an enforced foreign key).
   - `unit_price` captured at purchase time, because the catalog price can change later.

4. `enrollments` - the many-to-many link between a learner and a course, created on a successful order (or directly for a free course).
   - `enrollment_id` (primary key), `user_id` (foreign key), `course_id` (catalog reference).
   - `order_id` (foreign key, nullable: null for a free enrollment).
   - `enrolled_at`, `status` (active, completed, dropped).
   - Unique constraint on (`user_id`, `course_id`): no double enrollment.

5. `assignments` - defined by an instructor for a course.
   - `assignment_id` (primary key), `course_id` (catalog reference).
   - `title`, `due_date`, `max_points`.

6. `submissions` - a learner's submission to an assignment.
   - `submission_id` (primary key), `assignment_id` (foreign key), `user_id` (foreign key).
   - `submitted_at`, `file_key` (the S3 object key), `status`.

7. `grades` - the score for a submission, kept separate for an audit trail.
   - `grade_id` (primary key), `submission_id` (foreign key).
   - `points`, `graded_by` (an instructor user_id), `graded_at`.
   - A separate table rather than a column on `submissions`, so a regrade adds a row and the history stays visible.

### Seat caps (optional per course)

A course can limit enrollment. Store the cap (`seats_total`) as a static attribute
on the DynamoDB catalog item. Enforce it in Aurora inside the checkout transaction:
count active enrollments for the `course_id` and reject the purchase of that course
if it is already at the cap. Most marketplace courses have no cap; this applies only
to courses that set one.

### Why these tables and not fewer

- `orders` and `order_items` are split (header and lines) because one order can contain several courses.
- `enrollments` is its own table because a learner takes many courses and a course has many learners, which is a many-to-many link.
- `submissions` and `grades` are split so a regrade is an added row rather than an overwrite, which keeps grading auditable.
- `users` is separate so orders, enrollments, submissions, and grades all reference one user identity.

### Why these tables and not more (for v1)

Do not store course title, description, price, lesson list, or content keys in
Aurora. That is DynamoDB's job. Do not store the cart or lesson progress in Aurora;
those are DynamoDB tables, because they are high-write key-value data. Aurora holds
only what must be transactional or relational.

## Alternatives considered

Recording not just what was chosen, but why, and why not the obvious alternative.

### Aurora PostgreSQL vs all-DynamoDB for the transactional core
I considered putting users, orders, order items, enrollments, assignments, and
grades in DynamoDB with a single-table design. It is possible: DynamoDB supports
ACID transactions, so the "order plus order items plus enrollments in one commit"
write can be done. I rejected it for this core because the data is relational and
reporting-heavy, which is DynamoDB's weak spot:
- Enrollments are a many-to-many relationship between learners and courses.
  DynamoDB has no joins and models this with duplicated items and secondary
  indexes, which gets awkward as relationships grow.
- The queries will keep evolving (revenue by month, average grade per course,
  learners in a course who have not submitted). SQL expresses these as ad-hoc
  WHERE, JOIN, and GROUP BY at any time, while DynamoDB needs a key design or a
  GSI per access pattern and cannot aggregate at all.
Aurora is simpler and far more flexible for a query set that grows over time.

### Aurora Serverless v2 vs provisioned Aurora vs single-instance RDS
I chose Aurora Serverless v2 so capacity scales with load and I do not have to pick
an instance size up front, which suits a project with low, bursty dev traffic.
Single-instance RDS PostgreSQL was an option but gives up Aurora's storage layer and
read scaling. The accepted trade-off: Serverless v2 has a minimum-capacity floor, so
it costs money even when idle. I manage that operationally (tear down the dev data
tier when it is not in use) rather than by changing the engine choice.

### DynamoDB (not Aurora) for catalog, cart, and progress
These are key-value workloads with no relational or reporting need: the catalog is
read by course id, the cart is ephemeral with a TTL, and progress is a frequent
write keyed by learner and course. DynamoDB fits all three and scales to zero cost
when idle. Putting them in Aurora would load the relational engine for no benefit.

### OpenSearch (not SQL or DynamoDB) for search
Course search is keyword-based, relevance-ranked, and typo-tolerant. SQL LIKE and
DynamoDB scans do this poorly. OpenSearch is purpose-built for it, so it owns search
and is fed from DynamoDB by the stream sync.

## Consequences

- Five data services to operate, each justified. Build order in dev: Aurora, then the DynamoDB catalog and cart, then S3 + CloudFront, then OpenSearch with the stream sync, then Cognito with role groups.
- Aurora gets `prevent_destroy` once created: it is the first crown-jewel data store in the project.
- The catalog and search can be briefly out of sync by the stream and Lambda latency. Acceptable for a course catalog, and documented as a known trade-off.
- The order and enrollment write in one transaction, so a learner is never charged without access and never given access without an order.
- OAC is required over OAI; the security scanners and Security Hub CloudFront.13 enforce it.
