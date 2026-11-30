#include <string>
#include <map>
#include <vector>
#include <algorithm>
#include <stdexcept>
using std::string;
static std::vector<string> actions;
namespace base {
struct FilePath {
 string value;
 static FilePath FromUTF8Unsafe(string s){return {s};}
 bool operator==(const FilePath&)const=default;
 bool IsParent(const FilePath& p)const{return p.value.starts_with(value+"/");}
 FilePath DirName()const{return {value.substr(0,value.rfind('/'))};}
};
using DictValue=std::map<string,int>;
template<class...T>int BindOnce(T...){return 1;}
}
namespace prefs{const int kDevToolsFileSystemPaths=0;}
struct Pref{base::DictValue roots; base::DictValue GetDict(int){return roots;}};
namespace platform_util{
void ShowItemInFolder(base::FilePath path){actions.push_back("show:"+path.value);}
void OpenPath(base::FilePath,int){actions.push_back("open");}
}
void OnOpenItemComplete(){}
struct Component {Pref backing; Pref *pref_service_=&backing;
void show(const string& file_system_path)
