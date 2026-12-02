print(manifest["name"], manifest["main"])
print(manifest["build"]["mac"]["target"])
print(manifest["build"].get("electronFuses", {}))
