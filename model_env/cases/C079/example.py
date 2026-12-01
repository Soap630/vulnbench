print(member["package"]["name"], workspace["workspace"]["dependencies"]["http"])
print(next(p["version"] for p in lock["package"] if p["name"] == "http"))
