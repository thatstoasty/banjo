"""Hands values from a worker thread to the loop, through a `Mailbox`.

Compile this rather than using `mojo run`, as `pixi run tests` does. Under
`mojo run`, Mojo 1.3 often aborts a `TaskGroup` with "destroying a non-available
AsyncValue isn't implemented".
"""
from std.runtime._asyncrt import TaskGroup

from std.testing import TestSuite, assert_equal, assert_false, assert_true
from std.time import monotonic, sleep

from banjo.task import Mailbox


__async def _send_int[o: MutOrigin](box: Pointer[Mailbox[Int], o], value: Int) -> None:
    box[].post(value)


__async def _send_string[o: MutOrigin](box: Pointer[Mailbox[String], o], text: String) -> None:
    # Built on the worker's thread and owned by the reader's, which is the
    # whole point: the payload is not a word, it has heap storage.
    var built = String("[", text, "] from a worker")
    box[].post(built^)


__async def _send_rows[o: MutOrigin](box: Pointer[Mailbox[List[String]], o]) -> None:
    var rows = List[String]()
    for i in range(5):
        rows.append(String("row ", i))
    box[].post(rows^)


def _collect[T: Movable & Deinitable](mut box: Mailbox[T]) raises -> T:
    """Polls until a value lands, the way an update loop does each frame.

    The deadline turns a lost value into a failure instead of a hang.
    """
    var deadline = monotonic() + 10_000_000_000
    while monotonic() < deadline:
        var got = box.take()
        if got:
            return got.take()
        sleep(0.001)
    raise Error("nothing was posted within 10 seconds")


def test_nothing_pending_before_a_post() raises:
    var box = Mailbox[Int]()
    assert_false(box.take().__bool__())


def test_an_int_crosses_the_thread_boundary() raises:
    var box = Mailbox[Int]()
    var group = TaskGroup()
    group.create_task(_send_int(Pointer(to=box), 1274))

    var got = _collect(box)
    group.wait()

    assert_equal(got, 1274)
    _ = box^


def test_a_string_crosses_the_thread_boundary() raises:
    var box = Mailbox[String]()
    var group = TaskGroup()
    # Held until the join. A task borrows its arguments, and Mojo 1.3 frees a
    # temporary passed here before the task runs, which crashes the worker.
    var text = String("hello")
    group.create_task(_send_string(Pointer(to=box), text))

    var got = _collect(box)
    group.wait()
    _ = text^

    assert_equal(got, "[hello] from a worker")
    _ = box^


def test_a_collection_crosses_the_thread_boundary() raises:
    var box = Mailbox[List[String]]()
    var group = TaskGroup()
    group.create_task(_send_rows(Pointer(to=box)))

    var got = _collect(box)
    group.wait()

    assert_equal(len(got), 5)
    assert_equal(got[4], "row 4")
    _ = box^


def test_a_value_is_delivered_exactly_once() raises:
    var box = Mailbox[Int]()
    var group = TaskGroup()
    group.create_task(_send_int(Pointer(to=box), 7))

    assert_equal(_collect(box), 7)
    group.wait()

    assert_false(box.take().__bool__())
    _ = box^


def test_cancelling_is_visible_to_the_task() raises:
    var box = Mailbox[Int]()
    assert_false(box.is_cancelled())
    box.cancel()
    assert_true(box.is_cancelled())
    _ = box^


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()
