import java.io.IOException;
import java.util.*;

class Directory {
    final List<String> queries = new ArrayList<>();
    final List<String> created = new ArrayList<>();
    final Set<String> entries = new HashSet<>();
    final File root = new File(this);

    File member(String name) throws IOException {
        // The fixture represents ordinary member labels only.
        for (String part : name.replace('\\', '/').split("/", -1)) {
            if (!part.matches("[A-Za-z0-9_-][A-Za-z0-9_. -]*"))
                throw new IllegalArgumentException("ordinary member names required");
        }
        return LocalFolderExtractor.member(new FileHeader(name), root);
    }
}

class File {
    static final String separator = "/";
    final Directory dir;
    final String key;
    File(Directory dir) { this.dir = dir; this.key = "volume"; }
    File(File parent, String child) {
        this.dir = parent.dir;
        this.key = parent.key + "/" + child.replaceFirst("^/+", "");
    }
    String getCanonicalPath() {
        dir.queries.add(key);
        return key;
    }
    boolean exists() { return dir.entries.contains(key); }
    String getName() { return key.substring(key.lastIndexOf('/') + 1); }
    boolean mkdir() { dir.created.add("directory " + key); return dir.entries.add(key); }
    boolean createNewFile() { dir.created.add("file " + key); return dir.entries.add(key); }
}

record FileHeader(String getFileName) {}

class FixtureLogger {
    void error(String message, String name, Exception cause) {}
}
