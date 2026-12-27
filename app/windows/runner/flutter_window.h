#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "win32_window.h"

// Hosts the Flutter view, either as the normal window or as a small hog that
// floats above everything else.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

  // Shows the floating hog first instead of the normal window.
  void StartFloating() { start_floating_ = true; }

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // Closing the normal window turns it into the floating one.
  void Float();
  // Turns the floating window back into the normal one.
  void Open();
  // Closes hog completely.
  void Quit();
  // Lets the user move the floating window with the mouse.
  void StartDrag();
  // Moves the floating window a little. Called many times a second.
  void Drift();

  bool start_floating_ = false;
  bool floating_ = false;
  bool quitting_ = false;
  bool dragging_ = false;
  bool roaming_ = true;
  double x_ = 0, y_ = 0;    // where the floating window is
  double dx_ = 0, dy_ = 0;  // how far it moves each time
  int steps_left_ = 0;      // until it picks a new direction
  WINDOWPLACEMENT normal_placement_ = {sizeof(WINDOWPLACEMENT)};
  LONG_PTR normal_style_ = 0;
  LONG_PTR normal_ex_style_ = 0;

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
};

// Sent to a running hog to bring its normal window back.
UINT OpenMessage();

#endif  // RUNNER_FLUTTER_WINDOW_H_
