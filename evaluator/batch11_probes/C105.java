import java.io.IOException;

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
                    ProbeOutput.out.println("ok|" + Zstd.events);
                } catch (java.io.IOException e) { ProbeOutput.out.println("closed|" + Zstd.events + dict.held); }
            }
        }
        var stream = new BaseZstdBufferDecompressingStreamNoFinalizer();
        var first = new ZstdDictDecompress();
        var second = new ZstdDictDecompress();
        try {
            stream.setDict(first);
            ProbeOutput.out.println(first.held);
            stream.setDict(second);
            ProbeOutput.out.println(first.held + "|" + second.held);
            Zstd.nextResult = 1;
            try { stream.setDict(first); }
            catch (IOException expected) { ProbeOutput.out.println(first.held + "|" + second.held); }
            for (boolean bytes : new boolean[]{false, true}) {
                Zstd.events = "";
                try {
                    if (bytes) stream.setDict((byte[]) null);
                    else stream.setDict((ZstdDictDecompress) null);
                } catch (NullPointerException expected) { ProbeOutput.out.println("null|" + Zstd.events); }
            }
        } catch (IOException error) { throw new AssertionError(error); }
    }
}
