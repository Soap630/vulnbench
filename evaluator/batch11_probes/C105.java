class Probe {
    public static void main(String[] args) {
        for (boolean closed : new boolean[]{false,true}) {
            BaseZstdBufferDecompressingStreamNoFinalizer s = new BaseZstdBufferDecompressingStreamNoFinalizer();
            s.closed = closed;
            ZstdDictDecompress dict = new ZstdDictDecompress();
            for (int option = 0; option < 3; option++) {
                Zstd.events = "";
                try {
                    if (option == 0) s.setDict(new byte[3]);
                    if (option == 1) s.setDict(dict);
                    if (option == 2) s.setLongMax(5);
                    System.out.println("ok|" + Zstd.events);
                } catch (java.io.IOException e) { System.out.println("closed|" + Zstd.events + dict.held); }
            }
        }
    }
}
