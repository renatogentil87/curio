# Variables and types

A variable is a name that refers to a value. In Python you create one by
assigning to it; there is no separate declaration step.

```python
course = "Python Fundamentals"
lessons = 8
price = 39.0
is_free = False
```

## Names point to objects

In Python, every value is an *object*, and a variable is a label attached to
that object. Assigning a variable to another variable gives the same object a
second label; it does not copy it.

```python
a = [1, 2, 3]
b = a          # b and a refer to the same list
b.append(4)
print(a)       # [1, 2, 3, 4]
```

This matters for objects you can change, such as lists. It is the source of
many surprises for new Python programmers.

## The basic types

| Type | Example | What it holds |
|---|---|---|
| `int` | `42`, `-7` | Whole numbers, of any size |
| `float` | `3.14`, `1e-3` | Numbers with a fractional part |
| `str` | `"hello"` | Text |
| `bool` | `True`, `False` | Truth values |
| `NoneType` | `None` | "No value" |

Use `type()` to see the type of a value, and `isinstance()` to check it:

```python
type(lessons)              # <class 'int'>
isinstance(price, float)   # True
```

## Dynamic typing

Python checks types while the program runs, not before. The same name can
refer to values of different types at different times:

```python
value = 10
value = "ten"   # allowed: value now refers to a str
```

That flexibility is convenient, but it also means type mistakes show up only
when the line runs. Python still refuses to mix types silently:

```python
"Lessons: " + 8        # TypeError: can only concatenate str (not "int") to str
"Lessons: " + str(8)   # 'Lessons: 8'
```

## Converting between types

| Call | Result |
|---|---|
| `int("3")` | `3` |
| `float("2.5")` | `2.5` |
| `str(42)` | `"42"` |
| `int(3.9)` | `3` (truncates, does not round) |
| `bool(0)`, `bool("")` | `False` |

`int("three")` raises a `ValueError`, so code that converts user input should
expect that.

## Type hints

You can annotate variables and function parameters with the type you expect.
Python does not enforce hints at run time, but editors and tools like `mypy`
use them to catch mistakes early, and frameworks like FastAPI read them to
validate input.

```python
def lesson_count(course_id: str) -> int:
    ...
```

## Key points

- A variable is a name bound to an object; assignment does not copy.
- The basic types are `int`, `float`, `str`, `bool` and `None`.
- Python is dynamically typed but strongly typed: it will not mix types for
  you.
- Convert explicitly with `int()`, `float()`, `str()` and `bool()`.

*Sample content for the Curio learning platform.*
