# Curio Data Schema

The current shape of every table Curio stores data in. This is reference documentation
(how the data is laid out), not a decision record. The reasons for each store are in
`docs/adr/database_adr.md` and `docs/adr/lms_pivot_adr.md`; how requests use these
tables is in `docs/data-flows.md`.

## Aurora PostgreSQL

- **Database:** `curio`
- **Migrations:** Alembic, in `app/api/migrations/versions/`. Current head:
  `b7e4c2a91f30` (LMS pivot), which revises `39da7426e944` (core tables).
- Check a database's version with `SELECT version_num FROM alembic_version;`.
- `course_id` columns refer to the DynamoDB catalog. They are not foreign keys, because
  the catalog is in a different engine. The API checks that a course exists before
  writing.

### `users`

One row per person who signs in.

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `user_id` | varchar | no | | Primary key. The Cognito `sub` |
| `email` | varchar | no | | Unique |
| `role` | varchar | no | | Primary role for queries. Cognito groups are the source of truth: `learner`, `instructor`, `manager`, `admin` |
| `created_at` | timestamptz | no | `now()` | |

### `groups` (new in `b7e4c2a91f30`)

A team that courses can be assigned to.

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `group_id` | bigint | no | auto-increment | Primary key |
| `name` | varchar | no | | Unique |
| `created_at` | timestamptz | no | `now()` | |

### `group_members` (new in `b7e4c2a91f30`)

Who belongs to which group.

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `group_id` | bigint | no | | Foreign key to `groups`, `ON DELETE CASCADE` |
| `user_id` | varchar | no | | Foreign key to `users` |
| `added_at` | timestamptz | no | `now()` | |

- Primary key `pk_group_members` on (`group_id`, `user_id`): a person cannot be in the
  same group twice.
- Deleting a group removes its memberships; it does not remove anyone's enrollments.

### `enrollments` (changed in `b7e4c2a91f30`)

One course assigned to one person.

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `enrollment_id` | bigint | no | auto-increment | Primary key |
| `user_id` | varchar | no | | Foreign key to `users`. The learner |
| `course_id` | varchar | no | | Catalog reference |
| `status` | varchar | no | `'assigned'` | `assigned`, `in_progress` or `completed`. **Changed:** the default was `'active'` |
| `enrolled_at` | timestamptz | no | `now()` | When the row was created |
| `assigned_by` | varchar | yes | | **New.** Foreign key `fk_enrollments_assigned_by` to `users`. The manager or admin who assigned it. Null leaves room for self-enrolment later |
| `assigned_at` | timestamptz | no | `now()` | **New.** When it was assigned |
| `due_date` | timestamptz | yes | | **New.** When it has to be finished. Null means no deadline |
| `completed_at` | timestamptz | yes | | **New.** Set when `status` becomes `completed` |

- Unique constraint `uq_enrollment_user_course` on (`user_id`, `course_id`). Assigning
  the same course twice updates the due date instead of adding a row.
- **Removed:** `order_id` (it pointed to the dropped `orders` table).
- **Overdue** is not stored. It is worked out when needed:
  `status <> 'completed' AND due_date < now()`.

### `assignments`

Work an instructor sets for a course. Unchanged.

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `assignment_id` | bigint | no | auto-increment | Primary key |
| `course_id` | varchar | no | | Catalog reference |
| `title` | varchar | no | | |
| `due_date` | timestamptz | yes | | When submissions are due |
| `max_points` | integer | no | `100` | |

### `submissions`

A learner's work for an assignment. Unchanged.

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `submission_id` | bigint | no | auto-increment | Primary key |
| `assignment_id` | bigint | no | | Foreign key to `assignments` |
| `user_id` | varchar | no | | Foreign key to `users` |
| `file_key` | varchar | no | | S3 object key of the uploaded file |
| `status` | varchar | no | `'submitted'` | |
| `submitted_at` | timestamptz | no | `now()` | Compared with the assignment's `due_date` to flag late work |

### `grades`

A score for a submission. Unchanged.

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `grade_id` | bigint | no | auto-increment | Primary key |
| `submission_id` | bigint | no | | Foreign key to `submissions` |
| `points` | integer | no | | |
| `graded_by` | varchar | no | | Foreign key to `users`. The instructor |
| `graded_at` | timestamptz | no | `now()` | |

A regrade inserts a new row, so the grading history stays visible. The latest row is
the current grade.

### Removed in `b7e4c2a91f30`

| Table | What it held |
|---|---|
| `orders` | One row per checkout: `order_id`, `user_id`, `status`, `total_amount`, `created_at` |
| `order_items` | The courses in an order: `order_item_id`, `order_id`, `course_id`, `unit_price` |

The migration's `downgrade()` recreates both tables and `enrollments.order_id`, but not
their data.

### Relationships

```mermaid
erDiagram
    users ||--o{ enrollments : "is assigned"
    users ||--o{ enrollments : "assigns (assigned_by)"
    users ||--o{ group_members : "belongs to"
    groups ||--o{ group_members : "has"
    assignments ||--o{ submissions : "receives"
    users ||--o{ submissions : "submits"
    submissions ||--o{ grades : "is graded"
    users ||--o{ grades : "grades (graded_by)"
```

`enrollments.course_id` and `assignments.course_id` point to the DynamoDB catalog, so
they do not appear as relationships here.

## DynamoDB

All tables use on-demand capacity and point-in-time recovery. Names are prefixed with
the environment, for example `dev-course-catalog`.

| Table | Partition key | Sort key | Extras | Holds |
|---|---|---|---|---|
| `<env>-course-catalog` | `course_id` | `category` | GSI `category` (partition `category`, sort `course_id`); Streams `NEW_AND_OLD_IMAGES` | Courses: `title`, `description`, `level`, `instructor`, `image_key`, `lessons[]` (`lesson_id`, `title`, `free`, `content_key`). `free` marks preview lessons anyone can open |
| `<env>-user-progress` | `user_id` | `course_lesson_id` (`<course_id>#<lesson_id>`) | | One item per lesson a learner has finished |
| `<env>-cart` | `user_id` | `course_id` | TTL on `expires_at` | **Being removed** (roadmap step 15). Unused since the LMS pivot |

- The catalog key is composite, so getting one course is a `Query` on `course_id`, not a
  `GetItem`.
- `price` is being removed from catalog items (roadmap step 15).

## S3

| Bucket | Key layout | Holds |
|---|---|---|
| `<env>-curio-videos` | `courses/<course_id>/<lesson_id>-<slug>.md`, and later `.mp4` and `cover.jpg` | Lesson content. The API reads a lesson's key from the catalog item, never from the request |
| (planned) | `submissions/<assignment_id>/<user_id>/<uuid>` | Assignment uploads, through presigned URLs |
