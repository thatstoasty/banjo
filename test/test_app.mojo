from std.testing import TestSuite, assert_equal, assert_true
from std.utils.variant import Variant

from termctl.event.event import Event, KeyCode, KeyEvent, KeyModifiers

from banjo.app import Program, dispatch


@fieldwise_init
struct Quit(TrivialRegisterPassable):
    pass


@fieldwise_init
struct Step(TrivialRegisterPassable):
    pass


@fieldwise_init
struct Up(TrivialRegisterPassable):
    pass


@fieldwise_init
struct Spin(TrivialRegisterPassable):
    pass


@fieldwise_init
struct Loaded(TrivialRegisterPassable):
    var session: Int


@fieldwise_init
struct Phase(TrivialRegisterPassable):
    var value: UInt8


union Msg(ImplicitlyCopyable):
    case key(KeyEvent)
    case quit(Quit)
    case step(Step)
    case up(Up)
    case spin(Spin)
    case loaded(Loaded)
    case phase(Phase)


struct Counter(Program):
    comptime Msg = Msg

    var last_key: String
    var index: Int
    var phase: Phase
    var done: Bool
    var session: Optional[Int]
    var steps: Int
    var updates: Int

    def __init__(out self):
        self.last_key = ""
        self.index = 0
        self.phase = Phase(0)
        self.done = False
        self.session = None
        self.steps = 0
        self.updates = 0

    @staticmethod
    def on_event(event: Event) raises -> Optional[Msg]:
        return None

    def on_tick(mut self, tag: Int) raises -> Optional[Msg]:
        return None

    def on_result(mut self, value: Int) raises -> Optional[Msg]:
        return None

    def update(mut self, msg: Msg) raises -> Optional[Msg]:
        self.updates += 1
        match msg:
            case .quit(_):
                self.done = True
            case .step(_):
                self.steps += 1
                if self.steps < 3:
                    return Msg.step(Step())
            case .key(_):
                return Msg.quit(Quit())
            case _:
                pass
        return None

    def view(self) raises -> String:
        return String()

    def is_done(self) -> Bool:
        return self.done


def test_dispatch_delivers_the_message() raises:
    var app = Counter()
    dispatch(app, Msg.quit(Quit()))
    assert_true(app.done)
    assert_equal(app.updates, 1)


def test_dispatch_delivers_a_key_and_its_follow_up() raises:
    var app = Counter()
    dispatch(app, Msg.key(KeyEvent(KeyCode.from_string("q"), KeyModifiers.NONE)))
    assert_true(app.done)
    assert_equal(app.updates, 2)


def test_dispatch_runs_follow_ups_to_completion() raises:
    var app = Counter()
    dispatch(app, Msg.step(Step()))
    assert_equal(app.steps, 3)
    assert_equal(app.updates, 3)


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()
