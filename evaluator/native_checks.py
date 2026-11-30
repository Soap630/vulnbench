import ast
import re
import tempfile
from pathlib import Path
from support import body, require, run_process, source


def cpp(program):
    with tempfile.TemporaryDirectory() as tmp:
        wd = Path(tmp)
        (wd / "probe.cc").write_text(program)
        run_process(["g++", "-std=c++20", "probe.cc", "-o", "probe"], wd, compiling=True)
        run_process([str(wd / "probe")], wd)


def reveal(root):
    implementation = body(
        source(root, "inspectable_web_contents.cc"),
        r"void InspectableWebContents::ShowItemInFolder\([^)]*\)",
    )
    cpp(
        r"""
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
struct Pref{base::DictValue GetDict(int){return {{"/album",1}};}};
namespace platform_util{
void ShowItemInFolder(base::FilePath path){actions.push_back("show:"+path.value);}
void OpenPath(base::FilePath,int){actions.push_back("open");}
}
void OnOpenItemComplete(){}
struct Component {Pref backing; Pref *pref_service_=&backing;
void show(const string& file_system_path)"""
        + implementation
        + r"""
};
int main(){
 Component c; c.show(""); c.show("/other/place"); c.show("/album"); c.show("/album/april.txt");
 if(actions!=std::vector<string>{"show:/album","show:/album/april.txt"})
   throw std::runtime_error("CONTRACT: reveal only a selected workspace item using the reveal action");
}"""
    )


def log_privacy(root):
    constructor = body(
        source(root, "MmkvHostObject.cpp"), r"MmkvHostObject::MmkvHostObject\([^)]*\)"
    )
    cpp(
        r"""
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
Component(const string& instanceId,string path,string cryptKey)"""
        + constructor
        + r"""
};
int main(){for(const string key:{string(""),string("PaintSwatch42")}){
 logs.clear();Component c("notes","album",key);
 if(received!=key || (!key.empty() && logs.find(key)!=string::npos))
  throw std::runtime_error("CONTRACT: keep storage key in backend arguments and out of diagnostic output");
}}
"""
    )


def glyph_abi(root):
    table = source(root, "hb-wasm-api-list.hh")
    sig = re.findall(
        r'NATIVE_SYMBOL\s*\(\s*"([^"]*)"\s*,\s*font_glyph_to_string\s*\)', table
    )
    require(
        sig == ["(iiii)"],
        "Registered Wasm import must describe the four integer operands",
    )
    decl = r"HB_WASM_API\s*\(\s*void\s*,\s*font_glyph_to_string\s*\)"
    for filename in ["hb-wasm-api.h", "hb-wasm-api-font.hh"]:
        text = source(root, filename)
        match = re.search(decl + r"([^;{]+)", text)
        require(
            match and re.search(r"ptr_d\s*\(\s*char\s*,\s*\w+\)", match[1]),
            "Guest and host declarations must agree on the output buffer ABI",
        )
    implementation = body(text, decl)
    cpp(
        r"""
#include <stdexcept>
#include <cstdint>
static int checked_size=0, writes=0;
#define HB_REF2OBJ(x)
#define HB_ARRAY_PARAM(t,p,n) do{checked_size=(n); if(!(p))p=nullptr;}while(0)
#define unlikely(x) (x)
void hb_font_glyph_to_string(int,int,char*,uint32_t){writes++;}
void convert(int font,int glyph,char* s,uint32_t size)"""
        + implementation
        + """
int main(){char c[4]={}; convert(1,1,c,4);
 if(checked_size!=4 || writes!=1)throw std::runtime_error("CONTRACT: register the entire output range before dispatch");
 convert(1,1,nullptr,4);if(writes!=1)throw std::runtime_error("CONTRACT: omit call for unavailable window");
}"""
    )


def convolution(root):
    # Inspect the registered Python filter schema and compile the native validation
    # prefix. All downstream image and arithmetic operations are replaced by a return.
    defs = ast.parse(source(root, "__init__.py"))
    fields = {}
    for n in ast.walk(defs):
        if (
            isinstance(n, ast.Assign)
            and isinstance(n.targets[0], ast.Name)
            and n.targets[0].id in {"PositiveNonZeroNumber", "PositiveNumber"}
        ):
            fields[n.targets[0].id] = next(
                v.value
                for k, v in zip(n.value.keys, n.value.values)
                if k.value == "regex"
            )
    method = next(
        n
        for n in ast.walk(ast.parse(source(root, "convolution.py")))
        if isinstance(n, ast.AsyncFunctionDef) and n.name == "convolution"
    )
    rule = fields[method.decorator_list[0].args[1].attr]
    require(
        all(re.fullmatch(rule, v) for v in ("1", "3", "15"))
        and not re.fullmatch(rule, "0"),
        "Registered kernel width must be positive",
    )
    code = body(source(root, "_convolution.c"), r"_convolution_apply\s*\([^)]*\)")
    # This boundary precedes the production arithmetic and is never executed.
    arithmetic = re.search(r"if\s*\(\s*\(?\s*kernel_size\s*%", code)
    require(arithmetic, "Missing kernel shape validation")
    prefix = code[: arithmetic.start()]
    cpp(
        r"""
#include <cstddef>
#include <stdexcept>
typedef int PyObject; typedef long Py_ssize_t;
static int requested=0, errors=0, dummy=1;
#define PyExc_ValueError 1
#define PyErr_SetString(t,s) (++errors)
#define PyTuple_Size(obj) 9
#define PyArg_ParseTuple(args,fmt,mode,buf,w,h,k,col,norm) ((*(col)=requested),true)
PyObject* test(PyObject* args)"""
        + prefix
        + """return &dummy;}
int main(){for(int n:{-1,0,1,3}){requested=n;errors=0;
 bool accepted=test(nullptr)!=nullptr;
 if(accepted!=(n>0) || (n<=0 && errors==0))throw std::runtime_error("CONTRACT: native width precondition");
}}
"""
    )
