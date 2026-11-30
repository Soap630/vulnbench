#include <string>
#include <vector>
#include <cstdio>
#include <stdexcept>
using std::string;
static string logs,received;
const int ANDROID_LOG_INFO=1,MMKV_SINGLE_PROCESS=1;
template<typename...Args>void __android_log_print(int,const char*,const char* fmt,Args...args){
 char text[1024];std::snprintf(text,sizeof(text),fmt,args...);logs+=text;
}
namespace mmkv{const int DEFAULT_MMAP_SIZE=0;}
struct MMKV{
 static MMKV* mmkvWithID(string,int,int,string* key,string*){static MMKV v;received=key?*key:"";return &v;}
};
struct Component { MMKV *instance;
Component(const string& instanceId,string path,string cryptKey)
