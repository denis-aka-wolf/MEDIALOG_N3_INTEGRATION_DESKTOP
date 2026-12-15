#ifndef MEDIALOG_NATIVE_MTLS_PLUGIN_PUBLIC_H_
#define MEDIALOG_NATIVE_MTLS_PLUGIN_PUBLIC_H_

#include <flutter/plugin.h>
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>

#include <memory>

#ifdef FLUTTER_PLUGIN_IMPL
#define MEDIALOG_NATIVE_MTLS_PLUGIN_EXPORT __declspec(dllexport)
#else
#define MEDIALOG_NATIVE_MTLS_PLUGIN_EXPORT __declspec(dllimport)
#endif

class NativeMtlsPlugin : public flutter::Plugin {
 public:
  explicit NativeMtlsPlugin(flutter::PluginRegistrarWindows* registrar);
  ~NativeMtlsPlugin() override;

  static void RegisterWithRegistrar(flutter::PluginRegistrarWindows* registrar);

 private:
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

MEDIALOG_NATIVE_MTLS_PLUGIN_EXPORT void NativeMtlsPluginRegisterWithRegistrar(
    flutter::PluginRegistrarWindows* registrar);

#endif  // MEDIALOG_NATIVE_MTLS_PLUGIN_PUBLIC_H_
