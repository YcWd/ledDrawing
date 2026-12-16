import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

typedef _ObjcGetClassNative = Pointer<Void> Function(Pointer<Uint8>);
typedef _SelRegisterNameNative = Pointer<Void> Function(Pointer<Uint8>);
typedef _Msg0Native = Pointer<Void> Function(Pointer<Void>, Pointer<Void>);
typedef _Msg1Native = Pointer<Void> Function(
  Pointer<Void>,
  Pointer<Void>,
  Pointer<Void>,
);
typedef _MsgIntNative = Pointer<Void> Function(
  Pointer<Void>,
  Pointer<Void>,
  IntPtr,
);
typedef _MsgIntRetNative = IntPtr Function(Pointer<Void>, Pointer<Void>);
typedef _MallocNative = Pointer<Void> Function(IntPtr);
typedef _MallocDart = Pointer<Void> Function(int);

typedef _GetForegroundWindowNative = IntPtr Function();
typedef _GetAncestorNative = IntPtr Function(IntPtr, Uint32);
typedef _ShowWindowNative = Int32 Function(IntPtr, Int32);
typedef _IsZoomedNative = Int32 Function(IntPtr);
typedef _PostMessageNative = Int32 Function(IntPtr, Uint32, IntPtr, IntPtr);
typedef _ReleaseCaptureNative = Int32 Function();
typedef _SendMessageNative = IntPtr Function(IntPtr, Uint32, IntPtr, IntPtr);
typedef _FindWindowNative = IntPtr Function(Pointer<Uint16>, Pointer<Uint16>);
typedef _SetForegroundWindowNative = Int32 Function(IntPtr);
typedef _IsIconicNative = Int32 Function(IntPtr);
typedef _KeyboardEventNative = Void Function(
  Uint8,
  Uint8,
  Uint32,
  Pointer<Uint8>,
);

/// 桌面窗口控制：配置标题栏、拖动、最小化 / 最大化 / 关闭。
///
/// macOS 通过 Objective-C runtime 调用 AppKit，Windows 通过 user32.dll，
/// 因此不需要引入窗口插件，也不需要重新编译原生 Runner。
/// 在测试环境（没有 AppKit / user32）里所有调用都会安全降级为 no-op。
class WindowControls {
  WindowControls._();

  static final WindowControls instance = WindowControls._();

  bool _bound = false;
  bool _failed = false;
  bool _configured = false;
  int _retries = 0;

  late final DynamicLibrary _lib;
  late final Pointer<Void> Function(Pointer<Uint8>) _objcGetClass;
  late final Pointer<Void> Function(Pointer<Uint8>) _selRegisterName;
  late final Pointer<Void> Function(Pointer<Void>, Pointer<Void>) _msg0;
  late final Pointer<Void> Function(Pointer<Void>, Pointer<Void>, Pointer<Void>)
  _msg1;
  late final Pointer<Void> Function(Pointer<Void>, Pointer<Void>, int) _msgInt;
  late final int Function(Pointer<Void>, Pointer<Void>) _msgIntRet;
  late final Pointer<Void> Function(int) _malloc;

  late final int Function() _getForegroundWindow;
  late final int Function(int, int) _getAncestor;
  late final int Function(int, int) _showWindow;
  late final int Function(int) _isZoomed;
  late final int Function(int, int, int, int) _postMessage;
  late final int Function() _releaseCapture;
  late final int Function(int, int, int, int) _sendMessage;
  late final int Function(Pointer<Uint16>, Pointer<Uint16>) _findWindow;
  late final int Function(int) _setForegroundWindow;
  late final int Function(int) _isIconic;
  late final void Function(int, int, int, Pointer<Uint8>) _keyboardEvent;

  final Map<String, Pointer<Void>> _selectors = {};
  final Map<String, Pointer<Uint8>> _cStrings = {};
  final Map<String, Pointer<Uint16>> _wideStrings = {};

  bool get isDesktop => Platform.isMacOS || Platform.isWindows;

  bool get isMac => Platform.isMacOS;

  /// 绑定动态库符号。由 main() 在首帧后调用一次。
  void initialize() {
    if (_bound || _failed) return;
    // flutter_tester 进程里没有可用的桌面窗口主机。
    if (Platform.environment['FLUTTER_TEST'] == 'true') {
      _failed = true;
      return;
    }
    try {
      if (Platform.isMacOS) {
        _bindMac();
      } else if (Platform.isWindows) {
        _bindWindows();
      } else {
        return;
      }
      _bound = true;
      stderr.writeln('[titlebar] window controls bound');
      // 首帧 build 早于绑定完成，这里主动补一次；窗口尚未就绪时由
      // configureTitleBar 内部的定时重试接管。
      configureTitleBar();
    } catch (error) {
      _failed = true;
      stderr.writeln('[titlebar] binding failed: $error');
    }
  }

  /// 配置窗口外观。窗口可能要等首帧之后才可用，所以允许重复调用。
  void configureTitleBar() {
    if (!_bound || !Platform.isMacOS || _configured) return;
    try {
      final window = _macWindow;
      if (window == null) {
        // 通过命令行启动时进程可能还没成为 active app，窗口稍后才可用。
        if (_retries++ < 20) {
          Timer(const Duration(milliseconds: 250), configureTitleBar);
        }
        return;
      }
      const int fullSizeContentView = 1 << 15;
      final style = _msgIntRet(window, _sel('styleMask'));
      _msgInt(window, _sel('setStyleMask:'), style | fullSizeContentView);
      _msgInt(window, _sel('setTitlebarAppearsTransparent:'), 1);
      _msgInt(window, _sel('setTitleVisibility:'), 1); // NSWindowTitleHidden
      _msgInt(window, _sel('setMovableByWindowBackground:'), 1);
      _configured = true;
    } catch (error) {
      // 窗口样式设置失败时保留系统标题栏，不影响功能。
      stderr.writeln('[titlebar] configuration failed: $error');
    }
  }

  /// 拖动窗口。macOS 走 AppKit 的事件拖动；Windows 发 SC_MOVE|HTCAPTION
  /// 让系统进入原生移动循环（原生标题栏命中失效时的兜底路径）。
  void startDrag() {
    if (!_bound) return;
    if (Platform.isWindows) {
      try {
        final window = _winWindow;
        if (window == 0) return;
        _releaseCapture();
        // WM_SYSCOMMAND / SC_MOVE | HTCAPTION
        _sendMessage(window, 0x0112, 0xF012, 0);
      } catch (_) {}
      return;
    }
    if (!Platform.isMacOS) return;
    try {
      final window = _macWindow;
      final app = _macApp;
      if (window == null || app == nullptr) return;
      final event = _msg0(app, _sel('currentEvent'));
      if (event == nullptr) return;
      _msg0(event, _sel('retain'));
      // performWindowDragWithEvent: 会进入嵌套事件循环，必须放到下一个
      // run loop，否则会阻塞当前 Dart 调用栈。
      Timer.run(() {
        _msg1(window, _sel('performWindowDragWithEvent:'), event);
        _msg0(event, _sel('release'));
      });
    } catch (_) {}
  }

  void minimize() {
    if (!_bound) return;
    try {
      if (Platform.isMacOS) {
        final window = _macWindow;
        if (window != null) _msg1(window, _sel('miniaturize:'), nullptr);
      } else if (Platform.isWindows) {
        _showWindow(_winWindow, 6); // SW_MINIMIZE
      }
    } catch (_) {}
  }

  void toggleMaximize() {
    if (!_bound) return;
    try {
      if (Platform.isMacOS) {
        final window = _macWindow;
        if (window != null) _msg1(window, _sel('zoom:'), nullptr);
      } else if (Platform.isWindows) {
        _showWindow(
          _winWindow,
          isMaximized ? 9 : 3,
        ); // SW_RESTORE / SW_MAXIMIZE
      }
    } catch (_) {}
  }

  void close() {
    if (!_bound) return;
    try {
      if (Platform.isMacOS) {
        final window = _macWindow;
        if (window != null) _msg0(window, _sel('close'));
      } else if (Platform.isWindows) {
        _postMessage(_winWindow, 0x0010, 0, 0); // WM_CLOSE
      }
    } catch (_) {}
  }

  /// 把应用窗口拉回前台（浏览器登录回传后调用）。
  ///
  /// Windows 上后台进程直接 SetForegroundWindow 会被系统拒绝，先模拟一次
  /// ALT 按键放开系统的前台锁，再定位本应用窗口置前；macOS 通过 AppKit 激活。
  void bringToFront() {
    if (!_bound) return;
    try {
      if (Platform.isMacOS) {
        final app = _macApp;
        if (app == nullptr) return;
        _msgInt(app, _sel('activateIgnoringOtherApps:'), 1);
        final window = _macWindow;
        if (window != null) _msg1(window, _sel('makeKeyAndOrderFront:'), nullptr);
        return;
      }
      if (!Platform.isWindows) return;
      final window = _findWindow(_wideString('FLUTTER_RUNNER_WIN32_WINDOW'), nullptr);
      if (window == 0) return;
      _showWindow(window, _isIconic(window) != 0 ? 9 : 5); // SW_RESTORE / SW_SHOW
      _keyboardEvent(0x12, 0, 0, nullptr); // VK_MENU down
      _keyboardEvent(0x12, 0, 2, nullptr); // VK_MENU up (KEYEVENTF_KEYUP)
      _setForegroundWindow(window);
    } catch (_) {}
  }

  bool get isMaximized {
    if (!_bound) return false;
    try {
      if (Platform.isMacOS) {
        final window = _macWindow;
        return window != null && _msgIntRet(window, _sel('isZoomed')) != 0;
      }
      if (Platform.isWindows) {
        return _isZoomed(_winWindow) != 0;
      }
    } catch (_) {}
    return false;
  }

  void _bindMac() {
    _lib = DynamicLibrary.process();
    _objcGetClass = _lib
        .lookupFunction<
          _ObjcGetClassNative,
          Pointer<Void> Function(Pointer<Uint8>)
        >('objc_getClass');
    _selRegisterName = _lib
        .lookupFunction<
          _SelRegisterNameNative,
          Pointer<Void> Function(Pointer<Uint8>)
        >('sel_registerName');
    _msg0 = _lib
        .lookupFunction<
          _Msg0Native,
          Pointer<Void> Function(Pointer<Void>, Pointer<Void>)
        >('objc_msgSend');
    _msg1 = _lib
        .lookupFunction<
          _Msg1Native,
          Pointer<Void> Function(Pointer<Void>, Pointer<Void>, Pointer<Void>)
        >('objc_msgSend');
    _msgInt = _lib
        .lookupFunction<
          _MsgIntNative,
          Pointer<Void> Function(Pointer<Void>, Pointer<Void>, int)
        >('objc_msgSend');
    _msgIntRet = _lib
        .lookupFunction<
          _MsgIntRetNative,
          int Function(Pointer<Void>, Pointer<Void>)
        >('objc_msgSend');
    try {
      _malloc = _lib.lookupFunction<_MallocNative, _MallocDart>('malloc');
    } catch (_) {
      _malloc = DynamicLibrary.open('/usr/lib/libSystem.B.dylib')
          .lookupFunction<_MallocNative, _MallocDart>('malloc');
    }
    if (_objcGetClass(_cString('NSApplication')) == nullptr) {
      throw StateError('AppKit is not available');
    }
  }

  void _bindWindows() {
    final user32 = DynamicLibrary.open('user32.dll');
    _getForegroundWindow = user32
        .lookupFunction<_GetForegroundWindowNative, int Function()>(
          'GetForegroundWindow',
        );
    _getAncestor = user32
        .lookupFunction<_GetAncestorNative, int Function(int, int)>(
          'GetAncestor',
        );
    _showWindow = user32
        .lookupFunction<_ShowWindowNative, int Function(int, int)>(
          'ShowWindow',
        );
    _isZoomed = user32.lookupFunction<_IsZoomedNative, int Function(int)>(
      'IsZoomed',
    );
    _postMessage = user32
        .lookupFunction<_PostMessageNative, int Function(int, int, int, int)>(
          'PostMessageW',
        );
    _releaseCapture = user32
        .lookupFunction<_ReleaseCaptureNative, int Function()>(
          'ReleaseCapture',
        );
    _sendMessage = user32
        .lookupFunction<_SendMessageNative, int Function(int, int, int, int)>(
          'SendMessageW',
        );
    _findWindow = user32
        .lookupFunction<
          _FindWindowNative,
          int Function(Pointer<Uint16>, Pointer<Uint16>)
        >('FindWindowW');
    _setForegroundWindow = user32
        .lookupFunction<_SetForegroundWindowNative, int Function(int)>(
          'SetForegroundWindow',
        );
    _isIconic = user32.lookupFunction<_IsIconicNative, int Function(int)>(
      'IsIconic',
    );
    _keyboardEvent = user32
        .lookupFunction<_KeyboardEventNative,
            void Function(int, int, int, Pointer<Uint8>)>('keybd_event');
  }

  Pointer<Void> get _macApp {
    final appClass = _objcGetClass(_cString('NSApplication'));
    return _msg0(appClass, _sel('sharedApplication'));
  }

  Pointer<Void>? get _macWindow {
    final app = _macApp;
    if (app == nullptr) return null;
    final key = _msg0(app, _sel('keyWindow'));
    if (key != nullptr) return key;
    final main = _msg0(app, _sel('mainWindow'));
    if (main != nullptr) return main;
    // keyWindow / mainWindow 在应用未激活时可能都是 nil，直接取窗口列表。
    final windows = _msg0(app, _sel('windows'));
    if (windows == nullptr || _msgIntRet(windows, _sel('count')) == 0) {
      return null;
    }
    final first = _msgInt(windows, _sel('objectAtIndex:'), 0);
    return first == nullptr ? null : first;
  }

  int get _winWindow {
    final foreground = _getForegroundWindow();
    if (foreground == 0) return 0;
    return _getAncestor(foreground, 2); // GA_ROOT
  }

  Pointer<Void> _sel(String name) =>
      _selectors.putIfAbsent(name, () => _selRegisterName(_cString(name)));

  Pointer<Uint8> _cString(String value) => _cStrings.putIfAbsent(value, () {
    final bytes = utf8.encode(value);
    final pointer = _malloc(bytes.length + 1).cast<Uint8>();
    for (var i = 0; i < bytes.length; i++) {
      pointer[i] = bytes[i];
    }
    pointer[bytes.length] = 0;
    return pointer;
  });

  Pointer<Uint16> _wideString(String value) =>
      _wideStrings.putIfAbsent(value, () {
        final units = value.codeUnits;
        final pointer = _malloc((units.length + 1) * 2).cast<Uint16>();
        for (var i = 0; i < units.length; i++) {
          pointer[i] = units[i];
        }
        pointer[units.length] = 0;
        return pointer;
      });
}
