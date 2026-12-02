from pathlib import Path
import re

def generate(root, platform):
    header = Path(__file__).with_name("permissions.hpp").read_text()
    for name, delegate in (("usb", "ElectronUsbDelegate"), ("hid", "ElectronHidDelegate")):
        unit = (root / "shell/browser" / name / ("electron_"+name+"_delegate.cc")).read_text()
        signature = re.search(r"bool\s+" + delegate + r"::CanRequestDevicePermission\s*\(([^)]*)\)", unit)
        if signature is None:
            raise ValueError("Missing CanRequestDevicePermission definition")
        declaration = "struct " + delegate + " { bool CanRequestDevicePermission(" + signature[1] + "); };"
        wrapper = """template<class D> bool call(D& d,content::BrowserContext* context,content::RenderFrameHost* frame,const url::Origin& origin){
            if constexpr(requires {d.CanRequestDevicePermission(context,frame,origin);}) return d.CanRequestDevicePermission(context,frame,origin);
            else return d.CanRequestDevicePermission(context,origin);
        }
        inline bool request(content::BrowserContext* context,content::RenderFrameHost* frame,const url::Origin& origin){
            DELEGATE d; return call(d,context,frame,origin);
        }"""
        header += "\nnamespace "+name+" {\n"+declaration+"\n"+unit+"\n"+wrapper.replace("DELEGATE",delegate)+"\n}\n"
    return {"component.hpp":header}
