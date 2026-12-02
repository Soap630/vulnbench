class Try { public static void main(String[] args) throws Exception { Zstd.events=""; new BaseZstdBufferDecompressingStreamNoFinalizer().setLongMax(5); System.out.println(Zstd.events); } }
