"""lms pivot: drop orders, add assignment fields and groups

Revision ID: b7e4c2a91f30
Revises: 39da7426e944
Create Date: 2026-12-09

Curio moved from a course marketplace to a corporate LMS: courses are assigned
to employees with due dates, not bought. This removes the purchase tables and
adds what assignment needs (who assigned it, when it is due, completion, groups).
"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = "b7e4c2a91f30"
down_revision: Union[str, Sequence[str], None] = "39da7426e944"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Upgrade schema."""
    # 1. enrollments.order_id is a foreign key to orders, so it must go first or
    #    orders cannot be dropped. PostgreSQL drops the FK constraint with the column.
    op.drop_column("enrollments", "order_id")

    # 2. Purchase tables: children before parents.
    op.drop_table("order_items")
    op.drop_table("orders")

    # 3. Assignment fields. Nullable or defaulted, so existing rows stay valid.
    op.add_column("enrollments", sa.Column("assigned_by", sa.String(), nullable=True))
    op.add_column(
        "enrollments",
        sa.Column("assigned_at", sa.DateTime(timezone=True),
                  server_default=sa.text("now()"), nullable=False),
    )
    op.add_column("enrollments", sa.Column("due_date", sa.DateTime(timezone=True), nullable=True))
    op.add_column("enrollments", sa.Column("completed_at", sa.DateTime(timezone=True), nullable=True))
    # Named, so downgrade() can drop it by name.
    op.create_foreign_key(
        "fk_enrollments_assigned_by", "enrollments", "users", ["assigned_by"], ["user_id"]
    )

    # 4. New status vocabulary: assigned | in_progress | completed.
    op.execute("UPDATE enrollments SET status = 'assigned' WHERE status = 'active'")
    op.alter_column("enrollments", "status", server_default="assigned")

    # 5. Groups, so a manager can assign a course to a whole team.
    op.create_table(
        "groups",
        sa.Column("group_id", sa.BigInteger(), primary_key=True, autoincrement=True),
        sa.Column("name", sa.String(), nullable=False, unique=True),
        sa.Column("created_at", sa.DateTime(timezone=True),
                  server_default=sa.text("now()"), nullable=False),
    )
    op.create_table(
        "group_members",
        sa.Column("group_id", sa.BigInteger(),
                  sa.ForeignKey("groups.group_id", ondelete="CASCADE"), nullable=False),
        sa.Column("user_id", sa.String(), sa.ForeignKey("users.user_id"), nullable=False),
        sa.Column("added_at", sa.DateTime(timezone=True),
                  server_default=sa.text("now()"), nullable=False),
        # Two-column primary key: a person cannot be in the same group twice.
        sa.PrimaryKeyConstraint("group_id", "user_id", name="pk_group_members"),
    )


def downgrade() -> None:
    """Downgrade schema. Restores the structure; data in dropped tables is not restored."""
    op.drop_table("group_members")
    op.drop_table("groups")

    op.alter_column("enrollments", "status", server_default="active")
    op.execute("UPDATE enrollments SET status = 'active' WHERE status IN ('assigned', 'in_progress')")

    op.drop_constraint("fk_enrollments_assigned_by", "enrollments", type_="foreignkey")
    op.drop_column("enrollments", "completed_at")
    op.drop_column("enrollments", "due_date")
    op.drop_column("enrollments", "assigned_at")
    op.drop_column("enrollments", "assigned_by")

    # Same definitions as revision 39da7426e944.
    op.create_table(
        "orders",
        sa.Column("order_id", sa.BigInteger(), primary_key=True, autoincrement=True),
        sa.Column("user_id", sa.String(), sa.ForeignKey("users.user_id"), nullable=False),
        sa.Column("status", sa.String(), nullable=False, server_default="PAID"),
        sa.Column("total_amount", sa.Numeric(12, 2), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True),
                  server_default=sa.text("now()"), nullable=False),
    )
    op.create_table(
        "order_items",
        sa.Column("order_item_id", sa.BigInteger(), primary_key=True, autoincrement=True),
        sa.Column("order_id", sa.BigInteger(), sa.ForeignKey("orders.order_id"), nullable=False),
        sa.Column("course_id", sa.String(), nullable=False),
        sa.Column("unit_price", sa.Numeric(12, 2), nullable=False),
    )
    op.add_column("enrollments", sa.Column("order_id", sa.BigInteger(), nullable=True))
    op.create_foreign_key(
        "enrollments_order_id_fkey", "enrollments", "orders", ["order_id"], ["order_id"]
    )
