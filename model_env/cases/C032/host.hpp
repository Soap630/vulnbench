// In-memory model of local JNI references and the two backing-store lifetimes.
#include <algorithm>
#include <cassert>
#include <cstddef>
#include <cstring>
#include <map>
#include <memory>
#include <stdexcept>
#include <string>
#include <vector>

using Bytes = std::vector<unsigned char>;
using jbyte = signed char;
using jsize = int;
enum class JavaType { string, array, buffer };
struct Value {
    JavaType type = JavaType::string;
    std::string key;
    std::shared_ptr<Bytes> managed;
    std::weak_ptr<Bytes> direct;
    Bytes bytes() const {
        auto data = managed ? managed : direct.lock();
        return data ? *data : Bytes{};
    }
};
using jobject = Value*;
using jstring = jobject;
using jbyteArray = jobject;
enum { FF_JNI_CLASS, FF_JNI_METHOD, FF_JNI_STATIC_METHOD };
struct FFJniField { const char *owner, *method, *signature; int kind; size_t offset; int required; };
using jmethodID = const FFJniField*;
using jclass = const FFJniField*;

struct FormatState {
    std::map<std::string, Value> saved;
    std::map<jobject, std::unique_ptr<Value>> locals;
    std::map<void*, std::shared_ptr<Bytes>> native;
    jobject local(Value value = {}) {
        auto ptr = std::make_unique<Value>(std::move(value));
        auto key = ptr.get();
        locals.emplace(key, std::move(ptr));
        return key;
    }
};
inline FormatState state;
inline void* av_malloc(size_t n) {
    auto data = std::make_shared<Bytes>(n);
    auto address = data->data();
    state.native.emplace(address, std::move(data));
    return address;
}
inline void av_free(void* p) { state.native.erase(p); }
inline bool matches(jmethodID f, const char* owner, const char* method,
                    const char* signature, int kind) {
    return f && f->kind == kind && std::string(f->owner) == owner &&
           f->method && std::string(f->method) == method &&
           f->signature && std::string(f->signature) == signature;
}
struct MockJNI {
    jobject NewDirectByteBuffer(MockJNI**, void* ptr, size_t) {
        Value view;
        view.type = JavaType::buffer;
        view.direct = state.native.at(ptr);
        return state.local(std::move(view));
    }
    jbyteArray NewByteArray(MockJNI**, jsize length) {
        Value value;
        value.type = JavaType::array;
        value.managed = std::make_shared<Bytes>(length);
        return state.local(std::move(value));
    }
    void SetByteArrayRegion(MockJNI**, jbyteArray array, jsize offset, jsize size, const jbyte* data) {
        if (!array || array->type != JavaType::array || offset < 0 || size < 0 || size_t(offset) + size > array->managed->size())
            throw std::runtime_error("invalid array region");
        std::copy_n(data, size, array->managed->begin() + offset);
    }
    jobject CallStaticObjectMethod(MockJNI**, jclass cls, jmethodID method, jbyteArray array) {
        if (!cls || cls->kind != FF_JNI_CLASS || std::string(cls->owner) != "java/nio/ByteBuffer" ||
            !matches(method, cls->owner, "wrap", "([B)Ljava/nio/ByteBuffer;", FF_JNI_STATIC_METHOD))
            throw std::runtime_error("unregistered Java buffer method");
        if (!array || array->type != JavaType::array) throw std::runtime_error("expected byte array");
        Value wrapped = *array;
        wrapped.type = JavaType::buffer;
        return state.local(std::move(wrapped));
    }
    void CallVoidMethod(MockJNI**, jobject, jmethodID method, jstring key, jobject buffer) {
        if (!matches(method, "android/media/MediaFormat", "setByteBuffer",
                     "(Ljava/lang/String;Ljava/nio/ByteBuffer;)V", FF_JNI_METHOD))
            throw std::runtime_error("unregistered format method");
        if (!key || key->type != JavaType::string || !buffer || buffer->type != JavaType::buffer)
            throw std::runtime_error("expected string and ByteBuffer arguments");
        state.saved[key->key] = *buffer;
    }
    void DeleteLocalRef(MockJNI**, jobject ref) { state.locals.erase(ref); }
};
using JNIEnv = MockJNI*;
inline MockJNI runtime;
inline JNIEnv env_ptr = &runtime;
struct FFAMediaFormat {};
#define av_assert0(x) assert(x)
#define JNI_GET_ENV_OR_RETURN_VOID(env, format) ((env) = &env_ptr)
inline jstring ff_jni_utf_chars_to_jstring(JNIEnv*, const char* name, void*) {
    Value value;
    value.key = name;
    return state.local(std::move(value));
}
inline int ff_jni_exception_check(JNIEnv*, int, void*) { return 0; }
