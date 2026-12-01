class Try {
    public static void main(String[] args) throws Exception {
        var dir = new Directory();
        System.out.println(dir.member("manual/notes.txt").key);
        System.out.println(dir.created);
    }
}
