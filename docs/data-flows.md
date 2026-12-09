# Curio Data Flows

How a request moves through Curio. This is design documentation (how the system
works), not an architecture decision. The store choices live in
`docs/adr/database_adr.md`; the move from a course marketplace to a corporate LMS has
its own ADR.

Curio is a corporate learning management system. Administrators and managers assign
courses to employees with due dates; learners work through what is assigned to them;
instructors build courses and grade assignments; managers see completion. Nothing is
bought, so there is no cart, order or price.

The theme throughout: the data stores are specialized and simple, and the **API tier
is the orchestrator**. It knows which store serves which question, checks who the
caller is and what their role allows, calls each store for what it is good at, and
assembles one response. The browser talks only to the web tier, and fetches media
directly from CloudFront.

**Roles** (Cognito groups): `learner`, `instructor`, `manager`, `admin`. A person can
have more than one.

Several flows below are planned rather than built. Each section says which roadmap
step builds it.

## 0. Every request: sign-in and identity

Built in roadmap steps 17 and 18.

```mermaid
sequenceDiagram
    actor U as Employee (browser)
    participant ALB as Public ALB
    participant COG as Cognito
    participant WEB as Web tier
    participant API as API tier

    U->>ALB: GET /my-learning
    alt no valid session cookie
        ALB-->>U: redirect to Cognito sign-in
        U->>COG: sign in
        COG-->>U: redirect back with an authorization code
        U->>ALB: callback /oauth2/idpresponse
        ALB->>COG: exchange code for tokens
        ALB-->>U: session cookie, redirect to /my-learning
    end
    ALB->>WEB: request + identity headers signed by the ALB
    WEB->>API: request + the caller's identity
    API->>API: verify the ALB signature, read user_id and groups
    API-->>WEB: data this caller is allowed to see
    WEB-->>U: HTML page
```

Key points:
- **Authentication happens at the ALB**, before any request reaches a container. A
  signed-out visitor never reaches the web tier.
- The ALB passes the user's claims in a header it **signs**. The API verifies that
  signature with the ALB's public key before trusting it; reading the header without
  checking it would let anyone who reaches the tasks claim to be anyone.
- **Authorization happens in the API**: the role decides what a route returns. The
  web tier only renders.
- `/health` is checked by the ALB directly against the targets and never needs a
  session.

## 1. My learning (the learner's home page)

Built in roadmap step 19.

```mermaid
sequenceDiagram
    actor U as Learner
    participant API as API tier
    participant AUR as Aurora (enrollments)
    participant DDB as DynamoDB (catalog, progress)

    U->>API: GET /me/enrollments
    API->>AUR: SELECT course_id, status, due_date FROM enrollments WHERE user_id = ?
    AUR-->>API: assigned courses
    API->>DDB: BatchGetItem(course_ids) on the catalog
    DDB-->>API: titles, categories, lesson counts
    API->>DDB: Query progress per course (user_id, sort key begins with course_id)
    DDB-->>API: lessons completed per course
    API-->>U: list ordered overdue, then by due date, then completed
```

Key points:
- **What is assigned to me, and when it is due, is relational data**, so it lives in
  Aurora `enrollments`.
- Course titles come from the catalog in **one `BatchGetItem`**, not a loop.
- **Overdue** is computed, not stored: `status != 'completed' AND due_date < now()`.
  Storing it would mean a job to keep it up to date.

## 2. Assign a course (manager or admin)

Built in roadmap step 20. Notification is step 28.

```mermaid
sequenceDiagram
    actor M as Manager
    participant API as API tier
    participant AUR as Aurora
    participant SQS as SQS (notifications)

    M->>API: POST /enrollments {course_id, group_id, due_date}
    API->>API: caller has manager or admin role?
    API->>AUR: BEGIN
    API->>AUR: SELECT user_id FROM group_members WHERE group_id = ?
    API->>AUR: INSERT INTO enrollments ... ON CONFLICT (user_id, course_id) DO UPDATE SET due_date = ...
    API->>AUR: COMMIT
    API->>SQS: one message per new enrollment
    API-->>M: N assigned, M due dates updated
```

Key points:
- **One transaction**: either the whole group is assigned or nobody is. A failure
  halfway does not leave half a team assigned.
- **Assigning twice is safe.** The unique constraint on `(user_id, course_id)` turns a
  repeat into an update of the due date, not a duplicate row. A completed course is
  not reset unless the manager explicitly asks for a re-certification.
- **The notification is sent after the commit**, never inside the transaction. If the
  queue is down the assignment still stands and the message can be retried; if the
  commit fails no one is told about an assignment that does not exist.
- The course must exist in the DynamoDB catalog; the API checks before writing.

## 3. Course detail and opening a lesson

Built in roadmap steps 16 and 21.

```mermaid
sequenceDiagram
    actor U as Learner
    participant API as API tier
    participant DDB as DynamoDB (catalog)
    participant AUR as Aurora (enrollments)
    participant S3 as S3 (lesson text)
    participant CF as CloudFront + S3 (video)

    U->>API: GET /courses/c-net-101
    API->>DDB: Query course_id = c-net-101
    DDB-->>API: title, description, lessons[] (lesson_id, title, preview flag, keys)
    API->>AUR: enrollment for (user, c-net-101)?
    AUR-->>API: status, due date, or none
    API-->>U: course page with "Your status"

    U->>API: GET /courses/c-net-101/lessons/l3
    API->>DDB: Query course_id = c-net-101, find lesson l3
    alt enrolled, or the lesson is a preview
        API->>S3: GetObject(content_key from the catalog item)
        S3-->>API: markdown
        API-->>U: lesson text + short-lived signed CloudFront URL for the video
        U->>CF: fetch the video directly
    else not enrolled
        API-->>U: 403 (not assigned to you)
    end
```

Key points:
- The S3 object key comes **from the catalog item, never from the request**. A crafted
  URL cannot make the API read any other object.
- **Lesson text** is small, so the API reads it from S3 and returns it. **Video** is
  large, so the API returns a short-lived **signed CloudFront URL** and the browser
  downloads it directly; video bytes never pass through the API.
- The API is the policy point: the stores do not know who is enrolled.

## 4. Progress and completion

Built in roadmap step 22.

```mermaid
sequenceDiagram
    actor U as Learner
    participant API as API tier
    participant DDB as DynamoDB (progress)
    participant AUR as Aurora (enrollments)

    U->>API: PUT /progress {course_id, lesson_id}
    API->>DDB: PutItem (user_id, sort key c-net-101 + l3, completed_at)
    alt first lesson of the course
        API->>AUR: UPDATE enrollments SET status = 'in_progress'
    end
    API->>DDB: Query (user_id, sort key begins with c-net-101)
    DDB-->>API: lessons done
    alt all lessons done
        API->>AUR: UPDATE enrollments SET status = 'completed', completed_at = now()
    end
    API-->>U: percent complete
```

Key points:
- **Per-lesson progress** is frequent, small and keyed by user, so it lives in
  DynamoDB. The sort key `<course_id>#<lesson_id>` lets one Query return one course's
  progress.
- **The enrollment status** is what reports read, so it lives in Aurora. Two
  granularities, two stores.
- Marking the same lesson twice is harmless: `PutItem` on the same key overwrites.

## 5. Assignments with due dates

Built in roadmap step 23.

```mermaid
sequenceDiagram
    actor U as Learner
    participant API as API tier
    participant S3 as S3 (submissions)
    participant AUR as Aurora

    U->>API: POST /assignments/42/submissions (file name, type)
    API->>AUR: is the user enrolled in the assignment's course? what is its due_date?
    API-->>U: presigned PUT URL for one key under submissions/42/
    U->>S3: upload the file directly
    U->>API: confirm upload
    API->>AUR: INSERT submissions (file_key, submitted_at, late = submitted_at > due_date)
    API-->>U: submitted (marked late if past the due date)
```

Key points:
- The file goes **straight from the browser to S3** with a presigned URL that is valid
  for minutes and only for one key (`submissions/<assignment_id>/<user_id>/<uuid>`).
  The API never handles the bytes.
- **Late work is flagged, not blocked.** Whether a late submission counts is the
  instructor's decision, not the system's.
- Aurora stores only the S3 key and metadata.

## 6. Gradebook (instructor)

Built in roadmap step 24.

```mermaid
sequenceDiagram
    actor I as Instructor
    participant API as API tier
    participant AUR as Aurora

    I->>API: GET /courses/c-net-101/gradebook
    API->>API: caller is an instructor of this course?
    API->>AUR: enrollments JOIN submissions JOIN grades for the course
    AUR-->>API: one row per learner per assignment
    API-->>I: grid of learners x assignments (missing, submitted, late, graded)
    I->>API: POST /submissions/981/grade {points, feedback}
    API->>AUR: INSERT grades (points, graded_by, graded_at)
```

Key points:
- The gradebook is **joins across four tables**, which is why grading lives in Aurora.
- A **missing** submission is an enrolled learner with no submission row, so the query
  starts from `enrollments`, not from `submissions`.
- A regrade inserts a new `grades` row; the latest one counts and the history stays.

## 7. Completion report (manager or admin)

Built in roadmap step 25.

```mermaid
sequenceDiagram
    actor M as Manager
    participant API as API tier
    participant AUR as Aurora

    M->>API: GET /reports/completion?group_id=7&course_id=c-sec-101
    API->>API: caller manages group 7, or is an admin?
    API->>AUR: SELECT status, overdue, count(*) FROM enrollments JOIN group_members ... GROUP BY 1, 2
    AUR-->>API: counts
    API-->>M: assigned / in progress / completed / overdue, with drill-down to names
```

Key points:
- Read-only SQL over `enrollments`; no data is copied for reporting.
- A manager sees only their own groups. The check happens in the API before the query
  runs.
- At larger scale, reports would move to a read replica or an analytics store so they
  cannot slow down the learner-facing pages.

## 8. Notifications and reminders

Built in roadmap step 28.

```mermaid
sequenceDiagram
    participant SQS as SQS
    participant L as Lambda (notifier)
    participant EB as EventBridge Scheduler
    participant AUR as Aurora
    actor U as Learner

    SQS->>L: "course assigned" message
    L->>U: email: you have been assigned c-sec-101, due 2027-01-15
    EB->>L: daily: send due-date reminders
    L->>AUR: enrollments due in 3 days, not completed
    L->>U: reminder email
```

Key points:
- Notifications are **asynchronous**, so assigning a course to 500 people returns
  quickly.
- SQS delivers at least once, so the worker must be **idempotent**: it records which
  message it has sent and skips repeats.
- Failed messages go to a **dead-letter queue** instead of being lost or retried
  forever.

## 9. Search

Built in roadmap step 27. Category browsing (built) uses the catalog GSI directly.

```mermaid
sequenceDiagram
    actor U as Employee
    participant API as API tier
    participant OS as OpenSearch
    participant DDB as DynamoDB (catalog)

    U->>API: GET /search?q=vpc
    API->>OS: query "vpc"
    OS-->>API: ranked course_ids
    API->>DDB: BatchGetItem(course_ids)
    DDB-->>API: title, category, lesson count per course
    API-->>U: course cards
```

Key points:
- OpenSearch returns **course_ids**, ranked. DynamoDB supplies the details in one batch.
- The catalog is the source of truth; a Lambda on the catalog's DynamoDB stream keeps
  the search index in sync.

## The principle

Each question lands in the store whose access pattern fits it:

| Access pattern | Store |
|----------------|-------|
| Who is signed in, and their roles | Cognito (verified at the ALB) |
| Lookup by id and by category (catalog) | DynamoDB |
| Frequent small writes keyed by user (lesson progress) | DynamoDB |
| Who is assigned what, due dates, groups, grades, reports | Aurora |
| Full-text, relevance-ranked search | OpenSearch |
| Files (lesson text and video, submissions) | S3, with video served by CloudFront |
| Work that can happen later (notifications, reminders) | SQS, Lambda, EventBridge Scheduler |

The API tier holds the intelligence: it knows these mappings, checks the caller's role,
orchestrates the calls, and composes the result. The data tier stays simple and
specialized. Store calls should be composed so one slow or missing dependency degrades
part of a page rather than failing the whole page.
