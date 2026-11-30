"""create core tables

Revision ID: 39da7426e944
Revises: 
Create Date: 2026-11-29 20:16:51.498565

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = '39da7426e944'
down_revision: Union[str, Sequence[str], None] = None
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Upgrade schema."""
    op.create_table(
        "users",
        sa.Column("user_id", sa.String(), primary_key=True),      # Cognito sub
        sa.Column("email", sa.String(), nullable=False, unique=True),
        sa.Column("role", sa.String(), nullable=False),           # student | instructor | admin
        sa.Column("created_at", sa.DateTime(timezone=True),
                  server_default=sa.text("now()"), nullable=False),
    )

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
        sa.Column("course_id", sa.String(), nullable=False),      # DynamoDB catalog reference
        sa.Column("unit_price", sa.Numeric(12, 2), nullable=False),  # price at purchase
    )

    op.create_table(
        "enrollments",
        sa.Column("enrollment_id", sa.BigInteger(), primary_key=True, autoincrement=True),
        sa.Column("user_id", sa.String(), sa.ForeignKey("users.user_id"), nullable=False),
        sa.Column("course_id", sa.String(), nullable=False),      # DynamoDB catalog reference
        sa.Column("order_id", sa.BigInteger(), sa.ForeignKey("orders.order_id"), nullable=True),
        sa.Column("status", sa.String(), nullable=False, server_default="active"),
        sa.Column("enrolled_at", sa.DateTime(timezone=True),
                  server_default=sa.text("now()"), nullable=False),
        sa.UniqueConstraint("user_id", "course_id", name="uq_enrollment_user_course"),
    )

    op.create_table(
        "assignments",
        sa.Column("assignment_id", sa.BigInteger(), primary_key=True, autoincrement=True),
        sa.Column("course_id", sa.String(), nullable=False),      # DynamoDB catalog reference
        sa.Column("title", sa.String(), nullable=False),
        sa.Column("due_date", sa.DateTime(timezone=True), nullable=True),
        sa.Column("max_points", sa.Integer(), nullable=False, server_default="100"),
    )

    op.create_table(
        "submissions",
        sa.Column("submission_id", sa.BigInteger(), primary_key=True, autoincrement=True),
        sa.Column("assignment_id", sa.BigInteger(),
                  sa.ForeignKey("assignments.assignment_id"), nullable=False),
        sa.Column("user_id", sa.String(), sa.ForeignKey("users.user_id"), nullable=False),
        sa.Column("file_key", sa.String(), nullable=False),       # S3 object key
        sa.Column("status", sa.String(), nullable=False, server_default="submitted"),
        sa.Column("submitted_at", sa.DateTime(timezone=True),
                  server_default=sa.text("now()"), nullable=False),
    )

    op.create_table(
        "grades",
        sa.Column("grade_id", sa.BigInteger(), primary_key=True, autoincrement=True),
        sa.Column("submission_id", sa.BigInteger(),
                  sa.ForeignKey("submissions.submission_id"), nullable=False),
        sa.Column("points", sa.Integer(), nullable=False),
        sa.Column("graded_by", sa.String(), sa.ForeignKey("users.user_id"), nullable=False),
        sa.Column("graded_at", sa.DateTime(timezone=True),
                  server_default=sa.text("now()"), nullable=False),
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_table("grades")
    op.drop_table("submissions")
    op.drop_table("assignments")
    op.drop_table("enrollments")
    op.drop_table("order_items")
    op.drop_table("orders")
    op.drop_table("users")
