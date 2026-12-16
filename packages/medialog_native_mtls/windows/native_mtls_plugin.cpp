#include "include/medialog_native_mtls/native_mtls_plugin.h"

#include <windows.h>
#include <winhttp.h>
#include <wincrypt.h>
#include <ncrypt.h>
#include <algorithm>
#include <cstring>
#include <cstdint>
#include <cwchar>
#include <optional>
#include <string>
#include <vector>



#pragma comment(lib, "winhttp.lib")
#pragma comment(lib, "crypt32.lib")
#pragma comment(lib, "ncrypt.lib")

namespace {
using Encodable = flutter::EncodableValue;
using Map = flutter::EncodableMap;
using List = flutter::EncodableList;

std::wstring Utf8ToWide(const std::string& value) {
  if (value.empty()) return {};
  int size = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(),
                                 static_cast<int>(value.size()), nullptr, 0);
  if (size <= 0) return {};
  std::wstring result(size, L'\0');
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(),
                      static_cast<int>(value.size()), result.data(), size);
  return result;
}
std::string WideToUtf8(const std::wstring& value) {
  if (value.empty()) return {};
  int size = WideCharToMultiByte(CP_UTF8, 0, value.data(),
                                 static_cast<int>(value.size()), nullptr, 0,
                                 nullptr, nullptr);
  if (size <= 0) return {};
  std::string result(size, '\0');
  WideCharToMultiByte(CP_UTF8, 0, value.data(),
                      static_cast<int>(value.size()), result.data(), size,
                      nullptr, nullptr);
  return result;
}
const Encodable* Get(const Map& map, const char* key) {
  auto it = map.find(Encodable(key));
  return it == map.end() ? nullptr : &it->second;
}
std::string StringArg(const Map& map, const char* key) {
  const auto* value = Get(map, key);
  if (!value || !std::holds_alternative<std::string>(*value)) return {};
  return std::get<std::string>(*value);
}
std::string Thumbprint(PCCERT_CONTEXT cert) {
  BYTE hash[20]{}; DWORD size = sizeof(hash);
  if (!CertGetCertificateContextProperty(cert, CERT_HASH_PROP_ID, hash, &size)) return {};
  static const char* hex = "0123456789ABCDEF";
  std::string out;
  for (DWORD i = 0; i < size; ++i) { out += hex[hash[i] >> 4]; out += hex[hash[i] & 15]; }
  return out;
}
bool HasPrivateKey(PCCERT_CONTEXT cert) {
  HCRYPTPROV_OR_NCRYPT_KEY_HANDLE key = 0;
  DWORD spec = 0; BOOL caller_free = FALSE;
  if (!CryptAcquireCertificatePrivateKey(cert,
      CRYPT_ACQUIRE_SILENT_FLAG | CRYPT_ACQUIRE_ALLOW_NCRYPT_KEY_FLAG,
      nullptr, &key, &spec, &caller_free)) return false;
  if (caller_free) {
    if (spec == CERT_NCRYPT_KEY_SPEC) NCryptFreeObject(key);
    else CryptReleaseContext(static_cast<HCRYPTPROV>(key), 0);
  }
  return true;
}
bool HasClientAuthEku(PCCERT_CONTEXT cert) {
  PCERT_ENHKEY_USAGE usage = nullptr; DWORD size = 0;
  if (!CertGetEnhancedKeyUsage(cert, 0, nullptr, &size)) return false;
  usage = reinterpret_cast<PCERT_ENHKEY_USAGE>(LocalAlloc(LPTR, size));
  if (!usage) return false;
  bool found = false;
  if (CertGetEnhancedKeyUsage(cert, 0, usage, &size)) {
    for (DWORD i = 0; i < usage->cUsageIdentifier; ++i)
      if (strcmp(usage->rgpszUsageIdentifier[i], szOID_PKIX_KP_CLIENT_AUTH) == 0) found = true;
  }
  LocalFree(usage);
  return found;
}
Encodable ListCertificates() {
  List items;
  HCERTSTORE store = CertOpenStore(CERT_STORE_PROV_SYSTEM_W, 0, 0,
      CERT_SYSTEM_STORE_CURRENT_USER | CERT_STORE_OPEN_EXISTING_FLAG, L"MY");
  if (!store) return Encodable(items);
  PCCERT_CONTEXT cert = nullptr;
  while ((cert = CertEnumCertificatesInStore(store, cert)) != nullptr) {
    if (!HasPrivateKey(cert) || !HasClientAuthEku(cert) || CertVerifyTimeValidity(nullptr, cert->pCertInfo) != 0) continue;
    wchar_t subject[1024]{};
    CertGetNameStringW(cert, CERT_NAME_SIMPLE_DISPLAY_TYPE, 0, nullptr, subject, 1024);
    SYSTEMTIME expiry{}; FileTimeToSystemTime(&cert->pCertInfo->NotAfter, &expiry);
    wchar_t date[32]{};
    swprintf_s(date, L"%04u-%02u-%02uT%02u:%02u:%02uZ", expiry.wYear, expiry.wMonth,
               expiry.wDay, expiry.wHour, expiry.wMinute, expiry.wSecond);
    Map item;
    item[Encodable("thumbprint")] = Encodable(Thumbprint(cert));
    item[Encodable("subject")] = Encodable(WideToUtf8(subject));
    item[Encodable("notAfterUtc")] = Encodable(WideToUtf8(date));
    item[Encodable("hasPrivateKey")] = Encodable(true);
    items.push_back(Encodable(item));
  }
  CertCloseStore(store, 0);
  return Encodable(items);
}
struct Handles {
  HINTERNET session=nullptr, connection=nullptr, request=nullptr;
  ~Handles(){ if(request)WinHttpCloseHandle(request); if(connection)WinHttpCloseHandle(connection); if(session)WinHttpCloseHandle(session); }
};
Encodable DoRequest(const Map& args) {
  const auto method = Utf8ToWide(StringArg(args, "method"));
  const auto url = Utf8ToWide(StringArg(args, "url"));
  const auto thumb = StringArg(args, "clientCertificateThumbprint");
  if (method.empty() || url.empty() || thumb.empty())
    return Encodable(Map{{Encodable("error"),Encodable("method, url and clientCertificateThumbprint are required")}});
  URL_COMPONENTS parts{}; parts.dwStructSize=sizeof(parts);
  parts.dwSchemeLength=static_cast<DWORD>(-1); parts.dwHostNameLength=static_cast<DWORD>(-1);
  parts.dwUrlPathLength=static_cast<DWORD>(-1); parts.dwExtraInfoLength=static_cast<DWORD>(-1);
  if(!WinHttpCrackUrl(url.c_str(),0,0,&parts) ||
     parts.nScheme!=INTERNET_SCHEME_HTTPS ||
     parts.dwUserNameLength != 0 || parts.dwPasswordLength != 0 ||
     url.find(L'#') != std::wstring::npos)
    return Encodable(Map{{Encodable("error"),Encodable("Only HTTPS URLs without embedded credentials are accepted")}});
  std::wstring host(parts.lpszHostName,parts.dwHostNameLength);
  std::wstring path(parts.lpszUrlPath,parts.dwUrlPathLength);
  if(parts.dwExtraInfoLength) path.append(parts.lpszExtraInfo,parts.dwExtraInfoLength);
  HCERTSTORE store=CertOpenStore(CERT_STORE_PROV_SYSTEM_W,0,0,
      CERT_SYSTEM_STORE_CURRENT_USER|CERT_STORE_OPEN_EXISTING_FLAG,L"MY");
  if(!store) return Encodable(Map{{Encodable("error"),Encodable("Cannot open CurrentUser\\MY certificate store")}});
  BYTE hash[20]{}; bool valid=thumb.size()==40;
  for(size_t i=0;valid && i<20;i++){
    auto parse=[](char c)->int{if(c>='0'&&c<='9')return c-'0';if(c>='a'&&c<='f')return c-'a'+10;if(c>='A'&&c<='F')return c-'A'+10;return -1;};
    int a=parse(thumb[i*2]),b=parse(thumb[i*2+1]); if(a<0||b<0)valid=false;else hash[i]=static_cast<BYTE>((a<<4)|b);
  }
  CRYPT_HASH_BLOB blob{20,hash};
  PCCERT_CONTEXT cert=valid?CertFindCertificateInStore(store,X509_ASN_ENCODING|PKCS_7_ASN_ENCODING,0,CERT_FIND_SHA1_HASH,&blob,nullptr):nullptr;
  if(!cert || !HasPrivateKey(cert) || !HasClientAuthEku(cert) || CertVerifyTimeValidity(nullptr, cert->pCertInfo) != 0){
    if(cert)CertFreeCertificateContext(cert); CertCloseStore(store,0);
    return Encodable(Map{{Encodable("error"),Encodable("Selected certificate is missing, has no usable private key, or lacks clientAuth EKU")}});
  }
  Handles h;
  h.session=WinHttpOpen(L"MEDIALOG N3 Desktop/1.0",WINHTTP_ACCESS_TYPE_DEFAULT_PROXY,WINHTTP_NO_PROXY_NAME,WINHTTP_NO_PROXY_BYPASS,0);
  if(!h.session){CertFreeCertificateContext(cert);CertCloseStore(store,0);return Encodable(Map{{Encodable("error"),Encodable("WinHttpOpen failed")}});}
  WinHttpSetTimeouts(h.session,15000,15000,60000,120000);
  h.connection=WinHttpConnect(h.session,host.c_str(),parts.nPort,0);
  h.request=h.connection?WinHttpOpenRequest(h.connection,method.c_str(),path.c_str(),nullptr,WINHTTP_NO_REFERER,WINHTTP_DEFAULT_ACCEPT_TYPES,WINHTTP_FLAG_SECURE):nullptr;
  if(!h.request){CertFreeCertificateContext(cert);CertCloseStore(store,0);return Encodable(Map{{Encodable("error"),Encodable("Cannot create HTTPS request")}});}
  if(!WinHttpSetOption(h.request,WINHTTP_OPTION_CLIENT_CERT_CONTEXT,(LPVOID)cert,sizeof(CERT_CONTEXT))){
    CertFreeCertificateContext(cert);CertCloseStore(store,0);return Encodable(Map{{Encodable("error"),Encodable("Cannot attach Windows client certificate")}});
  }
  DWORD disabledFeatures = WINHTTP_DISABLE_REDIRECTS;
  if (!WinHttpSetOption(h.request, WINHTTP_OPTION_DISABLE_FEATURE,
                        &disabledFeatures, sizeof(disabledFeatures))) {
    CertFreeCertificateContext(cert);CertCloseStore(store,0);
    return Encodable(Map{{Encodable("error"),Encodable("Cannot disable cross-origin HTTP redirects")}});
  }
  std::wstring headers;
  const auto* header_value=Get(args,"headers");
  if(header_value && std::holds_alternative<Map>(*header_value)){
    for(const auto& pair:std::get<Map>(*header_value)){
      if(std::holds_alternative<std::string>(pair.first) && std::holds_alternative<std::string>(pair.second)){
        const auto& header_name = std::get<std::string>(pair.first);
        const auto& header_content = std::get<std::string>(pair.second);
        if (header_name.find_first_of("\r\n:") != std::string::npos ||
            header_content.find_first_of("\r\n") != std::string::npos) {
          CertFreeCertificateContext(cert); CertCloseStore(store,0);
          return Encodable(Map{{Encodable("error"),Encodable("Invalid HTTP header name or value")}});
        }
        headers+=Utf8ToWide(header_name);headers+=L": ";
        headers+=Utf8ToWide(header_content);headers+=L"\r\n";
      }
    }
  }
  std::vector<uint8_t> body;
  const auto* body_arg=Get(args,"body");
  if(body_arg){
    if(std::holds_alternative<std::vector<uint8_t>>(*body_arg)) body=std::get<std::vector<uint8_t>>(*body_arg);
    else if(std::holds_alternative<std::string>(*body_arg)){
      const auto& s=std::get<std::string>(*body_arg);body.assign(s.begin(),s.end());
    }
  }
  constexpr size_t kMaxRequestBytes = 32 * 1024 * 1024;
  constexpr size_t kMaxResponseBytes = 64 * 1024 * 1024;
  if (body.size() > kMaxRequestBytes) {
    CertFreeCertificateContext(cert); CertCloseStore(store,0);
    return Encodable(Map{{Encodable("error"),Encodable("Request body exceeds 32 MiB")}});
  }
  BOOL sent=WinHttpSendRequest(h.request,headers.empty()?WINHTTP_NO_ADDITIONAL_HEADERS:headers.c_str(),
      headers.empty()?0:static_cast<DWORD>(headers.size()),body.empty()?WINHTTP_NO_REQUEST_DATA:body.data(),
      static_cast<DWORD>(body.size()),static_cast<DWORD>(body.size()),0);
  bool ok=sent && WinHttpReceiveResponse(h.request,nullptr);
  DWORD status=0,status_size=sizeof(status);
  if(ok)ok=WinHttpQueryHeaders(h.request,WINHTTP_QUERY_STATUS_CODE|WINHTTP_QUERY_FLAG_NUMBER,
      WINHTTP_HEADER_NAME_BY_INDEX,&status,&status_size,WINHTTP_NO_HEADER_INDEX)!=FALSE;
  std::vector<uint8_t> response;
  if(ok){
    for(;;){
      DWORD available=0;
      if(!WinHttpQueryDataAvailable(h.request,&available)){ok=false;break;}
      if(available==0)break;
      size_t old=response.size();
      if (old + static_cast<size_t>(available) > kMaxResponseBytes) { ok=false; break; }
      response.resize(old+available);DWORD read=0;
      if(!WinHttpReadData(h.request,response.data()+old,available,&read)){ok=false;break;}response.resize(old+read);if(read==0)break;
    }
  }
  DWORD header_size=0;WinHttpQueryHeaders(h.request,WINHTTP_QUERY_RAW_HEADERS_CRLF,WINHTTP_HEADER_NAME_BY_INDEX,nullptr,&header_size,WINHTTP_NO_HEADER_INDEX);
  std::wstring raw_headers;
  if(header_size){raw_headers.resize(header_size/sizeof(wchar_t));if(WinHttpQueryHeaders(h.request,WINHTTP_QUERY_RAW_HEADERS_CRLF,WINHTTP_HEADER_NAME_BY_INDEX,raw_headers.data(),&header_size,WINHTTP_NO_HEADER_INDEX))raw_headers.resize(wcslen(raw_headers.c_str()));}
  CertFreeCertificateContext(cert);CertCloseStore(store,0);
  if(!ok)return Encodable(Map{{Encodable("error"),Encodable("WinHTTP request failed, response too large, or TLS validation failed; TLS validation remains enabled")}});
  Map result;
  result[Encodable("statusCode")]=Encodable(static_cast<int>(status));
  result[Encodable("headers")]=Encodable(WideToUtf8(raw_headers));
  result[Encodable("body")]=Encodable(response);
  return Encodable(result);
}
}  // namespace

NativeMtlsPlugin::NativeMtlsPlugin(flutter::PluginRegistrarWindows* registrar) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      registrar->messenger(), "medialog_n3/native_mtls",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (call.method_name() == "listClientCertificates") {
          result->Success(ListCertificates());
        } else if (call.method_name() == "request") {
          const auto* args = std::get_if<Map>(call.arguments());
          if (!args) {
            result->Error("BAD_ARGUMENTS", "Expected a map of request arguments");
            return;
          }
          auto response = DoRequest(*args);
          if (std::holds_alternative<Map>(response) &&
              Get(std::get<Map>(response), "error")) {
            result->Error("NATIVE_MTLS_ERROR",
                          StringArg(std::get<Map>(response), "error"));
          } else {
            result->Success(response);
          }
        } else {
          result->NotImplemented();
        }
      });
}

NativeMtlsPlugin::~NativeMtlsPlugin() = default;

void NativeMtlsPlugin::RegisterWithRegistrar(
    flutter::PluginRegistrarWindows* registrar) {
  auto plugin = std::make_unique<NativeMtlsPlugin>(registrar);
  registrar->AddPlugin(std::move(plugin));
}

void NativeMtlsPluginRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  auto* plugin_registrar =
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar);
  NativeMtlsPlugin::RegisterWithRegistrar(plugin_registrar);
}
