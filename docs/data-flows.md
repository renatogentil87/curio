# Curio Data Flows

How a request moves through the data tier. This is design documentation (how the
system works), not an architecture decision. The decisions and the store choices
live in `docs/adr/database_adr.md`; this doc shows the runtime orchestration.

The theme throughout: the data stores are specialized and simple, and the **app
tier (FastAPI API) is the orchestrator**. It knows which store serves which access
pattern, calls each for what it is good at, enforces authorization, and assembles
one response. The browser talks only to the app tier (and fetches media directly
from CloudFront).

## 1. Search results page

A learner searches for "learn python".

```mermaid
sequenceDiagram
    actor U as Learner (browser)
    participant API as App tier (FastAPI)
    participant OS as OpenSearch
    participant DDB as DynamoDB (catalog)
    participant CF as CloudFront + S3

    U->>API: GET /search?q=python
    API->>OS: query "python"
    OS-->>API: ranked course_ids [c-101, c-233, ...]
    API->>DDB: BatchGetItem(course_ids)
    DDB-->>API: title, description, price, image_key per course
    API-->>U: JSON list of course cards (incl. CloudFront image URLs)
    U->>CF: GET each image URL (direct, not through the API)
    CF-->>U: image bytes
```

Key points:
- OpenSearch returns **course_ids**, not full detail. It owns relevance-ranked
  keyword search.
- The app fetches detail for all ids in **one `BatchGetItem`** against DynamoDB,
  not a loop of single reads.
- The app returns **CloudFront URLs** for images, never the image bytes. The
  browser loads media directly from CloudFront, so media never passes through the
  API.

## 2. Course detail page (with a free first lesson)

```mermaid
sequenceDiagram
    actor U as Learner (browser)
    participant API as App tier (FastAPI)
    participant DDB as DynamoDB (catalog)
    participant AUR as Aurora (enrollments)
    participant CF as CloudFront + S3

    U->>API: GET /courses/c-101
    API->>DDB: GetItem(c-101)
    DDB-->>API: title, price, lessons[], image_key, free flags
    API-->>U: course detail (CloudFront URLs for image + free lesson)
    Note over API,AUR: Paid lesson requested
    U->>API: GET /courses/c-101/lessons/5
    API->>AUR: is this user enrolled and active in c-101?
    AUR-->>API: yes / no
    alt enrolled (or lesson is free)
        API-->>U: short-lived signed CloudFront URL
        U->>CF: fetch lesson video
    else not enrolled
        API-->>U: 403 (buy the course)
    end
```

Key points:
- Course detail is a get-by-id against the **DynamoDB catalog**.
- A **free** lesson is returned to anyone; a **paid** lesson is gated: the app
  checks **Aurora `enrollments`** first, then hands back a **short-lived signed
  CloudFront URL** so paid content is not publicly linkable.
- The app is the policy point. The stores do not enforce this; the orchestrator
  does.

## 3. Purchase (cart to enrollment)

```mermaid
sequenceDiagram
    actor U as Learner (browser)
    participant API as App tier (FastAPI)
    participant DDB as DynamoDB (cart, TTL)
    participant AUR as Aurora

    U->>API: add course to cart
    API->>DDB: put cart item (with TTL)
    U->>API: POST /checkout
    Note over API,AUR: one transaction
    API->>AUR: INSERT orders
    API->>AUR: INSERT order_items (unit_price captured now)
    API->>AUR: INSERT enrollments (one per course)
    AUR-->>API: commit
    API->>DDB: clear the cart
    API-->>U: order confirmation + access granted
```

Key points:
- The cart lives in **DynamoDB with a TTL** (ephemeral, high write), not Aurora.
- Checkout writes **orders, order_items, and enrollments in one Aurora
  transaction**, so a learner is never charged without access and never enrolled
  without an order. Payment is stubbed; the order is recorded as paid.
- `order_items.unit_price` captures the price at purchase time, independent of any
  later catalog price change.
- A free course skips the cart and order and writes only an enrollment.

## 4. Taking the course

```mermaid
sequenceDiagram
    actor U as Learner (browser)
    participant API as App tier (FastAPI)
    participant DDB as DynamoDB (progress)
    participant AUR as Aurora (enrollments)

    U->>API: mark lesson complete
    API->>DDB: update progress (user, course, lesson)
    U->>API: finished the last lesson
    API->>AUR: UPDATE enrollments.status = 'completed'
```

Key points:
- **Per-lesson progress** is high-frequency key-value, keyed by (user, course),
  so it lives in **DynamoDB**.
- The **coarse enrollment status** (active / completed / dropped) lives in
  **Aurora `enrollments`**. Two granularities, two stores.

## 5. Assignments and grading

```mermaid
sequenceDiagram
    actor U as Learner (browser)
    participant API as App tier (FastAPI)
    participant S3 as S3
    participant AUR as Aurora
    actor I as Instructor

    U->>API: submit assignment (file)
    API->>S3: upload file
    S3-->>API: object key
    API->>AUR: INSERT submissions (file_key + metadata)
    I->>API: grade submission
    API->>AUR: INSERT grades (points, graded_by)
```

Key points:
- The submission **file** goes to **S3**; Aurora `submissions` stores only the
  **S3 key** plus metadata.
- **grades** is a separate row from the submission, so a regrade adds a row and
  the history stays visible.

## The principle

Each step lands in the store whose access pattern fits it:

| Access pattern | Store |
|----------------|-------|
| Full-text, relevance-ranked search | OpenSearch |
| Lookup by id (catalog); ephemeral/high-write (cart, progress) | DynamoDB |
| Transactional and relational (money, enrollment, grades) | Aurora |
| Binaries (course media, uploads) | S3 (served via CloudFront) |

The app tier holds the intelligence: it knows these mappings, orchestrates the
calls, enforces authorization, and composes the result. The data tier stays simple
and specialized. Store calls should be composed so one slow or missing dependency
degrades gracefully rather than failing the whole page.
