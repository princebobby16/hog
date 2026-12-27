#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <string>

#include "flutter_window.h"
#include "utils.h"

namespace {

std::wstring ProgramPath(DWORD process_id) {
  std::wstring path;
  HANDLE process =
      ::OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, process_id);
  if (process) {
    wchar_t buffer[32768];
    DWORD length = ARRAYSIZE(buffer);
    if (::QueryFullProcessImageName(process, 0, buffer, &length)) {
      path.assign(buffer, length);
    }
    ::CloseHandle(process);
  }
  return path;
}

// Brings back a hog that is already running from the same folder. It may be
// floating, and starting a second one would be confusing.
bool OpenRunningHog(bool floating) {
  const std::wstring own_path = ProgramPath(::GetCurrentProcessId());
  HWND window = nullptr;
  while ((window = ::FindWindowEx(nullptr, window,
                                  L"FLUTTER_RUNNER_WIN32_WINDOW", nullptr))) {
    DWORD process_id = 0;
    ::GetWindowThreadProcessId(window, &process_id);
    if (!own_path.empty() && ProgramPath(process_id) == own_path) {
      if (floating) {
        return true;  // started by Windows, so leave it as it is
      }
      ::AllowSetForegroundWindow(process_id);
      return ::PostMessage(window, OpenMessage(), 0, 0);
    }
  }
  return false;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  const bool floating = ::wcsstr(::GetCommandLine(), L" --floating") != nullptr;
  if (OpenRunningHog(floating)) {
    return EXIT_SUCCESS;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  // Flutter doesn't pass on "Animation effects" being off in Windows settings.
  BOOL animations = TRUE;
  ::SystemParametersInfo(SPI_GETCLIENTAREAANIMATION, 0, &animations, 0);
  if (!animations) {
    command_line_arguments.push_back("--no-animations");
  }

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  if (floating) {
    window.StartFloating();
  }
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(960, 760);
  if (!window.Create(L"hog", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
