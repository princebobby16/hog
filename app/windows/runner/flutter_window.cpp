#include "flutter_window.h"

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>
#include <windowsx.h>

#include <algorithm>
#include <cmath>
#include <optional>
#include <random>
#include <string>
#include <variant>

#include "flutter/generated_plugin_registrant.h"

#ifndef DWMWA_WINDOW_CORNER_PREFERENCE
#define DWMWA_WINDOW_CORNER_PREFERENCE 33
#endif

namespace {

constexpr UINT_PTR kDriftTimer = 1;
constexpr UINT kDriftEveryMs = 33;
constexpr double kDriftSpeed = 28;  // logical pixels a second
constexpr int kFloatWidth = 280;    // matches MiniHog in lib/mini_hog.dart
constexpr int kFloatHeight = 88;
constexpr int kFloatMargin = 24;

RECT WorkArea(HWND window) {
  MONITORINFO info = {sizeof(MONITORINFO)};
  GetMonitorInfo(MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST), &info);
  return info.rcWork;
}

void SetRoundCorners(HWND window, bool round) {
  const int preference = round ? 2 : 0;  // DWMWCP_ROUND or DWMWCP_DEFAULT
  DwmSetWindowAttribute(window, DWMWA_WINDOW_CORNER_PREFERENCE, &preference,
                        sizeof(preference));
}

constexpr wchar_t kRunKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
// Where Task Manager and Settings remember that the user turned an entry off.
constexpr wchar_t kApprovedKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\"
    L"StartupApproved\\Run";
constexpr wchar_t kRunName[] = L"hog";

std::wstring StartupCommand() {
  std::wstring path(32768, L'\0');
  path.resize(GetModuleFileName(nullptr, path.data(),
                                static_cast<DWORD>(path.size())));
  return L"\"" + path + L"\" --floating";
}

bool StartsWithWindows() {
  wchar_t value[33000];
  DWORD size = sizeof(value);
  if (RegGetValue(HKEY_CURRENT_USER, kRunKey, kRunName, RRF_RT_REG_SZ, nullptr,
                  value, &size) != ERROR_SUCCESS ||
      StartupCommand() != value) {
    return false;
  }
  BYTE approved[64];
  size = sizeof(approved);
  const bool turned_off =
      RegGetValue(HKEY_CURRENT_USER, kApprovedKey, kRunName, RRF_RT_REG_BINARY,
                  nullptr, approved, &size) == ERROR_SUCCESS &&
      size > 0 && (approved[0] & 1);
  return !turned_off;
}

void SetStartsWithWindows(bool on) {
  RegDeleteKeyValue(HKEY_CURRENT_USER, kApprovedKey, kRunName);
  if (on) {
    const std::wstring command = StartupCommand();
    RegSetKeyValue(HKEY_CURRENT_USER, kRunKey, kRunName, REG_SZ,
                   command.c_str(),
                   static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t)));
  } else {
    RegDeleteKeyValue(HKEY_CURRENT_USER, kRunKey, kRunName);
  }
}

}  // namespace

UINT OpenMessage() {
  static const UINT message = RegisterWindowMessage(L"hog.open");
  return message;
}

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  BOOL animations = TRUE;
  ::SystemParametersInfo(SPI_GETCLIENTAREAANIMATION, 0, &animations, 0);
  roaming_ = animations;

  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "hog/window",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    const std::string& method = call.method_name();
    const bool* value =
        call.arguments() ? std::get_if<bool>(call.arguments()) : nullptr;
    if (method == "startup") {  // with a value it changes it, then answers
      if (value) {
        SetStartsWithWindows(*value);
      }
      result->Success(flutter::EncodableValue(StartsWithWindows()));
      return;
    }
    if (method == "float") {
      Float();
    } else if (method == "open") {
      Open();
    } else if (method == "quit") {
      Quit();
    } else if (method == "drag") {
      StartDrag();
    } else if (method == "roam") {
      roaming_ = value && *value;
    } else {
      result->NotImplemented();
      return;
    }
    result->Success();
  });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (start_floating_) {
      Float();
    } else {
      Show();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::Float() {
  HWND window = GetHandle();
  if (floating_ || !window) {
    return;
  }
  GetWindowPlacement(window, &normal_placement_);
  normal_style_ = GetWindowLongPtr(window, GWL_STYLE);
  normal_ex_style_ = GetWindowLongPtr(window, GWL_EXSTYLE);
  floating_ = true;

  const RECT area = WorkArea(window);
  const double scale = GetDpiForWindow(window) / 96.0;
  const int width = static_cast<int>(kFloatWidth * scale);
  const int height = static_cast<int>(kFloatHeight * scale);
  const int margin = static_cast<int>(kFloatMargin * scale);
  x_ = area.right - width - margin;
  y_ = area.bottom - height - margin;
  steps_left_ = 0;

  // The taskbar button only goes away if the style changes while hidden.
  ShowWindow(window, SW_HIDE);
  SetWindowLongPtr(window, GWL_STYLE, WS_POPUP | WS_CLIPCHILDREN);
  SetWindowLongPtr(window, GWL_EXSTYLE, WS_EX_TOOLWINDOW | WS_EX_TOPMOST);
  SetRoundCorners(window, true);
  SetWindowPos(window, HWND_TOPMOST, static_cast<int>(x_),
               static_cast<int>(y_), width, height,
               SWP_FRAMECHANGED | SWP_NOACTIVATE);
  ShowWindow(window, SW_SHOWNOACTIVATE);
  SetTimer(window, kDriftTimer, kDriftEveryMs, nullptr);
}

void FlutterWindow::Open() {
  HWND window = GetHandle();
  if (!window) {
    return;
  }
  if (floating_) {
    KillTimer(window, kDriftTimer);
    floating_ = false;
    dragging_ = false;
    ShowWindow(window, SW_HIDE);
    SetWindowLongPtr(window, GWL_STYLE, normal_style_ & ~WS_VISIBLE);
    SetWindowLongPtr(window, GWL_EXSTYLE, normal_ex_style_);
    SetRoundCorners(window, false);
    SetWindowPos(window, HWND_NOTOPMOST, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_FRAMECHANGED | SWP_NOACTIVATE);
    if (normal_placement_.showCmd == SW_SHOWMINIMIZED) {
      normal_placement_.showCmd = SW_SHOWNORMAL;
    }
    SetWindowPlacement(window, &normal_placement_);
  } else if (IsIconic(window)) {
    ShowWindow(window, SW_RESTORE);
  }
  SetForegroundWindow(window);
}

void FlutterWindow::Quit() {
  quitting_ = true;
  PostMessage(GetHandle(), WM_CLOSE, 0, 0);
}

void FlutterWindow::StartDrag() {
  if (!floating_) {
    return;
  }
  POINT cursor;
  GetCursorPos(&cursor);
  ReleaseCapture();
  // Windows moves the window from here, as if it had a title bar.
  PostMessage(GetHandle(), WM_NCLBUTTONDOWN, HTCAPTION,
              MAKELPARAM(cursor.x, cursor.y));
}

void FlutterWindow::Drift() {
  HWND window = GetHandle();
  RECT rect;
  POINT cursor;
  if (!floating_ || dragging_ || !roaming_ || !GetWindowRect(window, &rect) ||
      (GetCursorPos(&cursor) && PtInRect(&rect, cursor))) {
    return;
  }

  if (steps_left_-- <= 0) {
    static std::mt19937 random{std::random_device{}()};
    const double angle =
        std::uniform_real_distribution<double>(0, 6.2832)(random);
    const double step = kDriftSpeed * GetDpiForWindow(window) / 96.0 *
                        kDriftEveryMs / 1000.0;
    dx_ = std::cos(angle) * step;
    dy_ = std::sin(angle) * step;
    steps_left_ = std::uniform_int_distribution<int>(200, 500)(random);
  }

  // Turn around at the edges of the screen, without covering the taskbar.
  const RECT area = WorkArea(window);
  const double right = area.right - (rect.right - rect.left);
  const double bottom = area.bottom - (rect.bottom - rect.top);
  x_ += dx_;
  y_ += dy_;
  if (x_ < area.left || x_ > right) {
    dx_ = -dx_;
    x_ = std::max<double>(area.left, std::min<double>(x_, right));
  }
  if (y_ < area.top || y_ > bottom) {
    dy_ = -dy_;
    y_ = std::max<double>(area.top, std::min<double>(y_, bottom));
  }
  SetWindowPos(window, HWND_TOPMOST, static_cast<int>(std::lround(x_)),
               static_cast<int>(std::lround(y_)), 0, 0,
               SWP_NOSIZE | SWP_NOACTIVATE);
}

void FlutterWindow::OnDestroy() {
  channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // These come first, because Flutter would treat WM_CLOSE as quitting.
  if (message == WM_CLOSE && !floating_ && !quitting_) {
    Float();
    return 0;
  }
  if (message == OpenMessage()) {
    Open();
    return 0;
  }
  if (floating_) {
    switch (message) {
      case WM_TIMER:
        if (wparam == kDriftTimer) {
          Drift();
          return 0;
        }
        break;
      case WM_GETMINMAXINFO:  // the normal window's minimum doesn't apply
        return DefWindowProc(hwnd, message, wparam, lparam);
      case WM_ENTERSIZEMOVE:
        dragging_ = true;
        break;
      case WM_EXITSIZEMOVE: {
        dragging_ = false;
        RECT rect;
        GetWindowRect(hwnd, &rect);
        x_ = rect.left;
        y_ = rect.top;
        // Windows kept the button's release for itself, so pass it on.
        if (flutter_controller_) {
          PostMessage(flutter_controller_->view()->GetNativeWindow(),
                      WM_LBUTTONUP, 0, 0);
        }
        break;
      }
    }
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
