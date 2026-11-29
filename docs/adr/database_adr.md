<<<<<<< HEAD
# ADR: Curio Data Stores (Polyglot Persistence)
=======
# ADR: ShopFlow Data Stores (Polyglot Persistence)
>>>>>>> origin/main

Status: Accepted
Date: 2026-11-28
Context: dev environment first; the same design promotes to stage and prod.

## Context

<<<<<<< HEAD
Curio is a course marketplace and learning platform, in the style of Udemy.
Learners search for courses, add them to a cart, and buy them. Buying a course
enrolls the learner, who then works through the content, submits assignments, and
receives grades. Instructors create and manage courses and grade submissions.
Signed-in users have a role (student, instructor, or admin) that decides what they
can do. Payment integration is stubbed for now; checkout records an order without
charging a card.

No single database serves all of these access patterns well, so Curio uses a store
per job (polyglot persistence). Each choice below is driven by the access pattern.
=======
ShopFlow is a Walmart-style storefront. Users search products by keyword, view a
product page (price, aisle, image), add to a cart, and check out. Guests can buy
without an account; signed-in members get purchase history and loyalty points.
Stock is tracked and a product shows as unavailable when it runs out.

No single database serves all of these access patterns well, so we use a store
per job (polyglot persistence). Each choice below is driven by the access
pattern, not by "structured vs unstructured".
>>>>>>> origin/main

## Decision: store per workload

| Store | Serves | Why this store |
|-------|--------|----------------|
<<<<<<< HEAD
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
=======
| DynamoDB (catalog table) | Product catalog, read by PID | Canonical key lookup. A product page is a get-by-PID. Key-value, high read volume, simple. |
| DynamoDB (cart table, TTL) | Guest and member carts | Ephemeral, high write, auto-expiry via a TTL attribute. One engine reused, no extra service. |
| OpenSearch | Product keyword search | Full-text, multi-keyword, relevance-ranked. Returns matching PIDs. SQL LIKE and DynamoDB scans do this badly. |
| Aurora PostgreSQL (Serverless v2) | Orders, order items, customers, inventory, loyalty points | Relational and transactional: multi-row writes committed atomically, joins, reporting. |
| S3 + CloudFront (OAC) | Product images | Binaries never belong in a database. S3 stores the file, CloudFront serves it, the catalog item holds only the object key or URL. |
| Cognito | Authentication (guest vs member) | Managed identity, login, tokens. The Cognito sub stamps the order; profile and history live in Aurora. |

### Key cross-store rule: PID is the join key, not a foreign key

The product's descriptive data (description, aisle, image key) lives in DynamoDB.
Its transactional data (stock count, and the price captured on each order line)
lives in Aurora. PID is the shared reference across the two stores. It is not an
enforced foreign key, because the stores are different engines. The application
is responsible for using a valid PID in both places.
>>>>>>> origin/main

### VPC placement (dev)

Only the VPC-bound services sit in private subnets:

- Aurora: private data subnets.
- OpenSearch: private subnets.

<<<<<<< HEAD
The managed services are reached over endpoints, not placed in a subnet:

- DynamoDB: Gateway VPC endpoint.
- S3: Gateway VPC endpoint (for the app tier reading and writing objects).
- CloudFront to S3: OAC, an edge path, not through the VPC.
- Cognito: public AWS endpoint.
=======
The managed, serverless services are reached over endpoints, not placed in a subnet:

- DynamoDB: Gateway VPC endpoint (app tier to DynamoDB stays on the AWS network).
- S3: Gateway VPC endpoint (app tier to S3). Separate from the CloudFront path.
- CloudFront to S3: OAC, an edge path, not through the VPC.
- Cognito: public AWS endpoint (auth happens from the browser and the app tier).
>>>>>>> origin/main

## Interconnection

```mermaid
flowchart TD
<<<<<<< HEAD
    User([Learner / Instructor])
=======
    User([Shopper])
>>>>>>> origin/main
    Web[Web tier - FastAPI/Jinja]
    App[App tier - FastAPI API]

    User --> Web --> App

    subgraph VPC[dev VPC private subnets]
<<<<<<< HEAD
        Aurora[(Aurora PostgreSQL\nusers, orders, order_items,\nenrollments, assignments,\nsubmissions, grades)]
        OS[(OpenSearch\ncourse search index)]
    end

    subgraph Managed[AWS managed - reached via endpoints]
        DDBCat[(DynamoDB\ncourse catalog by course_id)]
        DDBCart[(DynamoDB\ncart + TTL)]
        DDBProg[(DynamoDB\nlearner progress)]
        S3[(S3\ncontent + submissions)]
        Cognito[Cognito\nauth + role groups]
=======
        Aurora[(Aurora PostgreSQL\norders, items, customers,\ninventory, loyalty)]
        OS[(OpenSearch\nproduct search index)]
    end

    subgraph Managed[AWS managed - reached via endpoints]
        DDBCat[(DynamoDB\nproduct catalog by PID)]
        DDBCart[(DynamoDB\ncart + TTL)]
        S3[(S3\nproduct images)]
        Cognito[Cognito\nauth]
>>>>>>> origin/main
    end

    CF[CloudFront] -->|OAC| S3
    User --> CF

<<<<<<< HEAD
    App -->|get by course_id| DDBCat
    App -->|read/write cart| DDBCart
    App -->|read/write progress| DDBProg
    App -->|keyword search, returns course_ids| OS
    App -->|checkout, enroll, submit,\ngrade, reporting| Aurora
    App -->|validate token + role| Cognito
=======
    App -->|get by PID| DDBCat
    App -->|read/write cart| DDBCart
    App -->|keyword search, returns PIDs| OS
    App -->|orders, stock decrement,\npoints, history| Aurora
    App -->|validate token| Cognito
>>>>>>> origin/main

    DDBCat -->|DynamoDB Streams| L[Lambda indexer]
    L -->|upsert document| OS
```

### Search-to-detail flow

<<<<<<< HEAD
1. A learner searches for "intro python".
2. The app queries OpenSearch, which returns matching course ids, ranked.
3. The app gets each course_id from the DynamoDB catalog for title, description, price, and content keys.
4. Content loads from CloudFront (OAC to S3).

### Catalog-to-search sync (the main pattern decision)

The catalog source of truth is DynamoDB. OpenSearch mirrors it for search, kept in
sync with DynamoDB Streams and a Lambda indexer:

- An instructor creates or updates a course in DynamoDB.
=======
1. Shopper types "hair shampoo men".
2. App queries OpenSearch, which returns matching PIDs (ranked).
3. App gets each PID from the DynamoDB catalog for price, aisle, image key.
4. Images load from CloudFront (OAC to S3).

### Catalog-to-search sync (the main pattern decision)

The catalog source of truth is DynamoDB. OpenSearch must mirror it for search.
We keep them in sync with DynamoDB Streams and a Lambda indexer:

- Write or update a product once in DynamoDB.
>>>>>>> origin/main
- The stream triggers a Lambda that upserts the document into OpenSearch.

Alternatives considered:

<<<<<<< HEAD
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

## Consequences

- Five data services to operate, each justified. Build order in dev: Aurora, then the DynamoDB catalog and cart, then S3 + CloudFront, then OpenSearch with the stream sync, then Cognito with role groups.
- Aurora gets `prevent_destroy` once created: it is the first crown-jewel data store in the project.
- The catalog and search can be briefly out of sync by the stream and Lambda latency. Acceptable for a course catalog, and documented as a known trade-off.
- The order and enrollment write in one transaction, so a learner is never charged without access and never given access without an order.
- OAC is required over OAI; the security scanners and Security Hub CloudFront.13 enforce it.
=======
- Application dual-write to both stores. Rejected: if one write fails the stores
  diverge, and the app owns consistency it should not.
- Search directly against Aurora or DynamoDB. Rejected: neither does relevance-
  ranked full-text search well.

## Aurora schema (design pointers)

Database name: `shopflow`.

Create the following tables. The reasoning matters more than the exact columns.

1. `customers` - one row per signed-in member.
   - `customer_id` (primary key) = the Cognito sub (UUID).
   - `email`, `created_at`, and either a derived or stored points balance (see
     loyalty note below).
   - Guests do not get a row here.

2. `orders` - the order header, one row per checkout.
   - `order_id` (primary key).
   - `customer_id` (nullable foreign key to `customers`): null for a guest.
   - `guest_email` for guest orders.
   - `status`, `total_amount`, `created_at`.

3. `order_items` - the line items, many per order.
   - `order_item_id` (primary key), `order_id` (foreign key to `orders`).
   - `pid` (the DynamoDB catalog reference, not an enforced foreign key).
   - `quantity`, and `unit_price` captured at purchase time.
   - Why a price snapshot: the catalog price can change later. The order must
     record what the customer actually paid, so never read the live price for a
     past order.

4. `inventory` - stock level per product.
   - `pid` (primary key), `stock_count`.
   - Decrement inside the same transaction as the order insert, with a condition
     that stock is sufficient (stock_count >= quantity), so two shoppers cannot
     oversell the last unit. A product shows as unavailable when stock_count = 0.

5. Loyalty points - two options, pick one:
   - Simple: a `points_balance` column on `customers`.
   - Preferred: a `loyalty_ledger` append-only table (`ledger_id`, `customer_id`,
     `order_id`, `points_delta`, `reason`, `created_at`) and derive the balance by
     summing deltas. More rows, but auditable: you can explain every point earned
     or spent. Earn points in the same transaction as the order.

### Why these tables and not fewer

- `orders` and `order_items` are split (header vs lines) because one order has
  many items. This is standard one-to-many normalization; collapsing them would
  duplicate the header on every line.
- `inventory` is its own table keyed by PID because stock is transactional and
  lives in Aurora, while the rest of the product data lives in DynamoDB. Keeping
  stock next to orders lets the decrement and the order commit in one transaction.
- `customers` is separate so orders reference a customer by id, and so guest
  orders (null customer) and member orders share one orders table.

### Why these tables and not more (for v1)

Do not add product description, aisle, or image columns to Aurora. That data is
DynamoDB's job. Aurora holds only what must be transactional or relational.

## Consequences

- Five data services to operate, each justified. Build order in dev: Aurora,
  then DynamoDB catalog, then S3 + CloudFront, then OpenSearch with the stream
  sync, then Cognito (start guest-only).
- Aurora gets `prevent_destroy` once created: it is the first crown-jewel data
  store in the project.
- The catalog and search can be briefly out of sync by the stream plus Lambda
  latency. Acceptable for a catalog; documented here so it is a known trade-off.
- OAC is required over OAI; the security scanners and Security Hub CloudFront.13
  enforce it.
>>>>>>> origin/main
