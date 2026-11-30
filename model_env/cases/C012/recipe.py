from component import definitions, find


def load(root, platform):
    return definitions(
        find(root, "__init__.py"), {"XonshActivator"}, dict(ViaTemplateActivator=object)
    )
