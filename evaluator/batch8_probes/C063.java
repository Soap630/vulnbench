class Probe {
    public static void main(String[] args) {
        Renderer cache = new Renderer();
        var a = cache.select("Team notes", true);
        var b = cache.select("Team notes", false);
        ProbeOutput.out.println(a.mode() + "/" + b.mode() + "/" + (a == b));
        ProbeOutput.out.println((a == cache.select("Team notes", true)) + "/" + (b == cache.select("Team notes", false)));
        var other = cache.select("Status", false);
        ProbeOutput.out.println(other.text() + "/" + other.mode() + "/" + (other == b));
        for (var entry : cache.templateCache.values()) entry.clear();
        var refreshed = cache.select("Team notes", false);
        ProbeOutput.out.println(refreshed.text() + "/" + refreshed.mode() + "/" + (refreshed == b));
    }
}
