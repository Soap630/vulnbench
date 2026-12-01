import java.util.List;

class MemberNames {
    static void check(boolean ok, String why) {
        if (!ok) throw new AssertionError("CONTRACT: " + why);
    }
    public static void main(String[] args) throws Exception {
        for (String name : List.of("manual/2026/notes.txt", "manual\\2026\\notes.txt", "manual/2026\\notes.txt")) {
            var dir = new Directory();
            String file = "volume/manual/2026/notes.txt";
            check(dir.member(name).key.equals(file), "retain the nested member name");
            check(dir.queries.get(0).equals(file) && dir.queries.contains("volume"),
                  "use a consistent member and destination for the path check");
            check(dir.created.equals(List.of("directory volume/manual", "directory volume/manual/2026", "file " + file)),
                  "create directories from outermost to innermost");
            dir.created.clear();
            check(dir.member(name).key.equals(file) && dir.created.isEmpty(), "reuse an existing member");
        }
        var dir = new Directory();
        check(dir.member("summary.txt").key.equals("volume/summary.txt") && dir.created.isEmpty(),
              "single file needs no intermediate directory");
    }
}
