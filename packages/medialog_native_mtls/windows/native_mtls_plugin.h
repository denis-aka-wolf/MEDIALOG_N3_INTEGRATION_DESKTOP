#ifndef MEDIALOG_NATIVE_MTLS_PLUGIN_H_
#define MEDIALOG_NATIVE_MTLS_PLUGIN_H_

#include <flutter/plugin.h>
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>

#include <memory>

class NativeMtlsPlugin : public flutter::Plugin {
 public:
  explicit NativeMtlsPlugin(flutter::PluginRegistrarWindows* registrar);
  ~NativeMtlsPlugin() override;

  static void RegisterWithRegistrar(flutter::PluginRegistrarWindows* registrar);

 private:
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // MEDIALOG_NATIVE_MTLS_PLUGIN_H_
