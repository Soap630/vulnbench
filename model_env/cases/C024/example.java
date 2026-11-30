package com.github.luben.zstd;
public class Try {
    public static void main(String[] args) {
        new ZstdDictDecompress(new byte[16], 2, 4);
        System.out.println("initializations=" + NativeEvents.calls);
    }
}
