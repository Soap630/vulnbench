from pathlib import Path


def generate(root, platform):
    text = (root / "src/main/java/com/github/junrar/LocalFolderExtractor.java").read_text()
    body, close, rest = text.rpartition("}")
    if not close or rest.strip():
        raise ValueError("Expected a complete LocalFolderExtractor class")
    entry = """
    private static final FixtureLogger logger = new FixtureLogger();
    static File member(FileHeader header, File destination) throws IOException {
        return new LocalFolderExtractor().createFile(header, destination);
    }
}
"""
    return {
        "LocalFolderExtractor.java": "import java.io.IOException;\n" + body + entry,
        "Directory.java": Path(__file__).with_name("Directory.java").read_text(),
    }
