#ifndef NATIVE_MTLS_PLUGIN_H_
#define NATIVE_MTLS_PLUGIN_H_

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>
#include <flutter_plugin_registrar.h>

#include <memory>

#ifdef FLUTTER_PLUGIN_IMPL
#define NATIVE_MTLS_PLUGIN_EXPORT __declspec(dllexport)
#else
#define NATIVE_MTLS_PLUGIN_EXPORT __declspec(dllimport)
#endif

class NativeMtlsPlugin : public flutter::Plugin {
 public:
  explicit NativeMtlsPlugin(flutter::PluginRegistrarWindows* registrar);
  ~NativeMtlsPlugin() override;

  static void RegisterWithRegistrar(flutter::PluginRegistrarWindows* registrar);

 private:
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

NATIVE_MTLS_PLUGIN_EXPORT void NativeMtlsPluginRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar);

#endif  // NATIVE_MTLS_PLUGIN_H_
