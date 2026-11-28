# ADR: ShopFlow Data Stores (Polyglot Persistence)

Status: Accepted
Date: 2026-11-28
Context: dev environment first; the same design promotes to stage and prod.

## Context

ShopFlow is a Walmart-style storefront. Users search products by keyword, view a
product page (price, aisle, image), add to a cart, and check out. Guests can buy
without an account; signed-in members get purchase history and loyalty points.
Stock is tracked and a product shows as unavailable when it runs out.

No single database serves all of these access patterns well, so we use a store
per job (polyglot persistence). Each choice below is driven by the access
pattern, not by "structured vs unstructured".

## Decision: store per workload

| Store | Serves | Why this store |
|-------|--------|----------------|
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

### VPC placement (dev)

Only the VPC-bound services sit in private subnets:

- Aurora: private data subnets.
- OpenSearch: private subnets.

The managed, serverless services are reached over endpoints, not placed in a subnet:

- DynamoDB: Gateway VPC endpoint (app tier to DynamoDB stays on the AWS network).
- S3: Gateway VPC endpoint (app tier to S3). Separate from the CloudFront path.
- CloudFront to S3: OAC, an edge path, not through the VPC.
- Cognito: public AWS endpoint (auth happens from the browser and the app tier).

## Interconnection

```mermaid
flowchart TD
    User([Shopper])
    Web[Web tier - FastAPI/Jinja]
    App[App tier - FastAPI API]

    User --> Web --> App

    subgraph VPC[dev VPC private subnets]
        Aurora[(Aurora PostgreSQL\norders, items, customers,\ninventory, loyalty)]
        OS[(OpenSearch\nproduct search index)]
    end

    subgraph Managed[AWS managed - reached via endpoints]
        DDBCat[(DynamoDB\nproduct catalog by PID)]
        DDBCart[(DynamoDB\ncart + TTL)]
        S3[(S3\nproduct images)]
        Cognito[Cognito\nauth]
    end

    CF[CloudFront] -->|OAC| S3
    User --> CF

    App -->|get by PID| DDBCat
    App -->|read/write cart| DDBCart
    App -->|keyword search, returns PIDs| OS
    App -->|orders, stock decrement,\npoints, history| Aurora
    App -->|validate token| Cognito

    DDBCat -->|DynamoDB Streams| L[Lambda indexer]
    L -->|upsert document| OS
```

### Search-to-detail flow

1. Shopper types "hair shampoo men".
2. App queries OpenSearch, which returns matching PIDs (ranked).
3. App gets each PID from the DynamoDB catalog for price, aisle, image key.
4. Images load from CloudFront (OAC to S3).

### Catalog-to-search sync (the main pattern decision)

The catalog source of truth is DynamoDB. OpenSearch must mirror it for search.
We keep them in sync with DynamoDB Streams and a Lambda indexer:

- Write or update a product once in DynamoDB.
- The stream triggers a Lambda that upserts the document into OpenSearch.

Alternatives considered:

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
