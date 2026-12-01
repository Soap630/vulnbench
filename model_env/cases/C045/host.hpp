#pragma once
#include <array>
#include <cassert>
#include <cstdint>
#include <cstring>
#include <iterator>
#include <memory>
#include <optional>
#include <string>
#include <vector>

struct LogSink { template<class T> LogSink& operator<<(const T&) { return *this; } };
#define LOG(...) LogSink{}
#define MACH_LOG(...) LogSink{}
#define OSSTATUS_LOG(...) LogSink{}
#define DCHECK(x) assert(x)

using UInt8 = unsigned char;
using task_name_t = int;
using kern_return_t = int;
using mach_msg_type_number_t = unsigned int;
using task_info_t = int*;
struct audit_token_t { std::array<unsigned int, 8> words; };
constexpr int KERN_SUCCESS = 0, TASK_AUDIT_TOKEN = 15;
constexpr auto TASK_AUDIT_TOKEN_COUNT = sizeof(audit_token_t) / sizeof(int);
struct Value {
    const void* key = nullptr;
    std::vector<UInt8> data;
};
using CFNumberRef = const Value*;
using CFDataRef = const Value*;
using CFDictionaryRef = const Value*;
using SecCodeRef = const Value*;
using SecRequirementRef = const Value*;
using OSStatus = int;
constexpr int kSecCSDefaultFlags = 0, errSecSuccess = 0, errSecCSReqFailed = 1, errSecCSUnsigned = 2;
constexpr int kCFTypeDictionaryKeyCallBacks = 1, kCFTypeDictionaryValueCallBacks = 2, kCFNumberIntType = 3;
inline const char kSecGuestAttributePid[] = "pid", kSecGuestAttributeAudit[] = "audit";
namespace base::apple {
template<class T> class ScopedCFTypeRef {
    T value{};
public:
    ScopedCFTypeRef() = default;
    explicit ScopedCFTypeRef(T v) : value(v) {}
    T* InitializeInto() { return &value; }
    T get() const { return value; }
};
}

struct Host {
    int parent = 31, task = 73, name_status = 0, info_status = 0, validity = 0;
    std::optional<bool> unsigned_app = false;
    audit_token_t token{{1, 2, 3, 4, 5, 6, 7, 8}};
    int released = 0, lookups = 0, cleared = 0;
    Value scalar, attrs, request, self, guest, requirement;
};
inline Host host;
inline int fixture_parent_pid() { return host.parent; }
inline int mach_task_self() { return 11; }
inline int task_name_for_pid(int self, int parent, int* port) {
    if (self != mach_task_self() || parent != host.parent) return -1;
    *port = host.task;
    return host.name_status;
}
inline int task_info(int port, int kind, task_info_t data, mach_msg_type_number_t* size) {
    if (port != host.task || kind != TASK_AUDIT_TOKEN || *size != TASK_AUDIT_TOKEN_COUNT) return -1;
    if (!host.info_status) std::memcpy(data, &host.token, sizeof(host.token));
    return host.info_status;
}
inline void mach_port_deallocate(int self, int port) {
    if (self == mach_task_self() && port == host.task) ++host.released;
}
inline CFDataRef CFDataCreate(void*, const UInt8* bytes, size_t length) {
    host.scalar.data.assign(bytes, bytes + length);
    return &host.scalar;
}
inline CFNumberRef CFNumberCreate(void*, int, const int* value) {
    return CFDataCreate(nullptr, reinterpret_cast<const UInt8*>(value), sizeof(*value));
}
inline CFDictionaryRef CFDictionaryCreate(void*, const void** keys, const void** values,
                                           size_t count, const int*, const int*) {
    if (count != 1 || !values[0]) return nullptr;
    host.attrs = *static_cast<const Value*>(values[0]);
    host.attrs.key = keys[0];
    return &host.attrs;
}
inline OSStatus SecCodeCopySelf(int, SecCodeRef* out) { *out = &host.self; return 0; }
inline std::optional<bool> IsUnsignedOrAdHocSigned(SecCodeRef) { return host.unsigned_app; }
inline OSStatus SecCodeCopyGuestWithAttributes(void*, CFDictionaryRef attrs, int, SecCodeRef* out) {
    if (!attrs) return -1;
    ++host.lookups;
    host.request = *attrs;
    *out = &host.guest;
    return 0;
}
inline OSStatus SecCodeCopyDesignatedRequirement(SecCodeRef code, int, SecRequirementRef* out) {
    if (code != &host.self) return -1;
    *out = &host.requirement;
    return 0;
}
inline OSStatus SecCodeCheckValidity(SecCodeRef code, int, SecRequirementRef req) {
    return code == &host.guest && req == &host.requirement ? host.validity : -1;
}
inline bool UnsetHijackableEnvs(int*) { ++host.cleared; return true; }
