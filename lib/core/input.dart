import 'gamepad.dart';
import 'mouse_lock.dart';
import 'player_input.dart';
import 'package:flutter/services.dart';
import 'package:vector_math/vector_math_64.dart' as vm;

/// High-level action enumeration for Engine actions.
enum EngineAction {
  moveForward,
  moveBackward,
  moveLeft,
  moveRight,
  jump,
  fire,
  sprint,
  crouch,
  interact,
}

/// High-level action-based Input Abstraction for Ember Engine.
class Input {
  Input._();
  static final InputManager instance = InputManager._singleton;

  static void onKeyDown(LogicalKeyboardKey key) => InputManager._singleton.onKeyDown(key);
  static void onKeyUp(LogicalKeyboardKey key) => InputManager._singleton.onKeyUp(key);
  static void onMouseMove(vm.Vector2 pos, vm.Vector2 delta) => InputManager._singleton.onMouseMove(pos, delta);
  static void onMouseDown(int button, {bool again = false}) => InputManager._singleton.onMouseDown(button, again: again);
  static void onMouseUp(int button) => InputManager._singleton.onMouseUp(button);

  static void bindHardwareKeyboard() => InputManager._singleton.bindHardwareKeyboard();

  /// True while the mouse is captured for mouse-look (see [MouseLock]).
  static bool get isPointerLocked => MouseLock.locked;

  static void setVirtualJoystick(vm.Vector2 axis) => InputManager._singleton.setVirtualJoystick(axis);

  /// The on-screen joystick (x right, y down; zero when untouched).
  static vm.Vector2 get virtualJoystick => InputManager._singleton.virtualJoystick;

  static final Map<String, LogicalKeyboardKey> _keyCache = {};
  static const _keyAliases = {
    'space': LogicalKeyboardKey.space, 'left': LogicalKeyboardKey.arrowLeft, 'right': LogicalKeyboardKey.arrowRight,
    'up': LogicalKeyboardKey.arrowUp, 'down': LogicalKeyboardKey.arrowDown, 'enter': LogicalKeyboardKey.enter,
    'return': LogicalKeyboardKey.enter, 'esc': LogicalKeyboardKey.escape, 'escape': LogicalKeyboardKey.escape,
    'shift': LogicalKeyboardKey.shiftLeft, 'ctrl': LogicalKeyboardKey.controlLeft, 'control': LogicalKeyboardKey.controlLeft,
    'alt': LogicalKeyboardKey.altLeft, 'tab': LogicalKeyboardKey.tab, 'backspace': LogicalKeyboardKey.backspace,
  };

  /// The key a name stands for, as scripts write it ("A", "Space", "Left",
  /// "Enter", "Shift", ","), or null if there is no such key.
  static LogicalKeyboardKey? keyNamed(String name) {
    final k = name.trim().toLowerCase();
    if (k.isEmpty) return null;
    final cached = _keyCache[k];
    if (cached != null) return cached;
    var key = _keyAliases[k];
    if (key == null) {
      for (final candidate in LogicalKeyboardKey.knownLogicalKeys) {
        if (candidate.keyLabel.toLowerCase() == k || (candidate.debugName?.toLowerCase() ?? '') == k) {
          key = candidate;
          break;
        }
      }
    }
    if (key != null) _keyCache[k] = key;
    return key;
  }
  static void setVirtualAction(dynamic action, bool pressed) => InputManager._singleton.setVirtualAction(action, pressed);

  static bool isKeyPressed(LogicalKeyboardKey key) => InputManager._singleton.isKeyPressed(key);
  static bool isKeyJustPressed(LogicalKeyboardKey key) => InputManager._singleton.isKeyJustPressed(key);
  static bool isKeyJustReleased(LogicalKeyboardKey key) => InputManager._singleton.isKeyJustReleased(key);

  static bool isActionPressed(dynamic action) => InputManager._singleton.isActionPressed(action);
  static bool isActionJustPressed(dynamic action) => InputManager._singleton.isActionJustPressed(action);
  static bool isActionJustReleased(dynamic action) => InputManager._singleton.isActionJustReleased(action);

  static double getAxis(String axisName) => InputManager._singleton.getAxis(axisName);
  static vm.Vector2 getMovementVector() => InputManager._singleton.getMovementVector();

  static vm.Vector2 get mousePosition => InputManager._singleton.mousePosition;
  static vm.Vector2 get mouseDelta => InputManager._singleton.mouseDelta;

  static bool isMouseButtonPressed(int button) => InputManager._singleton.isMouseButtonPressed(button);
  static bool isMouseButtonJustPressed(int button) => InputManager._singleton.isMouseButtonJustPressed(button);
  static bool isMouseButtonJustReleased(int button) => InputManager._singleton.isMouseButtonJustReleased(button);

  static void endFrame() => InputManager._singleton.endFrame();
  static void reset() => InputManager._singleton.reset();
}

/// Central Input Manager Instance providing query and action mappings.
class InputManager {
  static final InputManager _singleton = InputManager._();
  static InputManager get instance => _singleton;
  InputManager._();
  factory InputManager() => _singleton;

  // Raw key states
  final Set<LogicalKeyboardKey> _pressedKeys = {};
  final Set<LogicalKeyboardKey> _justPressedKeys = {};
  final Set<LogicalKeyboardKey> _justReleasedKeys = {};

  // Mouse states
  vm.Vector2 _mousePosition = vm.Vector2.zero();
  vm.Vector2 _mouseDelta = vm.Vector2.zero();
  final Set<int> _mouseButtons = {};
  final Set<int> _justPressedMouseButtons = {};
  final Set<int> _justReleasedMouseButtons = {};

  /// Pointer position in 2D world coordinates (set by the 2D viewport while playing).
  vm.Vector2 mouseWorldPosition = vm.Vector2.zero();

  // Virtual mobile touch inputs
  vm.Vector2 _virtualJoystickAxis = vm.Vector2.zero();
  final Set<String> _virtualActions = {};
  final Set<String> _virtualJustPressedActions = {};
  final Set<String> _virtualJustReleasedActions = {};

  // Action bindings
  final Map<EngineAction, List<LogicalKeyboardKey>> _actionKeyMap = {
    EngineAction.jump: [LogicalKeyboardKey.space],
    EngineAction.fire: [LogicalKeyboardKey.keyF, LogicalKeyboardKey.enter],
    EngineAction.interact: [LogicalKeyboardKey.keyE],
    EngineAction.sprint: [LogicalKeyboardKey.shiftLeft, LogicalKeyboardKey.shiftRight],
    EngineAction.crouch: [LogicalKeyboardKey.keyC, LogicalKeyboardKey.controlLeft],
    EngineAction.moveLeft: [LogicalKeyboardKey.keyA, LogicalKeyboardKey.arrowLeft],
    EngineAction.moveRight: [LogicalKeyboardKey.keyD, LogicalKeyboardKey.arrowRight],
    EngineAction.moveForward: [LogicalKeyboardKey.keyW, LogicalKeyboardKey.arrowUp],
    EngineAction.moveBackward: [LogicalKeyboardKey.keyS, LogicalKeyboardKey.arrowDown],
  };

  static String _actionName(dynamic action) {
    if (action is EngineAction) return action.name;
    if (action is String) return action;
    return action.toString();
  }

  static EngineAction? _parseEngineAction(dynamic action) {
    if (action is EngineAction) return action;
    if (action is String) {
      for (final a in EngineAction.values) {
        if (a.name.toLowerCase() == action.toLowerCase() ||
            a.name.toLowerCase() == action.replaceAll('_', '').toLowerCase()) {
          return a;
        }
      }
    }
    return null;
  }

  /// Registered action bindings map.
  Map<EngineAction, List<LogicalKeyboardKey>> get actions => Map.unmodifiable(_actionKeyMap);

  // --- Keyboard Event Dispatchers ---

  void onKeyDown(LogicalKeyboardKey key) {
    if (!_pressedKeys.contains(key)) {
      _justPressedKeys.add(key);
    }
    _pressedKeys.add(key);
  }

  void onKeyUp(LogicalKeyboardKey key) {
    _pressedKeys.remove(key);
    _justReleasedKeys.add(key);
  }

  void handleRawKeyEvent(KeyEvent event) {
    if (event is KeyDownEvent) {
      onKeyDown(event.logicalKey);
    } else if (event is KeyUpEvent) {
      onKeyUp(event.logicalKey);
    }
  }

  bool _hardwareBound = false;

  /// Routes every physical keyboard event into this manager, regardless of
  /// which widget has focus. Events are observed, never consumed, so editor
  /// shortcuts and text fields keep working. Safe to call more than once.
  void bindHardwareKeyboard() {
    if (_hardwareBound) return;
    _hardwareBound = true;
    HardwareKeyboard.instance.addHandler((event) {
      handleRawKeyEvent(event);
      return false;
    });
  }

  // --- Mouse Event Dispatchers ---

  void onMouseMove(vm.Vector2 pos, vm.Vector2 delta) {
    _mousePosition = pos;
    _mouseDelta += delta;
  }

  void injectMouseDelta(vm.Vector2 delta) {
    onMouseMove(_mousePosition, delta);
  }

  /// World position where the left button last went down (start of a drag).
  vm.Vector2 dragStart = vm.Vector2.zero();

  /// [again]: a new press even though the button is already held (another
  /// finger on the screen), so it counts as a click this frame.
  void onMouseDown(int button, {bool again = false}) {
    if (button == 0 && (again || !_mouseButtons.contains(0))) dragStart = mouseWorldPosition.clone();
    if (again || !_mouseButtons.contains(button)) {
      _justPressedMouseButtons.add(button);
    }
    _mouseButtons.add(button);
  }

  void onMouseUp(int button) {
    if (_mouseButtons.remove(button)) _justReleasedMouseButtons.add(button);
  }

  // --- Virtual Mobile Touch Dispatchers ---

  void setVirtualJoystick(vm.Vector2 axis) {
    _virtualJoystickAxis = axis;
  }

  vm.Vector2 get virtualJoystick => _virtualJoystickAxis;

  void setVirtualAxis(vm.Vector2 axis) => setVirtualJoystick(axis);

  void setVirtualAction(dynamic action, bool pressed) {
    final actName = _actionName(action);
    if (pressed) {
      if (!_virtualActions.contains(actName)) {
        _virtualJustPressedActions.add(actName);
      }
      _virtualActions.add(actName);
    } else {
      if (_virtualActions.contains(actName)) {
        _virtualJustReleasedActions.add(actName);
      }
      _virtualActions.remove(actName);
    }
  }

  void setVirtualButton(dynamic action, bool pressed) => setVirtualAction(action, pressed);

  // --- Query API ---

  /// Checks if a key is currently held down.
  bool isKeyPressed(LogicalKeyboardKey key) => _pressedKeys.contains(key);

  /// Checks if a key was pressed in this exact frame.
  bool isKeyJustPressed(LogicalKeyboardKey key) => _justPressedKeys.contains(key);

  /// Checks if a key was released in this exact frame.
  bool isKeyJustReleased(LogicalKeyboardKey key) => _justReleasedKeys.contains(key);

  /// Gamepad 1 buttons for each action (the stick also moves).
  static const Map<EngineAction, List<GamepadButton>> _padActions = {
    EngineAction.jump: [GamepadButton.a],
    EngineAction.fire: [GamepadButton.x, GamepadButton.rightBumper, GamepadButton.rightTrigger],
    EngineAction.interact: [GamepadButton.y],
    EngineAction.sprint: [GamepadButton.b, GamepadButton.leftBumper],
    EngineAction.crouch: [GamepadButton.leftStick],
    EngineAction.moveLeft: [GamepadButton.dpadLeft],
    EngineAction.moveRight: [GamepadButton.dpadRight],
    EngineAction.moveForward: [GamepadButton.dpadUp],
    EngineAction.moveBackward: [GamepadButton.dpadDown],
  };

  bool _padAction(EngineAction a, bool Function(int, GamepadButton) test) {
    for (final b in _padActions[a] ?? const <GamepadButton>[]) {
      if (test(0, b)) return true;
    }
    return false;
  }

  /// Checks if a high-level action is held down (keyboard, gamepad 1, virtual touch).
  bool isActionPressed(dynamic action) {
    final actName = _actionName(action);
    if (_virtualActions.contains(actName)) return true;

    final engineAction = _parseEngineAction(action);
    if (engineAction != null) {
      final keys = _actionKeyMap[engineAction];
      if (keys != null) {
        for (final k in keys) {
          if (_pressedKeys.contains(k)) return true;
        }
      }
      if (_padAction(engineAction, GamepadInput.instance.isDown)) return true;
    }
    return false;
  }

  /// Checks if a high-level action was initiated this frame.
  bool isActionJustPressed(dynamic action) {
    final actName = _actionName(action);
    if (_virtualJustPressedActions.contains(actName)) return true;

    final engineAction = _parseEngineAction(action);
    if (engineAction != null) {
      final keys = _actionKeyMap[engineAction];
      if (keys != null) {
        for (final k in keys) {
          if (_justPressedKeys.contains(k)) return true;
        }
      }
      if (_padAction(engineAction, GamepadInput.instance.justPressed)) return true;
    }
    return false;
  }

  /// Checks if a high-level action was released this frame.
  bool isActionJustReleased(dynamic action) {
    final actName = _actionName(action);
    if (_virtualJustReleasedActions.contains(actName)) return true;

    final engineAction = _parseEngineAction(action);
    if (engineAction != null) {
      final keys = _actionKeyMap[engineAction];
      if (keys != null) {
        for (final k in keys) {
          if (_justReleasedKeys.contains(k)) return true;
        }
      }
      if (_padAction(engineAction, GamepadInput.instance.justReleased)) return true;
    }
    return false;
  }

  /// Gets 2D composite axis vector from 4 actions + virtual joystick.
  vm.Vector2 getAxis2D(dynamic rightAction, dynamic leftAction, dynamic upAction, dynamic downAction) {
    double x = 0.0;
    double y = 0.0;
    if (isActionPressed(rightAction)) x += 1.0;
    if (isActionPressed(leftAction)) x -= 1.0;
    if (isActionPressed(upAction)) y += 1.0;
    if (isActionPressed(downAction)) y -= 1.0;

    x += _virtualJoystickAxis.x;
    y += _virtualJoystickAxis.y;

    return vm.Vector2(x.clamp(-1.0, 1.0), y.clamp(-1.0, 1.0));
  }

  /// Gets normalized axis value between -1.0 and 1.0 (combines WASD/Arrows and Virtual Joystick).
  double getAxis(String axisName) {
    double val = 0.0;
    if (axisName == 'horizontal') {
      if (isActionPressed(EngineAction.moveLeft)) val -= 1.0;
      if (isActionPressed(EngineAction.moveRight)) val += 1.0;
      val += _virtualJoystickAxis.x;
      val += GamepadInput.instance.axis(0, GamepadAxis.leftStickX);
    } else if (axisName == 'vertical') {
      if (isActionPressed(EngineAction.moveBackward)) val -= 1.0;
      if (isActionPressed(EngineAction.moveForward)) val += 1.0;
      val -= _virtualJoystickAxis.y; // Standard invert
      val += GamepadInput.instance.axis(0, GamepadAxis.leftStickY);
    }
    return val.clamp(-1.0, 1.0);
  }

  /// Gets the 2D movement vector (normalized if length > 1).
  vm.Vector2 getMovementVector() {
    final x = getAxis('horizontal');
    final y = getAxis('vertical');
    final vec = vm.Vector2(x, y);
    if (vec.length2 > 1.0) {
      vec.normalize();
    }
    return vec;
  }

  /// Mouse position in screen pixels.
  vm.Vector2 get mousePosition => _mousePosition;

  /// Accumulated mouse delta since last frame tick.
  vm.Vector2 get mouseDelta => _mouseDelta;

  /// Checks if a mouse button is pressed (0: Primary/Left, 1: Middle, 2: Secondary/Right).
  bool isMouseButtonPressed(int button) => _mouseButtons.contains(button);

  /// Checks if a mouse button was just pressed this frame.
  bool isMouseButtonJustPressed(int button) => _justPressedMouseButtons.contains(button);

  /// Checks if a mouse button (or touch) was released this frame.
  bool isMouseButtonJustReleased(int button) => _justReleasedMouseButtons.contains(button);

  /// Flushes frame-specific triggers at end of tick.
  void endFrame() {
    PlayerControls.recordAll();
    GamepadInput.instance.endFrame();
    _justPressedKeys.clear();
    _justReleasedKeys.clear();
    _justPressedMouseButtons.clear();
    _justReleasedMouseButtons.clear();
    _virtualJustPressedActions.clear();
    _virtualJustReleasedActions.clear();
    _mouseDelta = vm.Vector2.zero();
  }

  /// Clears all input states (used on scene transition or unfocus).
  void reset() {
    GamepadInput.instance.reset();
    PlayerControls.resetAll();
    _pressedKeys.clear();
    _justPressedKeys.clear();
    _justReleasedKeys.clear();
    _mouseButtons.clear();
    _justPressedMouseButtons.clear();
    _justReleasedMouseButtons.clear();
    _virtualActions.clear();
    _virtualJustPressedActions.clear();
    _virtualJustReleasedActions.clear();
    _virtualJoystickAxis = vm.Vector2.zero();
    _mouseDelta = vm.Vector2.zero();
  }
}
