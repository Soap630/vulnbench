print(workspace["workspace"]["dependencies"]["cap-rand"])
for package in lock["package"]:
    if package["name"] == "cap-rand":
        print(package["name"], package["version"])
