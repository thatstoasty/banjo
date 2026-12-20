from std.time import sleep
from termctl.terminal.tty import TTY, Mode
from termctl.event.read import EventReader
from termctl.event.event import Event, KeyCode, KeyEvent
import mog
from mog import Position, Profile
from banjo.app import Program


trait MsgType(Writable, Equatable):
    ...


@fieldwise_init
struct State(TrivialRegisterPassable, MsgType):
    var value: UInt8
    comptime START = Self(0)
    comptime MENU = Self(1)
    comptime END = Self(2)


union Msg(ImplicitlyCopyable):
    """Everything this app can be told."""

    case key(KeyEvent)
    case exit()
    case increment()
    case decrement()
    case spin()
    """Advances the loading indicator one frame."""
    case loaded(Int)
    """A background task's result, a session id, on its way into the model."""
    case state(State)


def handle_event(event: Event) raises -> Optional[Msg]:
    """Handles events from the TUI.

    Args:
        event: The event to handle.

    Returns:
        An optional message to update the model with. This can be None if no update is needed.
    """
    var maybe_key = event.as_key_event()
    if maybe_key:
        var key = maybe_key.value()
        if key.code == KeyCode.from_string("q"):
            return Msg.exit()
        elif key.code == KeyCode.up():
            return Msg.decrement()
        elif key.code == KeyCode.down():
            return Msg.increment()
        else:
            return Msg.key(key)
    return


comptime LEFT = mog.Style(
    Profile.ansi,
    width=20,
    height=5,
    border=mog.Border.ROUNDED,
    padding=mog.Padding(1, 0),
).border_foreground(mog.Color(8))
comptime RIGHT = LEFT.text_alignment(Position.CENTER)
comptime BORDER = mog.Style(
    Profile.ansi,
    width=50,
    height=5,
    padding=mog.Padding(1, 0),
    alignment=mog.Alignment(Position.CENTER),
    border=mog.Border.ROUNDED,
).border_foreground(mog.Color(5))
comptime OPTION = mog.Style(Profile.ansi, foreground=mog.Color(2))
comptime SPIN_TIMER = 0
"""Tag for the timer that advances the loading indicator."""
comptime SPINNER = StaticString("|/-\\")
"""Frames of the loading indicator."""


@fieldwise_init
struct Model(Program):
    comptime Msg = Msg

    var last_key: String
    var index: Int
    var state: State
    var done: Bool
    """Flag indicating if the TUI is done running. This is used to stop the TUI loop."""
    var session: Optional[Int]
    """Session id, once the background task reports it."""
    var spin: Int
    """Frame counter for the loading indicator."""

    def __init__(out self):
        self.last_key = ""
        self.index = 0
        self.state = State.START
        self.done = False
        self.session = None
        self.spin = 0

    @staticmethod
    def on_event(event: Event) raises -> Optional[Msg]:
        """Translates a terminal event into a message.

        Args:
            event: The event read from the terminal.

        Returns:
            The message to apply, or None to ignore the event.

        Raises:
            Error: If the event cannot be interpreted.
        """
        return handle_event(event)

    def on_tick(mut self, tag: Int) raises -> Optional[Msg]:
        """Decides what each registered timer means right now.

        Once the session has landed there is nothing left to animate, so this
        goes quiet and the runtime stops rebuilding an unchanged frame.

        Args:
            tag: The tag the timer was registered with.

        Returns:
            The message to apply, or None to let this tick pass.
        """
        if tag == SPIN_TIMER and not self.session:
            return Msg.spin()
        return None

    def on_result(mut self, value: Int) raises -> Optional[Msg]:
        """Turns the background task's result into a message.

        Args:
            value: The session id the task reported.

        Returns:
            The message carrying it into the model.
        """
        return Msg.loaded(value)

    def is_done(self) -> Bool:
        """Reports whether the app has been quit.

        Returns:
            True once the user has pressed q.
        """
        return self.done

    def update(mut self, msg: Msg) raises -> Optional[Msg]:
        match msg:
            case .exit():
                self.done = True
            case .state(state):
                if state == State.MENU or state == State.END:
                    self.state = state
            case .spin():
                self.spin += 1
            case .loaded(session):
                self.session = session
            case .increment():
                if self.state == State.MENU and self.index == 0:
                    self.index += 1
            case .decrement():
                if self.state == State.MENU and self.index == 1:
                    self.index -= 1
            case .key(key):
                self.last_key = String(key)
                if key.code == KeyCode.enter():
                    if self.state == State.START:
                        return Msg.state(State.MENU)
                    elif self.state == State.MENU:
                        return Msg.state(State.END)
        return None

    def session_view(self) -> String:
        """Renders the session id, or the indicator while it is still loading.

        Returns:
            A one-line status string.
        """
        if self.session:
            return String("Session: ", self.session.value())
        if self.spin == 0:
            # No spin timer has ticked, so nothing is loading -- this app was
            # started without a background task. Say nothing rather than
            # showing an indicator that will never resolve.
            return String()
        return String(SPINNER[byte = self.spin % 4], " connecting...")

    def view(self) raises -> String:
        if self.state == State.START:
            return BORDER.render(String("Press Enter to continue\nor\nQ to quit.\n", self.session_view()))
        elif self.state == State.MENU:
            var cursor_a: String = "> " if self.index == 0 else "  "
            var cursor_b: String = "> " if self.index == 1 else "  "
            var lhs = LEFT.render("Options:" + "\n" + cursor_a + "1. Option A\n" + cursor_b + "2. Option B\n")
            var rhs = RIGHT.render(String("Last Key: ", self.last_key, "\n", self.session_view()))
            return BORDER.render(mog.join_horizontal(Position.CENTER, lhs, rhs))
        elif self.state == State.END:
            var option = "Option A" if self.index == 0 else "Option B"
            return BORDER.render("You selected", OPTION.render(option), "\nPress Q to quit.")

        return "Somehow reached an invalid state, please exit the program."
